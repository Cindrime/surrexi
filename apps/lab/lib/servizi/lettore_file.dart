import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Estrae il testo dai file che si mandano a Surrexi (1/12/2026): PDF, Word
/// (.docx), fogli (.xlsx, .csv) e testo semplice (.txt, .md). Tutto avviene sul
/// telefono: al server arriva solo il testo.
class LettoreFile {
  static const estensioni = ['pdf', 'docx', 'xlsx', 'csv', 'txt', 'md'];

  static String leggi(String nome, Uint8List dati) {
    final est = nome.contains('.') ? nome.split('.').last.toLowerCase() : '';
    switch (est) {
      case 'pdf':
        final doc = PdfDocument(inputBytes: dati);
        try {
          return PdfTextExtractor(doc).extractText();
        } finally {
          doc.dispose();
        }
      case 'docx':
        return _docx(dati);
      case 'xlsx':
        return _xlsx(dati);
      case 'csv':
      case 'txt':
      case 'md':
        return utf8.decode(dati, allowMalformed: true);
      default:
        throw 'Tipo di file non supportato: usa PDF, Word, Excel, CSV, TXT o MD.';
    }
  }

  static String _xml(Archive a, String percorso) {
    final f = a.findFile(percorso);
    if (f == null) return '';
    return utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  static String _pulisci(String s) => s
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  static String _docx(Uint8List dati) {
    final a = ZipDecoder().decodeBytes(dati);
    final x = _xml(a, 'word/document.xml')
        .replaceAll(RegExp(r'</w:p>'), '\n')
        .replaceAll(RegExp(r'<w:tab/>'), '\t')
        .replaceAll(RegExp(r'<w:br/>'), '\n');
    return _pulisci(x);
  }

  static String _xlsx(Uint8List dati) {
    final a = ZipDecoder().decodeBytes(dati);
    final condivise = RegExp(r'<si>([\s\S]*?)</si>')
        .allMatches(_xml(a, 'xl/sharedStrings.xml'))
        .map((m) => _pulisci(m.group(1)!))
        .toList();
    final out = StringBuffer();
    final fogli = a.files.where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml')).toList()
      ..sort((x, y) => x.name.compareTo(y.name));
    for (final f in fogli) {
      final x = utf8.decode(f.content as List<int>, allowMalformed: true);
      for (final riga in RegExp(r'<row[^>]*>([\s\S]*?)</row>').allMatches(x)) {
        final celle = <String>[];
        for (final c in RegExp(r'<c([^>]*?)(?:/>|>([\s\S]*?)</c>)').allMatches(riga.group(1)!)) {
          final attr = c.group(1) ?? '';
          final corpo = c.group(2) ?? '';
          final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(corpo)?.group(1);
          // Excel non scrive le celle vuote: la colonna viene da r="C5" (15/12/2026).
          final col = RegExp(r'\br="([A-Z]{1,3})\d+"').firstMatch(attr)?.group(1);
          if (col != null) {
            var i = 0;
            for (final u in col.codeUnits) {
              i = i * 26 + (u - 64);
            }
            while (celle.length < i - 1 && celle.length < 200) {
              celle.add('');
            }
          }
          if (attr.contains('t="s"') && v != null) {
            final i = int.tryParse(v);
            celle.add(i != null && i < condivise.length ? condivise[i] : '');
          } else if (attr.contains('t="inlineStr"')) {
            celle.add(_pulisci(corpo));
          } else {
            celle.add(v ?? '');
          }
        }
        if (celle.any((c) => c.trim().isNotEmpty)) out.writeln(celle.join('\t'));
      }
      out.writeln();
    }
    return out.toString();
  }
}
