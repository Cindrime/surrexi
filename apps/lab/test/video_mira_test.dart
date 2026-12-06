import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/video_mira.dart';

void main() {
  test('riconosce le richieste di video', () {
    for (final t in ['Fammi un video di un gatto che corre sulla spiaggia', 'crea un’animazione di un faro al tramonto',
        'Mi puoi generare un breve video di una città futuristica?', 'genera una clip con la neve che cade', 'realizza un filmato di un drago']) {
      expect(VideoMira.richiesta(t), isTrue, reason: t);
    }
  });
  test('con una foto: «anima questa foto»', () {
    expect(VideoMira.richiesta('Anima questa foto', conFoto: true), isTrue);
    expect(VideoMira.richiesta('fai muovere le onde in questa immagine', conFoto: true), isTrue);
    expect(VideoMira.richiesta('Anima questa foto'), isFalse);
  });
  test('lascia passare il resto', () {
    for (final t in ['come si fa un video su TikTok?', 'cerca un video di cucina', 'Disegna un gatto', 'crea un documento Word',
        'questo video è bello', 'genera una password']) {
      expect(VideoMira.richiesta(t), isFalse, reason: t);
    }
  });
  test('formato verticale', () {
    expect(VideoMira.verticale('fammi un video verticale per le storie'), isTrue);
    expect(VideoMira.verticale('fammi un video di un gatto'), isFalse);
  });
}
