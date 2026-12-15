import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('intervalli 1, 3, 7, 14, 30 e poi fine', () async {
    final r = RipassoIntervalli(ArchivioInMemoria());
    final t0 = DateTime(2026, 12, 15, 10);
    var x = await r.fatto('storia.pdf', 'testo', 'Ripassa le date', t0);
    expect(x!.prossima, DateTime(2026, 12, 16, 18));
    expect(RipassoIntervalli.conferma(x, t0), contains('domani'));
    x = await r.fatto('storia.pdf', 'testo', 'Ok le date, ripassa i nomi', t0);
    expect(x!.prossima, DateTime(2026, 12, 18, 18));
    expect(r.elenco.single.deboli, 'Ok le date, ripassa i nomi');
    expect(RipassoIntervalli.inizio(r.elenco.single), contains('ripassa i nomi'));
    for (var i = 0; i < 4; i++) {
      x = await r.fatto('storia.pdf', 'testo', '', t0);
    }
    expect(x, isNull);
    expect(r.elenco, isEmpty);
  });

  test('id stabile', () {
    expect(RipassoIntervalli.idDi('a', 'b'), RipassoIntervalli.idDi('a', 'b'));
    final n = RipassoIntervalli.idNotifica(RipassoIntervalli.idDi('a', 'b'));
    expect(n >= 0x4D520000 && n < 0x4D530000, isTrue);
  });
}
