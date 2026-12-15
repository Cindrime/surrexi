import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('cerca nelle chat', () {
    expect(CercaChat.richiesta('in quale chat abbiamo parlato di Lisbona?'), isTrue);
    expect(CercaChat.richiesta('cosa ti avevo detto sul preventivo della cucina?'), isTrue);
    expect(CercaChat.richiesta('parliamo di Lisbona'), isFalse);
    expect(CercaChat.parole('cosa ti avevo detto sul preventivo della cucina?'), ['preventivo', 'cucina']);
    final c1 = Conversazione('1', 'Viaggio', 0, 1000, [MessaggioSalvato(true, 'Voglio andare a Lisbona a maggio'), MessaggioSalvato(false, 'Lisbona è bella')]);
    final c2 = Conversazione('2', 'Cucina', 0, 2000, [MessaggioSalvato(true, 'Il preventivo è 4.500 euro')]);
    final t = CercaChat.trova([c1, c2], 'in quale chat abbiamo parlato di Lisbona?');
    expect(t.single.titolo, 'Viaggio');
    expect(t.single.pezzo, contains('Tu: Voglio andare a Lisbona'));
    expect(CercaChat.domanda('q', t), contains('«Viaggio» (1/1/1970)'));
    expect(CercaChat.trova([c1, c2], 'in quale chat abbiamo parlato di Lisbona?', esclusa: '1'), isEmpty);
  });
}
