// Fonti cliccabili di Mira (6/12/2026): il server le manda a parte e l'app le
// tiene con la risposta, anche dopo il salvataggio della chat.
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

const _fonti = '[{"titolo":"Torre di Pisa","url":"https://it.wikipedia.org/wiki/Torre_di_Pisa"},'
    '{"titolo":"","url":"https://www.esempio.it/pagina"},{"titolo":"cattiva","url":"javascript:alert(1)"}]';

Surrexi _motore(http.Client client, Archivio archivio) {
  final srv = Server(base: 'http://localhost', client: client);
  return Surrexi(
      memoria: Memoria(archivio),
      modello: Modello(archivio, client: client, serverBase: srv.base),
      contenuti: Contenuti(Directory.systemTemp, archivio, srv),
      feedback: CodaFeedback(Directory.systemTemp, archivio, srv),
      archivio: archivio)
    ..personalita = 'surrexi2';
}

void main() {
  for (final stream in [true, false]) {
    test('le fonti arrivano separate dal testo (stream: $stream)', () async {
      final intestazioni = <Map<String, String>>[];
      final client = MockClient((req) async {
        intestazioni.add(req.headers);
        const h = {'x-surrexi-personalita': 'surrexi2'};
        if (jsonDecode(req.body)['stream'] == true) {
          return http.Response.bytes(utf8.encode(
              'data: {"fonti":$_fonti}\n\ndata: {"choices":[{"delta":{"content":"È inclinata."}}]}\n\ndata: [DONE]\n\n'), 200,
              headers: {...h, 'content-type': 'text/event-stream'});
        }
        return http.Response.bytes(utf8.encode('{"choices":[{"message":{"content":"È inclinata."}}],"fonti":$_fonti}'), 200, headers: h);
      });
      final motore = _motore(client, ArchivioInMemoria());
      final pezzi = <String>[];
      final r = await motore.rispondi('Riassumi https://it.wikipedia.org/wiki/Torre_di_Pisa',
          onPezzo: stream ? pezzi.add : null);
      expect(r.testo, 'È inclinata.');
      expect(intestazioni.first['x-surrexi-fonti'], '1');
      expect(r.fonti.map((f) => f.url), ['https://it.wikipedia.org/wiki/Torre_di_Pisa', 'https://www.esempio.it/pagina']);
      expect(r.fonti[1].titolo, 'www.esempio.it');
      if (stream) expect(pezzi.every((p) => !p.contains('wikipedia')), isTrue);
    });
  }

  test('una risposta senza fonti non eredita quelle della precedente', () async {
    var prima = true;
    final client = MockClient((req) async {
      final corpo = prima ? '{"choices":[{"message":{"content":"a"}}],"fonti":$_fonti}' : '{"choices":[{"message":{"content":"b"}}]}';
      prima = false;
      return http.Response(corpo, 200, headers: {'x-surrexi-personalita': 'surrexi2'});
    });
    final motore = _motore(client, ArchivioInMemoria());
    expect((await motore.rispondi('uno')).fonti, hasLength(2));
    expect((await motore.rispondi('due')).fonti, isEmpty);
  });

  test('le fonti restano nella chat salvata', () {
    const m = MessaggioSalvato(false, 'testo', fonti: [FonteWeb('Titolo', 'https://esempio.it/a')]);
    final letto = MessaggioSalvato.daJson(jsonDecode(jsonEncode(m.toJson())) as Map);
    expect(letto.fonti.single.titolo, 'Titolo');
    expect(letto.fonti.single.url, 'https://esempio.it/a');
    expect(MessaggioSalvato.daJson({'io': false, 't': 'x'}).fonti, isEmpty);
    expect(const MessaggioSalvato(false, 'x').toJson(), isNot(contains('fonti')));
  });

  test('il passo della fonte viaggia col server e resta salvato (14/12/2026)', () {
    final f = FonteWeb.daJson({
      'titolo': 'Colosseo',
      'url': 'https://esempio.it/colosseo',
      'passo': 'Il biglietto intero costa 18 euro.',
      'parole': ['biglietto', 'costa', 5],
    })!;
    expect(f.passo, 'Il biglietto intero costa 18 euro.');
    expect(f.parole, ['biglietto', 'costa']);
    final salvato = MessaggioSalvato.daJson(MessaggioSalvato(false, 'x [1]', fonti: [f]).toJson());
    expect(salvato.fonti.single.passo, f.passo);
    expect(salvato.fonti.single.parole, ['biglietto', 'costa']);
    // Una fonte vecchia, senza passo, si legge come prima.
    final vecchia = FonteWeb.daJson({'t': 'A', 'u': 'https://esempio.it/'})!;
    expect(vecchia.passo, isNull);
    expect(vecchia.toJson().containsKey('p'), isFalse);
  });

  test('il passo troppo lungo si taglia', () {
    final f = FonteWeb.daJson({'u': 'https://esempio.it/', 'passo': 'a' * 2000})!;
    expect(f.passo!.length, 700);
  });
}
