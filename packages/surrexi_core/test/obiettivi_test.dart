import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 15, 10);
  test('piano e archivio', () async {
    expect(Obiettivi.richiesta('Il mio obiettivo è imparare lo spagnolo entro giugno'), isTrue);
    expect(Obiettivi.richiesta('Obiettivo: correre 10 km'), isTrue);
    expect(Obiettivi.richiesta('qual è il tuo obiettivo?'), isFalse);
    final o = Obiettivi.leggiPiano(
        '{"titolo":"Spagnolo B1","tappe":[{"testo":"Corso A2","entro":"2027-03-01"},{"testo":"Ieri","entro":"2026-12-01"},{"testo":"Corso A1","entro":"2027-01-15"}]}',
        oggi)!;
    expect(o.tappe.map((t) => t.testo), ['Corso A1', 'Corso A2']);
    expect(Obiettivi.conferma(o), contains('1. Corso A1 (entro il 15/1)'));
    final ob = Obiettivi(ArchivioInMemoria());
    await ob.aggiungi(o);
    await ob.segna(o.id, 0, true);
    expect(ob.elenco.single.fatte, 1);
    expect(ob.elenco.single.prossima!.testo, 'Corso A2');
    expect(Obiettivi.compito(o, o.tappe[0]), contains('«Spagnolo B1»'));
    await ob.togli(o.id);
    expect(ob.elenco, isEmpty);
    expect(Obiettivi.leggiPiano('no', oggi), isNull);
  });
}
