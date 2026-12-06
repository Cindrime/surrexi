import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:image/image.dart' as img;
import 'package:surrexi/servizi/allegati_surrexi2.dart';

void main() {
  test('Il limite foto è quello del modello scelto', () {
    expect(Surrexi.limiteFoto('surrexi2'), 10);
    expect(Surrexi.limiteFoto('surrexi'), 3);
  });

  test('La foto viene convertita davvero in JPEG e rientra nei limiti', () {
    final foto = img.Image(width: 1500, height: 900);
    final jpg = AllegatiSurrexi2.preparaFoto(img.encodePng(foto));
    expect(jpg.take(2), orderedEquals([255, 216]));
    expect(jpg.length, lessThanOrEqualTo(AllegatiSurrexi2.byteFoto));
    expect(img.decodeJpg(jpg)!.width, 1280);
  });

  test('I file senza testo e le immagini non valide sono respinti', () {
    expect(() => DocumentoLungo('scansione.pdf', '  '), throwsFormatException);
    expect(() => AllegatiSurrexi2.preparaFoto(Uint8List(20)), throwsFormatException);
  });
}
