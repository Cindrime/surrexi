import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:surrexi_core/src/nota_contesto.dart';
import 'package:test/test.dart';

void main() {
  test('scrive, aggiunge, corregge e cancella note per argomento', () async {
    final q = Quaderno(ArchivioInMemoria());
    var c = await q.applica([
      {'azione': 'scrivi', 'argomento': 'Trasloco Milano', 'titolo': 'Trasloco', 'descrizione': 'Trasloco a Milano a marzo', 'testo': 'Data: 15 marzo.'},
      {'azione': 'boh', 'argomento': 'x', 'testo': 'y'},
      {'azione': 'scrivi', 'argomento': 'banca', 'titolo': 'Banca', 'descrizione': 'conto', 'testo': 'IBAN IT60X0542811101000000123456'},
    ]);
    expect(c, ['Trasloco']);
    expect(q.note.single.argomento, 'trasloco-milano');
    expect(q.indice.single, contains('Trasloco a Milano a marzo'));
    c = await q.applica([{'azione': 'aggiungi', 'argomento': 'trasloco-milano', 'testo': 'Ditta scelta: Rossi.'}]);
    expect(q.note.single.testo, 'Data: 15 marzo.\nDitta scelta: Rossi.');
    expect(q.note.single.titolo, 'Trasloco', reason: 'titolo e descrizione restano');
    expect(await q.applica([{'azione': 'aggiungi', 'argomento': 'trasloco-milano', 'testo': ''}]), isEmpty);
    await q.modifica('trasloco-milano', 'Data: 20 marzo.');
    expect(q.note.single.testo, 'Data: 20 marzo.');
    c = await q.applica([{'azione': 'cancella', 'argomento': 'trasloco-milano'}]);
    expect(q.note, isEmpty);
    expect(c.single, contains('cancellata'));
  });

  test('tetto di note e testi, e note pertinenti per parole', () async {
    final q = Quaderno(ArchivioInMemoria());
    for (var i = 0; i < Quaderno.maxNote + 3; i++) {
      await q.applica([{'azione': 'scrivi', 'argomento': 'n$i', 'titolo': 'Nota $i', 'descrizione': 'd', 'testo': 'x' * 5000}]);
    }
    expect(q.note, hasLength(Quaderno.maxNote));
    expect(q.note.first.testo.length, Quaderno.maxTesto);
    await q.applica([{'azione': 'scrivi', 'argomento': 'giardino', 'titolo': 'Giardino', 'descrizione': 'Pomodori e basilico sul balcone', 'testo': 'Semina ad aprile.'}]);
    final p = q.pertinentiPerParole('quando semino i pomodori?', MemoriaPersonale.paroleChiave);
    expect(p.single.argomento, 'giardino');
    await q.impostaAttivo(false);
    expect(q.attivo, isFalse);
  });

  test('il quaderno entra nel contesto e cede il posto agli scambi recenti', () {
    final c = Conversazione('x', 'Oggi', 0, 0, [const MessaggioSalvato(true, 'Ciao'), const MessaggioSalvato(false, 'Ciao!')],
        personalita: 'surrexi2');
    final dati = Quaderno.contesto(['giardino — Giardino: pomodori'], [const NotaQuaderno('giardino', 'Giardino', 'pomodori', 'Semina ad aprile.', 0)]);
    var s = NotaContesto.prepara(c, [const Turno(true, 'E i pomodori?')], quaderno: dati);
    expect(s.first.testo, contains('quaderno_di_mira'));
    expect(s.first.testo, contains('Semina ad aprile.'));
    s = NotaContesto.prepara(c, [Turno(true, 'p' * 11800)], quaderno: {'indice': ['a' * 300], 'note_aperte': {'a': 'b' * 1000}});
    expect(s.any((t) => t.testo == 'Ciao'), isTrue);
    expect(s.any((t) => t.testo.contains('note_aperte')), isFalse);
  });

  test('Mira annota da sola dopo la risposta e rilegge il quaderno nella chat dopo', () async {
    final archivio = ArchivioInMemoria();
    final richieste = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      final dati = jsonDecode(req.body) as Map<String, dynamic>;
      richieste.add(dati);
      final testo = jsonEncode(dati['messages']);
      final risposta = testo.contains('tieni un quaderno')
          ? jsonEncode([{'azione': 'scrivi', 'argomento': 'tesi', 'titolo': 'Tesi di laurea', 'descrizione': 'Tesi su Leopardi, consegna a giugno', 'testo': 'Relatore: Bianchi. Consegna: giugno.'}])
          : 'Va bene!';
      return http.Response(jsonEncode({'choices': [{'message': {'content': risposta}}]}), 200,
          headers: {'x-surrexi-personalita': 'surrexi2', 'content-type': 'application/json; charset=utf-8'});
    });
    final srv = Server(base: 'http://localhost', client: client);
    final m = Modello(archivio, client: client, serverBase: srv.base);
    final s = Surrexi(memoria: Memoria(archivio), modello: m, contenuti: Contenuti(Directory.systemTemp, archivio, srv),
        feedback: CodaFeedback(Directory.systemTemp, archivio, srv), archivio: archivio)..personalita = 'surrexi2';
    m.quaderno = s.quaderno;
    await s.personale.attivaMemoria(true);
    final cambi = <String>[];
    s.onQuaderno = cambi.addAll;
    await s.rispondi('Sto scrivendo la tesi su Leopardi con il professor Bianchi, la consegno a giugno',
        conversazione: Conversazione('a', 'Tesi', 0, 0, [], personalita: 'surrexi2'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cambi, ['Tesi di laurea']);
    expect(s.quaderno.note.single.testo, contains('Bianchi'));
    s.nuovaChat();
    await s.rispondi('Quando devo consegnare la tesi?', conversazione: Conversazione('b', 'Nuova', 0, 0, [], personalita: 'surrexi2'));
    final chat = richieste.lastWhere((r) => !jsonEncode(r['messages']).contains('tieni un quaderno'));
    expect(jsonEncode(chat['messages']), contains('quaderno_di_mira'));
    expect(jsonEncode(chat['messages']), contains('Relatore: Bianchi'));
  });
}
