import 'dart:typed_data';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Moduli PDF compilabili (15/12/2026): legge i campi e li riempie, tutto sul telefono.
abstract final class ModuliPdf {
  /// I campi del modulo; lista vuota se il PDF non ha campi compilabili.
  static List<CampoModulo> campi(Uint8List byte) {
    final doc = PdfDocument(inputBytes: byte);
    try {
      final out = <CampoModulo>[];
      final f = doc.form.fields;
      for (var i = 0; i < f.count && out.length < 200; i++) {
        final c = f[i];
        final nome = (c.name ?? '').trim();
        if (nome.isEmpty || c.readOnly) continue;
        if (c is PdfTextBoxField) {
          out.add(CampoModulo(nome, 'testo'));
        } else if (c is PdfCheckBoxField) {
          out.add(CampoModulo(nome, 'casella'));
        } else if (c is PdfComboBoxField) {
          out.add(CampoModulo(nome, 'scelta', [for (var j = 0; j < c.items.count; j++) c.items[j].text]));
        } else if (c is PdfRadioButtonListField) {
          out.add(CampoModulo(nome, 'scelta', [for (var j = 0; j < c.items.count; j++) c.items[j].value]));
        }
      }
      return out;
    } finally {
      doc.dispose();
    }
  }

  /// Il PDF con i campi riempiti (i campi restano modificabili).
  static Uint8List compila(Uint8List byte, Map<String, String> valori) {
    final doc = PdfDocument(inputBytes: byte);
    try {
      doc.form.setDefaultAppearance(false);
      final f = doc.form.fields;
      for (var i = 0; i < f.count; i++) {
        final c = f[i];
        final v = valori[(c.name ?? '').trim()];
        if (v == null) continue;
        try {
          if (c is PdfTextBoxField) {
            c.text = v;
          } else if (c is PdfCheckBoxField) {
            c.isChecked = v == 'true';
          } else if (c is PdfComboBoxField) {
            c.selectedValue = v;
          } else if (c is PdfRadioButtonListField) {
            c.selectedValue = v;
          }
        } catch (_) {
          // Un campo che non accetta il valore non ferma gli altri.
        }
      }
      return Uint8List.fromList(doc.saveSync());
    } finally {
      doc.dispose();
    }
  }
}
