import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('domanda con i ricordi', () {
    final d = MemoriaPersonale.domandaRicordi('cosa ti ricordi di me?', ['Mi chiamo Andrei', 'Vivo a Roma'], quaderno: ['Allusive — Enigmi']);
    expect(d, startsWith('cosa ti ricordi di me?\n\n[Chi scrive'));
    expect(d, contains('- Mi chiamo Andrei\n- Vivo a Roma'));
    expect(d, contains('Argomenti del tuo quaderno:\n- Allusive — Enigmi'));
    expect(MemoriaPersonale.domandaRicordi('x', []), contains('(nessun ricordo personale salvato)'));
    expect(MemoriaPersonale.richiedeElenco('Cosa ti ricordi di me?'), isTrue);
  });
}
