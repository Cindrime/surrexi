import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'documenti_chat.dart';

/// Esito della rilettura di un file appena creato: [problemi] sono controlli certi
/// (file illeggibile, contenuto perso, tabella storta, simboli grezzi); [testo] è il
/// contenuto da far rileggere a Mira per confrontarlo con la richiesta.
class RapportoDocumento {
  const RapportoDocumento(this.problemi, this.testo, [this.controlli = const []]);
  final List<String> problemi;
  final String testo;

  /// Cosa è stato controllato davvero, da dire a chi ha chiesto il file (15/12/2026):
  /// «riaperto il PDF: 3 pagine, 412 parole», «2 tabelle (15 righe × 4 colonne)».
  final List<String> controlli;
}

/// Mira riapre il file che ha creato prima di dire «fatto» (14/12/2026).
/// Niente rete: si prova senza il pod.
abstract final class ControlloDocumento {
  // Il titolo di una tabella è solo il nome del file: non compare nel contenuto.
  static const _saltate = {'formato', 'nome', 'titolo'};

  /// Testo di tutti i valori di [dati] (i nomi dei campi tecnici sono esclusi).
  static List<String> stringhe(Object? v, [bool radice = true]) {
    if (v is String) return [v];
    if (v is List) return [for (final e in v) ...stringhe(e, false)];
    if (v is Map) {
      return [for (final e in v.entries) if (!(radice && _saltate.contains(e.key))) ...stringhe(e.value, false)];
    }
    if (v is num) return ['$v'];
    return const [];
  }

  /// Il contenuto come lo vedrà chi apre il file, per la rilettura di Mira.
  static String perMira(Map<String, dynamic> dati) {
    final out = StringBuffer();
    final t = dati['titolo'];
    if (t is String && t.trim().isNotEmpty) out.writeln('Titolo: ${t.trim()}');
    void righe(Object? raw) {
      if (raw is! List) return;
      for (final r in raw) {
        if (r is List) {
          out.writeln(r.map((c) => c == null ? '' : '$c').join(' | '));
        } else if (r is Map) {
          out.writeln(r.values.map((c) => c == null ? '' : '$c').join(' | '));
        }
      }
    }

    righe(dati['righe']);
    final fogli = dati['fogli'];
    if (fogli is List) {
      for (final f in fogli) {
        if (f is Map) {
          out.writeln('Foglio ${f['nome'] ?? ''}');
          righe(f['righe']);
        }
      }
    }
    final p = dati['paragrafi'];
    if (p is List) {
      for (final e in p) {
        out.writeln(e is String ? e : jsonEncode(e));
      }
    }
    final s = dati['slide'];
    if (s is List) {
      for (final e in s) {
        if (e is Map) {
          out.writeln('Slide: ${e['titolo'] ?? ''}');
          final punti = e['punti'];
          if (punti is List) {
            for (final x in punti) {
              out.writeln('- $x');
            }
          }
        }
      }
    }
    final c = dati['contenuto'];
    if (c is String) out.writeln(c);
    return out.toString();
  }

  static Future<RapportoDocumento> riapri(DocumentoGenerato file, Map<String, dynamic> dati) async {
    final problemi = <String>[];
    final nomeTipo = file.formato?.nomeFile ?? 'file';
    if (file.byte.isEmpty) return RapportoDocumento(['il $nomeTipo è vuoto'], '');
    String? estratto;
    try {
      estratto = await testoDelFile(file);
    } catch (_) {
      return RapportoDocumento(['il $nomeTipo non si riapre: il file risulta danneggiato'], perMira(dati));
    }
    final controlli = <String>[];
    final parole = estratto == null ? 0 : RegExp(r'[\p{L}\d]+', unicode: true).allMatches(estratto).length;
    final pagine = file.nome.toLowerCase().endsWith('.pdf') ? pagineDelPdf(file.byte) : null;
    final misure = [
      if (pagine != null) '$pagine ${pagine == 1 ? 'pagina' : 'pagine'}',
      if (parole > 0) '$parole parole rilette',
    ];
    controlli.add(misure.isEmpty ? 'riaperto il file' : 'riaperto il file (${misure.join(', ')})');
    controlli.addAll(descriviStruttura(dati));
    // Un PDF da cui non esce testo non si può confrontare: niente falso allarme.
    if (estratto != null && !(file.nome.toLowerCase().endsWith('.pdf') && estratto.trim().isEmpty)) {
      final persa = contenutoPerso(stringhe(dati), estratto);
      if (persa != null) problemi.add(persa);
    }
    problemi.addAll(difettiDeiDati(dati));
    if (problemi.isEmpty) controlli.add('nessun testo perso, righe e colonne a posto');
    return RapportoDocumento(problemi, perMira(dati), controlli);
  }

  static int? pagineDelPdf(List<int> b) {
    try {
      final doc = PdfDocument(inputBytes: b);
      try {
        return doc.pages.count;
      } finally {
        doc.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  /// Tabelle, paragrafi e slide presenti nei dati, detti in breve.
  static List<String> descriviStruttura(Map<String, dynamic> dati) {
    final out = <String>[];
    final tabelle = <List>[
      if (dati['righe'] is List) dati['righe'] as List,
      if (dati['fogli'] is List) for (final f in dati['fogli'] as List) if (f is Map && f['righe'] is List) f['righe'] as List,
    ].where((t) => t.isNotEmpty).toList();
    if (tabelle.isNotEmpty) {
      final misure = [
        for (final t in tabelle)
          '${t.length} righe × ${t.map((r) => r is List ? r.length : r is Map ? r.length : 1).fold<int>(0, (a, b) => a > b ? a : b)} colonne',
      ];
      out.add(tabelle.length == 1 ? 'tabella di ${misure.single}' : '${tabelle.length} tabelle (${misure.take(3).join(', ')})');
    }
    if (dati['paragrafi'] is List && (dati['paragrafi'] as List).isNotEmpty) out.add('${(dati['paragrafi'] as List).length} paragrafi');
    if (dati['slide'] is List && (dati['slide'] as List).isNotEmpty) out.add('${(dati['slide'] as List).length} slide');
    return out;
  }

  /// Riga da accodare quando il file ha passato il controllo.
  static String notaOk(List<String> controlli, {required bool riletto}) {
    final parti = [...controlli, if (riletto) 'riletto e confrontato con la tua richiesta'];
    return parti.isEmpty
        ? 'L’ho riaperto e ricontrollato: contenuto e impaginazione a posto.'
        : 'L’ho riaperto e ricontrollato: ${parti.join('; ')}.';
  }

  /// Testo letto dal file ricreato da zero (zip di Office/OpenDocument, PDF, testo). Null se il formato non si legge.
  static Future<String?> testoDelFile(DocumentoGenerato file) async {
    final f = file.formato;
    final nome = file.nome.toLowerCase();
    final b = file.byte;
    if (nome.endsWith('.pdf') || f == FormatoDocumento.pdf) {
      final doc = PdfDocument(inputBytes: b);
      try {
        if (doc.pages.count == 0) throw const FormatException('PDF senza pagine');
        return PdfTextExtractor(doc).extractText();
      } finally {
        doc.dispose();
      }
    }
    if (const ['.docx', '.xlsx', '.pptx', '.odt', '.ods'].any(nome.endsWith)) {
      final zip = ZipDecoder().decodeBytes(b);
      final parti = zip.files.where((e) => e.isFile && e.name.endsWith('.xml') &&
          (e.name == 'word/document.xml' || e.name == 'xl/sharedStrings.xml' || e.name.startsWith('xl/worksheets/') ||
              e.name.startsWith('ppt/slides/slide') || e.name == 'content.xml')).toList();
      if (parti.isEmpty) throw const FormatException('Nessun contenuto nel file');
      final out = StringBuffer();
      for (final p in parti) {
        out.write(' ${_senzaTag(utf8.decode(p.content as List<int>, allowMalformed: true))}');
      }
      return out.toString();
    }
    if (const ['.csv', '.tsv', '.txt', '.md', '.html', '.json', '.xml', '.rtf'].any(nome.endsWith)) {
      return utf8.decode(b, allowMalformed: true);
    }
    return null;
  }

  static String _senzaTag(String xml) => xml
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', "'");

  static Set<String> _parole(Iterable<String> testi) => {
        for (final t in testi)
          for (final m in RegExp(r'[\p{L}\d]{4,}', unicode: true).allMatches(t.toLowerCase())) m.group(0)!
      };

  /// Messaggio se nel file riaperto manca più del 12% delle parole scritte nei dati.
  static String? contenutoPerso(List<String> daiDati, String estratto) {
    final attese = _parole(daiDati);
    if (attese.length < 5) return null;
    final trovate = _parole([estratto]);
    // Le parole spezzate a fine riga nel PDF si ritrovano lo stesso se si tolgono gli spazi.
    final compatto = estratto.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final mancanti = attese.where((p) => !trovate.contains(p) && !compatto.contains(p)).length;
    if (mancanti / attese.length > 0.12) {
      return 'nel file riaperto manca parte del testo ($mancanti parole su ${attese.length})';
    }
    return null;
  }

  /// Difetti che si vedono già nei dati: tabelle storte, righe vuote, simboli di formattazione grezzi.
  static List<String> difettiDeiDati(Map<String, dynamic> dati) {
    final problemi = <String>[];
    final tabelle = <Object?>[
      if (dati['righe'] != null) dati['righe'],
      if (dati['fogli'] is List) for (final f in dati['fogli'] as List) if (f is Map) f['righe'],
    ];
    for (final raw in tabelle) {
      if (raw is! List || raw.isEmpty) continue;
      // Righe come oggetti sono già rese uniformi dal generatore.
      final liste = raw.whereType<List>().toList();
      if (liste.length < 2) continue;
      final larghezza = liste.first.length;
      final storte = liste.where((r) => r.length != larghezza).length;
      if (storte > 0) problemi.add('$storte righe della tabella hanno un numero di colonne diverso dall\'intestazione ($larghezza)');
      final vuote = liste.where((r) => r.every((c) => c == null || '$c'.trim().isEmpty)).length;
      if (vuote > 0) problemi.add('$vuote righe della tabella sono vuote');
      if (liste.length == 1) problemi.add('la tabella ha solo l\'intestazione');
      for (var j = 0; j < larghezza; j++) {
        if (liste.length > 2 && liste.skip(1).every((r) => j >= r.length || r[j] == null || '${r[j]}'.trim().isEmpty)) {
          problemi.add('la colonna ${j + 1} è tutta vuota');
          break;
        }
      }
    }
    final p = dati['paragrafi'];
    if (p is List) {
      final testi = p.whereType<String>().toList();
      if (testi.isEmpty) problemi.add('il documento non ha paragrafi');
      if (testi.any((t) => RegExp(r'^\s*\|.*\|\s*$').hasMatch(t) || t.contains('|---'))) {
        problemi.add('c\'è una tabella scritta con le barre «|» invece di una tabella vera');
      }
      if (testi.any((t) => t.contains('**') || RegExp(r'^\s*`{3}').hasMatch(t))) {
        problemi.add('nel testo restano simboli di formattazione grezzi (** o ```)');
      }
      final visti = <String>{};
      final doppi = testi.where((t) => t.trim().length > 40 && !visti.add(t.trim())).length;
      if (doppi > 0) problemi.add('$doppi paragrafi sono ripetuti identici');
    }
    return problemi;
  }

  /// Richiesta di correzione da dare a Mira se il primo file ha difetti.
  static String correzione(List<String> problemi) =>
      'Rifai il file correggendo questi difetti del precedente: ${problemi.take(5).join('; ')}.';
}
