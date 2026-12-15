import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Ora del buongiorno e prossime mattine', () {
    expect(Buongiorno.ora(null), (8, 0));
    expect(Buongiorno.ora('7:30'), (7, 30));
    expect(Buongiorno.ora('25:00'), (8, 0));
    final m = Buongiorno.mattine(DateTime(2026, 12, 15, 9, 0), (8, 0));
    expect(m.length, 7);
    expect(m.first, DateTime(2026, 12, 16, 8));
    expect(Buongiorno.mattine(DateTime(2026, 12, 15, 6, 0), (8, 0)).first, DateTime(2026, 12, 15, 8));
  });

  test('Testo della notifica', () {
    expect(Buongiorno.testo(), 'Nessun impegno in calendario. Tocca per il riepilogo con il meteo.');
    final t = Buongiorno.testo(impegni: ['09:30 Dentista', '12:00 Pranzo', '15:00 Call', '18:00 Palestra'],
        promemoria: ['Pagare l’affitto'], lavoro: 'Preventivo cucina');
    expect(t, contains('Oggi: 09:30 Dentista · 12:00 Pranzo · 15:00 Call e altri 1'));
    expect(t, contains('Promemoria: Pagare l’affitto'));
    expect(t, contains('Da riprendere: «Preventivo cucina»'));
  });

  test('Riprendere il filo solo dopo una pausa e con un lavoro recente', () {
    const ora = 1000 * 86400000;
    final l = [
      const LavoroInCorso('Vecchio', 'r', 's', '', ora - 10 * 86400000, 'c0'),
      const LavoroInCorso('Preventivo cucina', 'r', 's', 'scegliere i mobili', ora - 86400000, 'c1'),
    ];
    expect(RipresaFilo.daRiprendere(l, ora - 3600000, ora), isNull, reason: 'app aperta un\'ora fa');
    expect(RipresaFilo.daRiprendere(l, null, ora), isNull, reason: 'prima apertura');
    final r = RipresaFilo.daRiprendere(l, ora - 5 * 3600000, ora)!;
    expect(r.argomento, 'Preventivo cucina');
    expect(RipresaFilo.testo(r), contains('il prossimo passo era scegliere i mobili'));
    expect(RipresaFilo.daRiprendere([l.first], ora - 5 * 3600000, ora), isNull);
  });
}
