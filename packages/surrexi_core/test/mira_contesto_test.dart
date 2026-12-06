import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';
import 'surrexi_test.dart' show ServerFinto, nuova;

class _Server extends ServerFinto {
  final inviate = <Map<String, dynamic>>[];
  @override
  http.Client get client => MockClient((r) async {
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    inviate.add(body);
    return http.Response(jsonEncode({'choices': [{'message': {'content': 'ok'}}]}), 200,
        headers: {'x-surrexi-personalita': body['personalita'] as String});
  });
}

void main() {
  test('Mira riceve ora, fuso e istruzioni personali; le altre chat no', () async {
    final server = _Server();
    final a = await nuova(server, url: '');
    a.riprendi(Conversazione('m', 'Prova', 1, 1, [], personalita: 'surrexi2'));
    await a.rispondi('Che giorno è?');
    final primo = server.inviate.last;
    final contesto = primo['contesto'] as Map;
    expect(contesto['fusoMinuti'], DateTime.now().timeZoneOffset.inMinutes);
    expect(contesto['fuso'], isA<String>());
    expect(DateTime.parse(contesto['ora'] as String).difference(DateTime.now()).inMinutes.abs(), lessThan(2));
    expect(primo.containsKey('istruzioniUtente'), isFalse);

    await a.modello.impostaIstruzioniPersonali('  Dammi del tu.  ');
    expect(a.modello.istruzioniPersonali, 'Dammi del tu.');
    await a.rispondi('Ciao');
    expect(server.inviate.last['istruzioniUtente'], 'Dammi del tu.');

    await a.modello.impostaIstruzioniPersonali('x' * 3000);
    expect(a.modello.istruzioniPersonali.length, Modello.maxIstruzioniPersonali);

    a.nuovaChat();
    a.personalita = 'surrexi';
    await a.rispondi('Ciao Surrexi');
    expect(server.inviate.last.containsKey('contesto'), isFalse);
    expect(server.inviate.last.containsKey('istruzioniUtente'), isFalse);
  });
}
