import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

abstract final class AllegatiSurrexi2 {
  static const byteFile = 5 * 1024 * 1024;
  static const byteTesto = 4400;
  /// Ripasso (6/12/2026): il testo va nelle istruzioni di Mira, non nel messaggio; il pod accetta fino a 9000 byte.
  static const byteRipasso = 8000;
  static const byteFoto = 220 * 1024;

  static ({String nome, String testo, bool troncato}) preparaFile(String nome, String testo, {int byte = byteTesto}) {
    final s = testo.trim();
    if (s.isEmpty) throw const FormatException('Il file non contiene testo estraibile. Se è una scansione, prova a inviare una foto.');
    var n = 0;
    final b = StringBuffer();
    for (final codice in s.runes) {
      final c = String.fromCharCode(codice);
      final lung = utf8.encode(c).length;
      if (n + lung > byte) break;
      n += lung;
      b.write(c);
    }
    return (nome: nome.replaceAll(RegExp(r'[\r\n]'), ' '), testo: b.toString(), troncato: n < utf8.encode(s).length);
  }

  // Il testo dei file allegati alle domande passa da DocumentoLungo (surrexi_core):
  // preparaFile resta per il ripasso, che manda il documento nelle istruzioni.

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
