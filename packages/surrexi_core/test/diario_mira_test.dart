import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Il diario è acceso di default e si spegne', () async {
    final d = DiarioMira(ArchivioInMemoria());
    expect(d.attivo, isTrue);
    await d.impostaAttivo(false);
    expect(d.attivo, isFalse);
  });

  test('Una pagina per giorno, la più recente in cima, cancellabile una per una', () async {
    final d = DiarioMira(ArchivioInMemoria());
    await d.aggiungi('2026-12-13', 'Ieri', ['Ricordo: gatti']);
    await d.aggiungi('2026-12-14', 'Oggi', []);
    await d.aggiungi('2026-12-14', 'Oggi riscritta', ['Nota: viaggio']);
    expect(d.pagine.map((p) => p.giorno), ['2026-12-14', '2026-12-13']);
    expect(d.pagine.first.testo, 'Oggi riscritta');
    expect(d.pagine.first.ricordi, ['Nota: viaggio']);
    await d.cancella('2026-12-14');
    expect(d.pagine.map((p) => p.giorno), ['2026-12-13']);
    await d.cancellaTutte();
    expect(d.pagine, isEmpty);
  });

  test('Niente pagine vuote o con credenziali', () async {
    final d = DiarioMira(ArchivioInMemoria());
    expect(await d.aggiungi('2026-12-14', '   ', []), isNull);
    expect(await d.aggiungi('2026-12-14', 'La tua password è abc', []), isNull);
    final p = await d.aggiungi('2026-12-14', 'Ok', ['il mio IBAN è x', 'Ricordo: gatti']);
    expect(p!.ricordi, ['Ricordo: gatti']);
    expect(d.pagine.length, 1);
  });

  test('Raccoglie solo le chat di Mira di quel giorno, con i ricordi usati', () {
    final oggi = DateTime(2026, 12, 14, 21);
    final ms = DateTime(2026, 12, 14, 10).millisecondsSinceEpoch;
    final ieri = DateTime(2026, 12, 13, 10).millisecondsSinceEpoch;
    final a = Conversazione('a', 'A', ms, ms, [
      const MessaggioSalvato(true, 'Ho un gatto'),
      const MessaggioSalvato(false, 'Che nome?', ricordi: ['Ricordo: gatti']),
    ], personalita: 'surrexi2');
    final b = Conversazione('b', 'B', ieri, ieri, [const MessaggioSalvato(true, 'Vecchio')], personalita: 'surrexi2');
    final c = Conversazione('c', 'C', ms, ms, [const MessaggioSalvato(true, 'Altra')], personalita: 'surrexi');
    final r = DiarioMira.raccogli([a, b, c], oggi);
    expect(r.messaggi, ['Ho un gatto']);
    expect(r.ricordi, ['Ricordo: gatti']);
    expect(DiarioMira.richiesta(r.messaggi, r.ricordi, '2026-12-14'), contains('Ho un gatto'));
  });

  test('Il diario si cancella con le pagine dal JSON salvato', () async {
    final arc = ArchivioInMemoria();
    await DiarioMira(arc).aggiungi('2026-12-14', 'Ciao', const []);
    expect(DiarioMira(arc).pagine.single.dataLeggibile, '14/12/2026');
  });

  test('Riconosce la richiesta del diario in chat', () {
    expect(DiarioMira.richiedeDiario('Cosa ho imparato oggi su di te?'), isTrue);
    expect(DiarioMira.richiedeDiario('che cosa ho imparato oggi su di te'), isTrue);
    expect(DiarioMira.richiedeDiario('Apri il diario di Mira'), isTrue);
    expect(DiarioMira.richiedeDiario('cosa ho mangiato oggi?'), isFalse);
    expect(DiarioMira.richiedeDiario('spiegami cosa ho imparato oggi a scuola'), isFalse);
  });
}
