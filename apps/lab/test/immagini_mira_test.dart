import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/immagini_mira.dart';

void main() {
  test('riconosce le richieste di immagini', () {
    for (final t in ['Disegna un gatto astronauta', 'genera un’immagine di un faro al tramonto', 'Mi puoi creare un logo per una pizzeria?',
        'fammi una foto di una spiaggia tropicale', 'crea una copertina per il mio libro']) {
      expect(ImmaginiMira.richiesta(t), isTrue, reason: t);
    }
  });
  test('lascia passare il resto', () {
    for (final t in ['Cosa vedi in questa foto?', 'crea un documento Word', 'come si disegna un cerchio in Flutter?', 'genera una password']) {
      expect(ImmaginiMira.richiesta(t), isFalse, reason: t);
    }
  });
}
