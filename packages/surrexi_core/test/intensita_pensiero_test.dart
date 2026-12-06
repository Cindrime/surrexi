import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';
import 'surrexi_test.dart' show ServerFinto, nuova;

/// Il gateway di Mira in streaming: prima il ragionamento, poi la risposta.
class _ServerPensiero extends ServerFinto {
  final inviate = <Map<String, dynamic>>[];

  @override
  http.Client get client => MockClient.streaming((r, corpo) async {
    final body = jsonDecode(await corpo.bytesToString()) as Map<String, dynamic>;
    inviate.add(body);
    String evento(Map<String, dynamic> delta) => 'data: ${jsonEncode({'choices': [{'delta': delta}]})}\n\n';
    final righe = [
      evento({'reasoning_content': 'Devo contare '}),
      evento({'reasoning_content': 'con attenzione.'}),
      evento({'content': '41'}),
      'data: [DONE]\n\n',
    ];
    return http.StreamedResponse(Stream.fromIterable(righe.map(utf8.encode)), 200, headers: {
      'content-type': 'text/event-stream',
      'x-surrexi-personalita': body['personalita'] as String,
    });
  });
}

void main() {
  test('Mira manda l\'intensità scelta e non mostra il ragionamento', () async {
    final server = _ServerPensiero();
    final a = await nuova(server, url: '');
    a.personalita = 'surrexi2';
    expect(a.stile.pensiero, 'basso');
    await a.stile.impostaPensiero('max');
    final pensiero = <int>[];
    final pezzi = <String>[];
    final r = await a.rispondi('Quanti sono?', onPezzo: pezzi.add, onPensiero: pensiero.add);
    expect(server.inviate.last['intensita'], 'max');
    expect(pensiero, ['Devo contare '.length, 'Devo contare con attenzione.'.length]);
    expect(pezzi.last, '41');
    expect(r.testo, '41');
  });

  test('Un valore salvato non valido torna a basso; Surrexi non manda l\'intensità', () async {
    final server = _ServerPensiero();
    final a = await nuova(server, url: '');
    await a.archivio.scrivi('stile-pensiero', 'estremo');
    expect(a.stile.pensiero, 'basso');
    a.personalita = 'surrexi';
    await a.rispondi('Ciao', onPezzo: (_) {});
    expect(server.inviate.last.containsKey('intensita'), isFalse);
  });
}
