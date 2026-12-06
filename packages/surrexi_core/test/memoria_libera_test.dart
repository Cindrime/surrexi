import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

/// Memoria libera di Mira: comandi espliciti e proposte del modello controllate dal telefono.
void main() {
  late MemoriaPersonale m;
  setUp(() async {
    m = MemoriaPersonale(ArchivioInMemoria());
    await m.attivaMemoria(true);
  });

  test('«Ricordati che…» salva subito qualsiasi fatto, «dimentica…» lo toglie, Annulla lo rimette', () async {
    final r = (await m.comando('Ricordati che mia figlia si chiama Sara e fa danza'))!;
    expect(m.voci.single.testo, 'Mia figlia si chiama Sara e fa danza');
    expect(m.pertinenti('Che sport fa mia figlia?').single.id, r.dopo.id);
    expect(m.pertinenti('Che tempo fa a Roma?'), isEmpty);
    // Stesso argomento: aggiorna invece di duplicare.
    await m.osserva('ricordati che mia figlia Sara fa danza classica');
    expect(m.voci.single.testo, 'Mia figlia Sara fa danza classica');
    final via = (await m.osserva('Dimentica che mia figlia fa danza'))!;
    expect(via.rimossa, isTrue);
    expect(m.voci, isEmpty);
    await m.annulla(via);
    expect(m.voci, hasLength(1));
    // Mai credenziali, nemmeno se richieste.
    expect(await m.comando('Ricordati che la password del wifi è prova123456'), isNull);
    expect(m.voci, hasLength(1));
  });

  test('fatti temporanei con scadenza', () async {
    await m.comando('Ricordati che questa settimana sono a Roma per lavoro');
    final v = m.voci.single;
    expect(v.scade, isNotNull);
    expect(v.scadutaIl(DateTime.now()), isFalse);
    expect(v.scadutaIl(DateTime.now().add(const Duration(days: 10))), isTrue);
  });

  test('proposte del modello: aggiunge, aggiorna, cancella solo se smentito, filtra sensibili e segreti', () async {
    List<String>? visti;
    var r = await m.osservaLibera('Ho una figlia di nome Sara, ha 6 anni, e studio chimica', (msg, ricordi) async {
      visti = ricordi;
      return [
        {'azione': 'aggiungi', 'testo': 'Ha una figlia di nome Sara di 6 anni'},
        {'azione': 'aggiungi', 'testo': 'Studia chimica'},
        {'azione': 'aggiungi', 'testo': 'Soffre di ansia', 'sensibile': true},
        {'azione': 'aggiungi', 'testo': 'La sua password è 1234567'},
      ];
    }, () => true);
    expect(visti, isEmpty);
    expect(m.voci.map((v) => v.testo), ['Ha una figlia di nome Sara di 6 anni', 'Studia chimica']);
    expect(r!.tutte, hasLength(2));
    final sara = m.voci.first.id;
    // Correzione: aggiorna la voce esistente.
    await m.osservaLibera('In realtà Sara ha 7 anni', (msg, ricordi) async {
      expect(ricordi.first, startsWith('$sara: '));
      return [
        {'azione': 'aggiorna', 'id': sara, 'testo': 'Ha una figlia di nome Sara di 7 anni'}
      ];
    }, () => true);
    expect(m.voci.first.testo, contains('7 anni'));
    // Una cancellazione senza smentita nel messaggio viene ignorata.
    await m.osservaLibera('Parliamo di film', (msg, ricordi) async => [
          {'azione': 'cancella', 'id': sara}
        ], () => true);
    expect(m.voci, hasLength(2));
    await m.osservaLibera('Non studio più chimica, ho cambiato facoltà', (msg, ricordi) async => [
          {'azione': 'cancella', 'id': m.voci.last.id}
        ], () => true);
    expect(m.voci.map((v) => v.testo), ['Ha una figlia di nome Sara di 7 anni']);
    // Duplicati della stessa informazione non si accumulano.
    r = await m.osservaLibera('Mia figlia Sara ha 7 anni', (msg, ricordi) async => [
          {'azione': 'aggiungi', 'testo': 'Ha una figlia Sara di 7 anni'}
        ], () => true);
    expect(r, isNull);
    // Dati sensibili solo se chiesti esplicitamente.
    await m.osservaLibera('Memorizza: sono allergico alle noci', (msg, ricordi) async => [
          {'azione': 'aggiungi', 'testo': 'È allergico alle noci', 'sensibile': true}
        ], () => true);
    expect(m.voci, hasLength(1), reason: '«memorizza:» è un comando gestito subito, non dal modello');
    expect(await m.comando('Memorizza: sono allergico alle noci'), isNotNull);
    expect(m.voci.last.testo, 'Sono allergico alle noci');
  });

  test('battute, documenti, memoria spenta e domanda generale', () async {
    var chiamato = false;
    Future<List<dynamic>> scegli(String a, List<String> b) async {
      chiamato = true;
      return [{'azione': 'aggiungi', 'testo': 'È un astronauta'}];
    }
    expect(await m.osservaLibera('Sono un astronauta ahah', scegli, () => true), isNull);
    expect(await m.osservaLibera('Domanda\nConsidera questo estratto del file\nSono un astronauta', scegli, () => true), isNull);
    expect(chiamato, isFalse);
    await m.comando('Ricordati che lavoro come restauratrice a Torino');
    expect(m.pertinenti('Cosa sai di me?'), hasLength(1));
    await m.attivaMemoria(false);
    expect(await m.osservaLibera('Lavoro in un museo da dieci anni', scegli, () => true), isNull);
    expect(await m.comando('Ricordati che ho un gatto'), isNull);
  });
}
