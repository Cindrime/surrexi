import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('riconosce la richiesta', () {
    expect(RicercaApprofondita.richiesta('Fai una ricerca approfondita sulle auto elettriche in Italia'), isTrue);
    expect(RicercaApprofondita.richiesta('approfondisci bene il tema'), isTrue);
    expect(RicercaApprofondita.richiesta('preparami un rapporto sul mercato dei droni'), isTrue);
    expect(RicercaApprofondita.richiesta('che tempo fa domani?'), isFalse);
    expect(RicercaApprofondita.richiesta('ho fatto una ricerca ieri'), isFalse);
  });

  test('piano', () {
    expect(RicercaApprofondita.leggiPiano('```json\n{"ricerche":["a b c","A B C","dati 2026","x"]}\n```'), ['a b c', 'dati 2026']);
    expect(RicercaApprofondita.leggiPiano('niente'), isEmpty);
    expect(RicercaApprofondita.leggiPiano('{"ricerche":["1aa","2aa","3aa","4aa","5aa","6aa","7aa"]}').length, 6);
  });

  test('domanda finale', () {
    final d = RicercaApprofondita.domandaFinale('Q', ['uno', 'due']);
    expect(d, startsWith('Q\n'));
    expect(d, contains('«uno», «due»'));
    expect(d, contains('## Dove le fonti non concordano'));
  });
}
