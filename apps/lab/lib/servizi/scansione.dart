import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:image/image.dart' as img;
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Scansione di documenti (6/12/2026): più pagine fotografate diventano un PDF
/// pulito (bianco e nero, fondo bianco) e il loro testo arriva a Mira.
///
/// Tutto in Dart, senza lo scanner nativo di iOS: niente build native in più.
/// Non raddrizza la prospettiva: le pagine vanno fotografate dall'alto.
abstract final class Scansione {
  static const massimoPagine = 10;

  /// Istruzione per far trascrivere a Mira una pagina (una foto per richiesta,
  /// così il gateway la tiene a 1280 pixel e il testo resta leggibile).
  static const istruzioneTrascrivi =
      'Questa foto è la pagina di un documento. Trascrivi fedelmente tutto il testo che leggi, '
      'nello stesso ordine, mantenendo titoli, elenchi e tabelle (in Markdown). '
      'Non aggiungere commenti, introduzioni o riassunti. Se una parte non è leggibile scrivi [illeggibile].';

  /// Pagina «pulita»: scala di grigi, il fondo diventa bianco e l'inchiostro
  /// nero (i livelli si stirano dalla carta, il 70% più chiaro, all'inchiostro), lato
  /// massimo 1600 pixel. Restituisce un JPEG.
  static Uint8List pulisci(Uint8List foto) {
    final dec = img.decodeImage(foto);
    if (dec == null) throw const FormatException('Foto della pagina non leggibile.');
    var p = img.bakeOrientation(dec);
    if (p.width > 1600 || p.height > 1600) {
      p = img.copyResize(p, width: p.width >= p.height ? 1600 : null, height: p.width < p.height ? 1600 : null);
    }
    p = img.grayscale(p);
    final istogramma = List<int>.filled(256, 0);
    for (final px in p) {
      istogramma[px.r.toInt().clamp(0, 255)]++;
    }
    int percentile(double q) {
      final soglia = (p.width * p.height * q).round();
      var n = 0;
      for (var i = 0; i < 256; i++) {
        n += istogramma[i];
        if (n >= soglia) return i;
      }
      return 255;
    }
    // Il 70% più chiaro è carta; l'inchiostro sta almeno 100 livelli sotto la carta.
    final bianco = percentile(.70).clamp(100, 255);
    final nero = percentile(.02).clamp(0, bianco - 100);
    final scala = 255 / (bianco - nero);
    for (final px in p) {
      final v = ((px.r - nero) * scala).clamp(0, 255);
      px
        ..r = v
        ..g = v
        ..b = v;
    }
    return img.encodeJpg(p, quality: 82);
  }

  /// Un PDF A4 con una pagina per foto, ciascuna adattata al foglio.
  static Uint8List pdf(List<Uint8List> pagine) {
    if (pagine.isEmpty) throw const FormatException('Nessuna pagina da salvare.');
    final d = PdfDocument();
    try {
      d.pageSettings.size = PdfPageSize.a4;
      d.pageSettings.margins.all = 18;
      for (final jpg in pagine) {
        final pagina = d.pages.add();
        final spazio = pagina.getClientSize();
        final immagine = PdfBitmap(jpg);
        final k = [spazio.width / immagine.width, spazio.height / immagine.height].reduce((a, b) => a < b ? a : b);
        final w = immagine.width * k, h = immagine.height * k;
        pagina.graphics.drawImage(immagine, Rect.fromLTWH((spazio.width - w) / 2, (spazio.height - h) / 2, w, h));
      }
      return Uint8List.fromList(d.saveSync());
    } finally {
      d.dispose();
    }
  }

  /// Il testo trascritto delle pagine, nel formato che Mira riceve come file.
  static String testo(List<String> pagine) => [
        for (var i = 0; i < pagine.length; i++) '[Pagina ${i + 1}]\n${pagine[i].trim()}',
      ].join('\n\n');
}
