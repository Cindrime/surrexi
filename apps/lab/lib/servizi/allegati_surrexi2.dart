import 'dart:typed_data';

import 'package:image/image.dart' as img;

abstract final class AllegatiSurrexi2 {
  static const byteFile = 5 * 1024 * 1024;
  static const byteFoto = 220 * 1024;

  // Il testo dei file ora passa da DocumentoLungo (surrexi_core): diviso in
  // parti, a Mira arrivano solo quelle utili alla domanda (6/12/2026).

  static Uint8List preparaFoto(Uint8List dati) {
    final dec = img.decodeImage(dati);
    if (dec == null) throw const FormatException('Formato foto non leggibile.');
    final orientata = img.bakeOrientation(dec);
    var foto = orientata.width > 1280 || orientata.height > 1280
        ? img.copyResize(orientata, width: orientata.width >= orientata.height ? 1280 : null,
            height: orientata.width < orientata.height ? 1280 : null)
        : orientata;
    for (final q in [80, 68, 54, 42]) {
      final jpg = img.encodeJpg(foto, quality: q);
      if (jpg.length <= byteFoto) return jpg;
    }
    foto = img.copyResize(foto, width: (foto.width * .65).round().clamp(1, 1280).toInt());
    final jpg = img.encodeJpg(foto, quality: 48);
    if (jpg.length > byteFoto) throw const FormatException('Foto troppo grande per il modello di prova.');
    return jpg;
  }
}
