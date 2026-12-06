import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/immagini_mira.dart';

void main() {
  test('riconosce le richieste di immagini', () {
    for (final t in ['Disegna un gatto astronauta', 'genera un’immagine di un faro al tramonto', 'Mi puoi creare un logo per una pizzeria?',
        'fammi una foto di una spiaggia tropicale', 'crea una copertina per il mio libro']) {
      expect(ImmaginiMira.richiesta(t), isTrue, reason: t);
    }
  });
  test('riconosce le correzioni dell’ultima immagine', () {
    for (final t in ['Rifalla con la neve', 'rifai l’immagine più scura', 'Ok, rigenerala mentre nevica', 'mi puoi rifare la foto con due lune?']) {
      expect(ImmaginiMira.rifai(t), isTrue, reason: t);
    }
    for (final t in ['Mentre nevica ho detto', 'rifattura del bagno', 'cambiamenti climatici', 'Cosa vedi?']) {
      expect(ImmaginiMira.rifai(t), isFalse, reason: t);
    }
    for (final t in ['Mentre nevica ho detto', 'Manca la neve', 'senza la nebbia', 'più scura', 'non c’è la neve']) {
      expect(ImmaginiMira.ritocco(t), isTrue, reason: t);
    }
    for (final t in ['Bellissima, grazie!', 'Che luna è?', 'Ora parliamo d’altro']) {
      expect(ImmaginiMira.ritocco(t), isFalse, reason: t);
    }
    expect(ImmaginiMira.conCorrezione('luna nella nebbia mentre nevica', 'rifalla con la neve'),
        'luna nella nebbia mentre nevica\nModifica richiesta: rifalla con la neve');
  });
  test('lascia passare il resto', () {
    for (final t in ['Cosa vedi in questa foto?', 'crea un documento Word', 'come si disegna un cerchio in Flutter?', 'genera una password']) {
      expect(ImmaginiMira.richiesta(t), isFalse, reason: t);
    }
  });
}
