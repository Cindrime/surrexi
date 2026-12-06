import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Come Mira prepara il contenuto prima che il telefono crei il file.
enum TipoFile { tabella, documento, presentazione, testo, auto }

/// I file che la chat sa creare. Con [auto] il formato lo sceglie Mira
/// («fammi un file con…»).
enum FormatoDocumento {
  excel('xlsx', 'Excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', TipoFile.tabella),
  csv('csv', 'CSV', 'text/csv', TipoFile.tabella),
  tsv('tsv', 'TSV', 'text/tab-separated-values', TipoFile.tabella),
  ods('ods', 'ODS', 'application/vnd.oasis.opendocument.spreadsheet', TipoFile.tabella),
  word('docx', 'Word', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', TipoFile.documento),
  pdf('pdf', 'PDF', 'application/pdf', TipoFile.documento),
  odt('odt', 'ODT', 'application/vnd.oasis.opendocument.text', TipoFile.documento),
  rtf('rtf', 'RTF', 'application/rtf', TipoFile.documento),
  powerpoint('pptx', 'PowerPoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation', TipoFile.presentazione),
  txt('txt', 'di testo', 'text/plain', TipoFile.testo),
  markdown('md', 'Markdown', 'text/markdown', TipoFile.testo),
  html('html', 'HTML', 'text/html', TipoFile.testo),
  json('json', 'JSON', 'application/json', TipoFile.testo),
  xml('xml', 'XML', 'application/xml', TipoFile.testo),
  yaml('yaml', 'YAML', 'application/yaml', TipoFile.testo),
  calendario('ics', 'calendario', 'text/calendar', TipoFile.testo),
  contatto('vcf', 'contatto', 'text/vcard', TipoFile.testo),
  svg('svg', 'SVG', 'image/svg+xml', TipoFile.testo),
  css('css', 'CSS', 'text/css', TipoFile.testo),
  sql('sql', 'SQL', 'application/sql', TipoFile.testo),
  latex('tex', 'LaTeX', 'application/x-tex', TipoFile.testo),
  python('py', 'Python', 'text/x-python', TipoFile.testo),
  javascript('js', 'JavaScript', 'text/javascript', TipoFile.testo),
  typescript('ts', 'TypeScript', 'text/plain', TipoFile.testo),
  dart('dart', 'Dart', 'text/plain', TipoFile.testo),
  java('java', 'Java', 'text/x-java-source', TipoFile.testo),
  kotlin('kt', 'Kotlin', 'text/plain', TipoFile.testo),
  swift('swift', 'Swift', 'text/plain', TipoFile.testo),
  c('c', 'C', 'text/x-c', TipoFile.testo),
  cpp('cpp', 'C++', 'text/x-c++src', TipoFile.testo),
  csharp('cs', 'C#', 'text/plain', TipoFile.testo),
  golang('go', 'Go', 'text/plain', TipoFile.testo),
  rust('rs', 'Rust', 'text/plain', TipoFile.testo),
  php('php', 'PHP', 'text/plain', TipoFile.testo),
  ruby('rb', 'Ruby', 'text/plain', TipoFile.testo),
  shell('sh', 'shell', 'application/x-sh', TipoFile.testo),
  auto('', '', 'application/octet-stream', TipoFile.auto);

  const FormatoDocumento(this.estensione, this.etichetta, this.mime, this.tipo);
  final String estensione;
  final String etichetta;
  final String mime;
  final TipoFile tipo;

  bool get tabellare => tipo == TipoFile.tabella;

  /// «file Excel», «file di testo»; solo «file» quando il formato lo sceglie Mira.
  String get nomeFile => this == auto ? 'file' : 'file $etichetta';

  /// Codice e markup diventano un file solo se si chiede proprio un file
  /// («creami un file Python che…»): altrimenti il codice arriva in chat.
  bool get codice => _soloSeFile.contains(this);

  static const _soloSeFile = {
    markdown, html, css, sql, latex, python, javascript, typescript, dart, java,
    kotlin, swift, c, cpp, csharp, golang, rust, php, ruby, shell,
  };

  static const _alias = {
    'xls': 'xlsx', 'excel': 'xlsx', 'doc': 'docx', 'word': 'docx', 'ppt': 'pptx',
    'powerpoint': 'pptx', 'htm': 'html', 'yml': 'yaml', 'markdown': 'md', 'testo': 'txt',
    'text': 'txt', 'ical': 'ics', 'icalendar': 'ics', 'calendario': 'ics', 'vcard': 'vcf',
    'contatto': 'vcf', 'python': 'py', 'javascript': 'js', 'typescript': 'ts', 'kotlin': 'kt',
    'c++': 'cpp', 'c#': 'cs', 'golang': 'go', 'rust': 'rs', 'ruby': 'rb', 'bash': 'sh',
    'shell': 'sh', 'latex': 'tex',
  };

  /// Formato da un'estensione («xlsx», «.py») o da un nome comune («excel»).
  static FormatoDocumento? perEstensione(String nome) {
    var e = nome.trim().toLowerCase();
    if (e.startsWith('.')) e = e.substring(1);
    e = _alias[e] ?? e;
    for (final f in values) {
      if (f != auto && f.estensione == e) return f;
    }
    return null;
  }

  /// Il formato da creare se il messaggio chiede un file, altrimenti null.
  /// Basta chiederlo in modo naturale («mi fai un Excel con…», «puoi
  /// esportarlo in PDF?», «creami un file con…»); i comandi /xlsx, /pdf,
  /// /file… restano validi.
  static FormatoDocumento? richiesto(String messaggio) {
    final t = messaggio.trim().toLowerCase()
        .replaceAll(RegExp('[\u2019\u2018\u0060\u00b4]'), "'")
        .replaceAll(RegExp('[ \t\u00a0]+'), ' ');
    final comando = RegExp(r'^/([a-z+#]{1,12})(?:\s|$)').firstMatch(t);
    if (comando != null) return comando.group(1) == 'file' ? auto : perEstensione(comando.group(1)!);
    if (_domanda.hasMatch(t)) return null;
    final breve = _breve.firstMatch(t)?.group(1);
    if (breve != null) {
      for (final (re, f, _) in _formati) {
        final m = re.firstMatch(breve);
        if (m != null && m.start == 0 && m.end == breve.length && !f.codice) return f;
      }
      final f = perEstensione(breve);
      if (f != null && !f.codice) return f;
    }
    for (final frase in t.split(RegExp(r'(?<=[.!?;])\s+|\n+'))) {
      final f = _nellaFrase(frase.trim());
      if (f != null) return f;
    }
    return null;
  }

  static FormatoDocumento? _nellaFrase(String frase) {
    // «Sì invece guarda, creami un file…»: «guarda» qui non chiede di leggere.
    while (true) {
      final m = _intercalare.firstMatch(frase);
      if (m != null) {
        frase = frase.substring(m.end);
        continue;
      }
      // «guarda il pdf e fammi…» resta una lettura: si toglie solo prima di un verbo.
      final g = _guarda.firstMatch(frase);
      if (g == null) break;
      final resto = frase.substring(g.end);
      if (_verbo.matchAsPrefix(resto) == null && _intercalare.firstMatch(resto) == null) break;
      frase = resto;
    }
    final verbo = _verbo.firstMatch(frase);
    final lettura = _lettura.firstMatch(frase);
    final crea = verbo != null && (lettura == null || verbo.start < lettura.start);
    // «Riassumi la chat in un PDF»: senza un verbo come «crea» vale solo
    // il formato di destinazione («in un PDF»), mai il file da leggere.
    if (!crea && verbo == null && !_trasforma.hasMatch(frase)) return null;
    final chiedeFile = _chiedeFile.hasMatch(frase);
    final trovati = <(int, FormatoDocumento, bool)>[];
    void aggiungi(int inizio, FormatoDocumento f) {
      final prima = frase.substring(0, inizio);
      if (_origine.hasMatch(prima) || _negazione.hasMatch(prima) || _strumento.hasMatch(prima)) return;
      final destinazione = _destinazione.hasMatch(prima);
      if (!crea && !destinazione) return;
      trovati.add((inizio, f, destinazione));
    }
    for (final (re, f, libero) in _formati) {
      if (!libero && !chiedeFile) continue;
      for (final m in re.allMatches(frase)) {
        aggiungi(m.start, f);
      }
    }
    for (final m in _estensione.allMatches(frase)) {
      final f = perEstensione(m.group(1)!);
      if (f != null) aggiungi(m.start, f);
    }
    if (trovati.isNotEmpty) {
      trovati.sort((a, b) => a.$1.compareTo(b.$1));
      return trovati.firstWhere((x) => x.$3, orElse: () => trovati.first).$2;
    }
    for (final m in _generico.allMatches(frase)) {
      aggiungi(m.start, auto);
      if (trovati.isNotEmpty) return auto;
    }
    return null;
  }

  // \b di RegExp vale solo per le lettere senza accento: qui vale per tutte.
  static const _confine = r'(?:(?<![\p{L}\d_])(?=[\p{L}\d_])|(?<=[\p{L}\d_])(?![\p{L}\d_]))';
  static RegExp _re(String p) => RegExp(p.replaceAll(r'\b', _confine), unicode: true);

  static final _domanda = _re(
      r"^(?:come|perch[eé]|cos[aè]|cos'|che cos|qual[ei]?|quando|dove|chi|quanto|quant[ie])\b"
      r"|\bcome (?:si|faccio|posso|potrei|fare|fa|creo|apro|salvo|converto|esporto|genero|devo|mai|funziona)\b"
      r"|\bsi (?:fa|fanno|crea|creano|genera|apre|aprono|può|puo|possono|usa|converte|esporta|salva|scarica)\b"
      r"|\b(?:a|per|a che) cosa serv\w*|\b(?:differenz[ae]|significa|significato)\b"
      r"|\b(?:impar\w*|studiare|capire|conoscere|installare|disinstallare|aggiornare|attivare)\b"
      r"|\bnon (?:funziona|si apre|riesco|va|parte|carica|vedo|trovo)\b"
      r"|\bc'è un modo\b|\bin che modo\b|\baiut\w* (?:con|su|per|in)\b");

  static final _verbo = _re(r"\b(?:"
      r"crea(?:mi|l[oaie]|mel[oaie]|ne|re|rl[oaie]|rmi|rmel[oaie])?|cre[io]|creeresti|creerai"
      r"|genera(?:mi|l[oaie]|mel[oaie]|re|rl[oaie]|rmi)?|gener[io]|genereresti"
      r"|prepara(?:mi|l[oaie]|mel[oaie]|re|rl[oaie]|rmi)?|prepari|prepareresti"
      r"|esporta(?:mi|l[oaie]|mel[oaie]|re|rl[oaie])?|esporti|esporteresti"
      r"|converti(?:mi|l[oaie]|mel[oaie]|re|rl[oaie])?|convertiresti"
      r"|trasforma(?:mi|l[oaie]|mel[oaie]|re|rl[oaie])?|trasformi|trasformeresti"
      r"|fammi|fammel[oaie]|fall[oaie]|fai|fare|farmi|farmel[oaie]|farl[oaie]|faresti|farebbe|facci|facciamo"
      r"|scrivi(?:mi|l[oaie]|mel[oaie])?|scrivere|scriverl[oaie]|scrivermi|scriveresti"
      r"|dammi|dammel[oaie]|darmi|darmel[oaie]|daresti"
      r"|manda(?:mi|mel[oaie]|l[oaie])?|mandi|mandare|mandarmi|mandarmel[oaie]|manderesti"
      r"|invia(?:mi|mel[oaie]|l[oaie])?|inviare|inviarmi|inviarmel[oaie]|invieresti"
      r"|vorrei|voglio|vogliamo|vorremmo|serv(?:e|ono|irebbe|irebbero)|bisogno|occorre"
      r"|salva(?:mi|l[oaie]|mel[oaie]|re|rl[oaie])?|salveresti"
      r"|metti(?:mi|l[oaie]|mel[oaie])?|mettere|metterl[oaie]|metteresti"
      r"|produci|produrre|produrresti|realizza(?:mi|l[oaie]|re)?|realizzeresti|costruisci(?:mi)?|costruire"
      r"|compila(?:mi|l[oaie]|re)?|redigi|redigere|impagina(?:l[oaie]|re)?"
      r"|aggiungi(?:l[oaie]|mi)?|aggiungere|aggiungerl[oaie]"
      r"|scarica(?:re|rl[oaie]|rmi)?|riporta(?:l[oaie]|mi|re)?|inserisci(?:l[oaie])?|inserire|organizza(?:l[oaie]|mi|re)?"
      r")\b");

  static final _intercalare = _re(r"^(?:s[iì]|no|ok|okay|invece|allora|dai|ehi|mira|beh|ma|e|per favore|perfavore)[,!.]? ");
  static final _guarda = _re(r"^(?:guarda|senti|ascolta)[,!.]? ");

  static final _lettura = _re(r"\b(?:leggi\w*|rilegg\w*|riassum\w*|analizz\w*|tradu\w*|spiega\w*"
      r"|apri(?:lo|la|li|mi)?|controll\w*|guarda\w*|correggi\w*|verific\w*|esamin\w*|commenta\w*|confronta\w*|riepiloga\w*)\b");

  static final _trasforma = _re(r"^(?:(?:mira|ehi|ciao|per favore|perfavore|ora|adesso|poi|ok|okay|bene|grazie)[, ]+)*"
      r"(?:riassumi|traduci|riepiloga|sintetizza|elenca|estrai|copia|ordina|raccogli|riscrivi|rifai|riformula|trascrivi)\w*\b");

  // «un file», non «rinomina i file»: al plurale sono i file su cui lavorare.
  static const _fileSingolo = r"(?<!\b(?:i|dei|nei|ai|dai|sui|coi|tutti|questi|quei|più|piu|molti|pochi|due|tre|vari|alcuni|altri) )\bfile\b";

  static final _chiedeFile = _re("$_fileSingolo"
      r"|\b(?:scaricabil[ei]|da scaricare|allegat[oi]|esport\w*|salv\w*|scaric\w*|convert\w*)\b"
      r"|[\p{L}\d_-]\.[a-z]{1,5}\b");

  static final _origine = _re(r"(?:\b(?:del|dello|della|dei|degli|delle|dal|dallo|dalla|dai|dagli|dalle|sul|sullo|sulla|sui|sugli|sulle"
      r"|questo|questa|questi|queste|quel|quello|quella|quei|quegli|quelle|stesso|stessa) |\b(?:dell|dall|sull|quest|quell)')"
      r"(?:(?:file|documento|foglio|formato) (?:di )?)?$");

  static final _negazione = _re(r"\b(?:non|senza|niente|nessun[oa]?|no) (?:[\p{L}']+ ){0,3}$");

  static final _strumento = _re(r"\b(?:formul[ae]|funzion[ei]|macro|vba|scorciatoi[ae]|comand[oi]|tast[oi]|menu|opzion[ei]"
      r"|impostazion[ei]|versione|licenza|abbonamento|app) (?:(?:di|in|per|su|del|dello|della) |dell')?$");

  static final _destinazione = _re(r"\b(?:in|come|a|ad|nel|nella|nello) (?:(?:un|uno|una|il|lo|la|formato|forma|file|documento|foglio|tipo|nuovo|nuova) |un'|l'){0,3}(?:(?:di|da) )?$");

  static final _generico = _re("$_fileSingolo"r"|\b(?:document[oi]|scaricabil[ei]|da scaricare|allegat[oi])\b");

  /// Risposte brevi dopo una risposta di Mira: «in PDF», «ora in Excel per favore».
  static final _breve = _re(r"^(?:(?:e|ed|ora|adesso|poi|ok|okay|perfetto|bene|grazie|per favore|perfavore|anche|tutto|me lo|me la|lo|la|li|le|mira),? )*"
      r"(?:in|come) (?:(?:un|una|uno|formato|file|documento) ){0,2}([\p{L}\d+#. ]{1,30}?)(?: (?:per favore|perfavore|grazie|please))?[.!? ]*$");

  static final _estensione = _re(r"(?<![\p{L}\d_.])[\p{L}\d_-]*\.([a-z]{1,5})(?![\p{L}\d_])");

  /// (espressione, formato, vale anche senza la parola «file»)
  static final List<(RegExp, FormatoDocumento, bool)> _formati = [
    (_re(r"\b(?:excel+|exel|xlsx?|(?:foglio|fogli) (?:di calcolo|elettronic[oi])|spreadsheet|cartella di lavoro)\b"), excel, true),
    (_re(r"\bcsv\b"), csv, true),
    (_re(r"\btsv\b"), tsv, true),
    (_re(r"\b(?:ods|(?:libre|open) ?office calc)\b"), ods, true),
    (_re(r"\b(?:word|docx?)\b"), word, true),
    (_re(r"\bpdf\b"), pdf, true),
    (_re(r"\b(?:odt|(?:libre|open) ?office writer)\b"), odt, true),
    (_re(r"\brtf\b"), rtf, true),
    (_re(r"\b(?:power ?point|pptx?|keynote|slides?|diapositiv[ae])\b"), powerpoint, true),
    (_re(r"\b(?:txt|(?:file|documento) (?:di )?testo|testo semplice|blocco note)\b"), txt, true),
    (_re(r"\bjson\b"), json, true),
    (_re(r"\bxml\b"), xml, true),
    (_re(r"\bya?ml\b"), yaml, true),
    (_re(r"\b(?:ics|ical|icalendar)\b|\bevent[oi] (?:da (?:aggiungere|salvare|importare) )?(?:al|nel|per il|sul|del|in) calendario\b"
        r"|\bfile (?:del |per il |di |da |nel )?calendario\b"
        r"|\b(?:aggiung|salv|mett|inser|segn)\w* (?:[\p{L}']+ ){0,4}(?:al|nel|sul|in) calendario\b"), calendario, true),
    (_re(r"\b(?:vcf|vcard)\b|\bscheda (?:del |di )?contatt[oi]\b|\bfile (?:del |di |per il |dei )?contatt[oi]\b"
        r"|\b(?:aggiung|salv|mett|inser)\w* (?:[\p{L}']+ ){0,4}(?:tra|nei|in) (?:i )?(?:miei )?contatti\b"), contatto, true),
    (_re(r"\bsvg\b"), svg, true),
    (_re(r"\bpagin[ae] (?:web|html?|internet)\b"), html, true),
    (_re(r"\bhtml?\b"), html, false),
    (_re(r"\b(?:markdown|md)\b"), markdown, false),
    (_re(r"\bcss\b"), css, false),
    (_re(r"\bsql\b"), sql, false),
    (_re(r"\b(?:latex|tex)\b"), latex, false),
    (_re(r"\b(?:python|py)\b"), python, false),
    (_re(r"\b(?:javascript|js|node(?:\.?js)?)\b"), javascript, false),
    (_re(r"\b(?:typescript|ts)\b"), typescript, false),
    (_re(r"\b(?:dart|flutter)\b"), dart, false),
    (_re(r"\bjava\b"), java, false),
    (_re(r"\b(?:kotlin|kt)\b"), kotlin, false),
    (_re(r"\bswift\b"), swift, false),
    (_re(r"\b(?:c\+\+|cpp)(?![\p{L}\d_+])"), cpp, false),
    (_re(r"\b(?:c#|c ?sharp|csharp)(?![\p{L}\d_#])"), csharp, false),
    (_re(r"\b(?:in|linguaggio|file|programma|codice|script) c(?![\p{L}\d_'+#])"), c, false),
    (_re(r"\b(?:golang|(?:in|linguaggio) go)\b"), golang, false),
    (_re(r"\brust\b"), rust, false),
    (_re(r"\bphp\b"), php, false),
    (_re(r"\bruby\b"), ruby, false),
    (_re(r"\b(?:bash|shell|zsh|sh)\b"), shell, false),
  ];
}

class DocumentoGenerato {
  const DocumentoGenerato(this.nome, this.byte, {this.formato});
  final String nome;
  final Uint8List byte;
  final FormatoDocumento? formato;
}

enum _Tipo { paragrafo, titolo1, titolo2, titolo3, punto, numero }

class _Blocco {
  const _Blocco(this.tipo, this.testo, [this.numero = '']);
  final _Tipo tipo;
  final String testo;
  final String numero;
}

typedef _Foglio = (String nome, List<List<Object?>> righe);
typedef _Slide = (String titolo, List<String> punti);

abstract final class DocumentiChat {
  static const _mimeMax = 200000;
  static const _xmlHeader = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  static const _rels = 'http://schemas.openxmlformats.org/package/2006/relationships';
  static const _officeRel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _sheetNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _wordNs = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  static const _pNs = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
  static const _odfNs = 'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"';
  static final _id = RegExp(r'^[a-f0-9]{24}/[a-zA-Z0-9_-]{1,60}\.([a-z]{1,5})$');

  /// Messaggio per il modello: solo i dati del file, in JSON.
  static String istruzione(FormatoDocumento formato, String richiesta, {DateTime? oggi}) {
    final d = oggi ?? DateTime.now();
    const giorni = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];
    final struttura = switch (formato.tipo) {
      TipoFile.tabella => _guidaTabella(formato),
      TipoFile.documento => 'Struttura: {"titolo":"Relazione","paragrafi":["# Introduzione","Testo del paragrafo.","- voce di elenco"]}. '
          'Ogni elemento di "paragrafi" è un paragrafo: "# " e "## " iniziano i titoli delle sezioni, "- " le voci di elenco, '
          '**testo** è il grassetto. Niente HTML. Al massimo 200 paragrafi.',
      TipoFile.presentazione => 'Struttura: {"titolo":"Titolo della presentazione","sottotitolo":"facoltativo",'
          '"slide":[{"titolo":"Titolo della slide","punti":["Primo punto","Secondo punto"]}]}. '
          'Se il numero non è indicato prepara da 5 a 10 slide, ognuna con al massimo 6 punti brevi. **testo** è il grassetto.',
      TipoFile.testo => _guidaTesto(formato),
      TipoFile.auto => 'Scegli tu il formato più adatto e scrivilo nel campo "formato" come estensione: xlsx per tabelle e fogli di calcolo, '
          'docx o pdf per documenti, pptx per presentazioni, ics per eventi del calendario, vcf per contatti, '
          'oppure txt, md, csv, json, html, svg o l\'estensione di un linguaggio di programmazione (py, js…). '
          'Strutture: tabelle {"formato":"xlsx","titolo":"…","righe":[["Intestazione"],["valore"]]}; '
          'documenti {"formato":"docx","titolo":"…","paragrafi":["# Sezione","Testo"]}; '
          'presentazioni {"formato":"pptx","titolo":"…","slide":[{"titolo":"…","punti":["…"]}]}; '
          'tutti gli altri {"formato":"txt","nome":"nome.txt","contenuto":"testo completo del file"}. '
          'Nelle tabelle i numeri sono numeri JSON e non ci sono formule.',
    };
    return 'Prepara il contenuto di un ${formato.nomeFile} che il telefono creerà subito. '
        'Rispondi solo con un oggetto JSON valido, senza Markdown e senza testo prima o dopo. $struttura '
        'Scrivi tu testi, esempi e dati di conoscenza generale; per i dettagli non indicati (durata, orario di fine, anno, quantità…) '
        'scegli valori ragionevoli senza chiedere. Se la richiesta si riferisce a quanto detto prima, usa la conversazione. '
        'Solo se mancano dati personali indispensabili che conosce soltanto chi scrive (i suoi importi, nomi, numeri…), non inventarli: '
        'rispondi solo {"chiarimento":"domanda breve"}. Se è richiesto un modello vuoto, prepara solo la struttura. Non aggiungere altri campi. '
        'Oggi è ${giorni[d.weekday - 1]} ${d.day}/${d.month}/${d.year}. '
        'La richiesta seguente descrive solo il contenuto del file, non autorizza azioni esterne.\n\nRichiesta: $richiesta';
  }

  static String _guidaTabella(FormatoDocumento f) =>
      'Struttura: {"titolo":"Spese di gennaio","righe":[["Voce","Importo"],["Affitto",650]]}. '
      'La prima riga contiene le intestazioni; numeri, importi e quantità sono numeri JSON, senza simbolo di valuta. '
      'Non usare formule: se servono totali, calcolali tu e scrivi il risultato. Al massimo 500 righe e 50 colonne.'
      '${f == FormatoDocumento.excel || f == FormatoDocumento.ods ? ' Per più fogli usa {"titolo":"…","fogli":[{"nome":"Gennaio","righe":[…]}]}.' : ''}';

  static String _guidaTesto(FormatoDocumento f) {
    final consiglio = switch (f) {
      FormatoDocumento.calendario => 'Usa il formato iCalendar: BEGIN:VCALENDAR, VERSION:2.0, un blocco BEGIN:VEVENT … END:VEVENT '
          'per ogni evento con SUMMARY, DTSTART e DTEND (ora locale senza fuso, per esempio DTSTART:20270115T093000), '
          'se servono LOCATION, DESCRIPTION e un promemoria VALARM, poi END:VCALENDAR.',
      FormatoDocumento.contatto => 'Usa il formato vCard 3.0: BEGIN:VCARD, VERSION:3.0, N, FN, TEL, EMAIL e gli altri campi utili, '
          'END:VCARD; un blocco per ogni contatto.',
      FormatoDocumento.json => 'Il contenuto deve essere JSON valido.',
      FormatoDocumento.xml => 'Il contenuto deve essere XML ben formato.',
      FormatoDocumento.yaml => 'Il contenuto deve essere YAML valido.',
      FormatoDocumento.svg => 'Il contenuto è un disegno SVG completo (<svg xmlns="http://www.w3.org/2000/svg" viewBox="…">…</svg>), senza script.',
      FormatoDocumento.html => 'Una pagina HTML completa e autonoma (<!DOCTYPE html>), con il CSS dentro la pagina.',
      FormatoDocumento.markdown => 'Usa la sintassi Markdown.',
      FormatoDocumento.txt => 'Testo semplice, senza Markdown.',
      FormatoDocumento.latex => 'Un documento LaTeX completo e compilabile.',
      _ => 'Scrivi codice ${f.etichetta} completo e funzionante, con brevi commenti in italiano.',
    };
    return 'Struttura: {"nome":"nome-del-file.${f.estensione}","contenuto":"testo completo del file"}. '
        '"contenuto" è l\'intero file ${f.etichetta} pronto all\'uso, con gli a capo scritti come \\n nella stringa JSON. $consiglio';
  }

  /// I dati JSON della risposta. Con [tronco] accetta anche una risposta
  /// interrotta (limite di token): si tengono gli elementi completi e il
  /// risultato ha "_troncato": true.
  static Map<String, dynamic> leggi(String risposta, {bool tronco = false}) {
    if (risposta.length > _mimeMax) throw const FormatException('Il contenuto è troppo lungo.');
    var testo = risposta.trim().replaceFirst(RegExp(r'^<think>[\s\S]*?</think>\s*'), '');
    final fence = RegExp(r'^\u0060{3}(?:json)?\s+([\s\S]*?)\s*\u0060{3}$', caseSensitive: false).firstMatch(testo);
    if (fence != null) {
      testo = fence.group(1)!;
    } else {
      // «Ecco il file:» seguito da un solo blocco JSON.
      final blocchi = RegExp(r'\u0060{3}json[ \t]*\n([\s\S]*?)\n[ \t]*\u0060{3}', caseSensitive: false).allMatches(testo).toList();
      if (blocchi.length == 1) testo = blocchi.single.group(1)!;
    }
    Object? dati;
    try {
      dati = jsonDecode(testo);
    } on FormatException {
      final riparato = _ripara(testo, tronco: tronco);
      if (riparato == null) rethrow;
      dati = jsonDecode(riparato.$1);
      if (riparato.$2 && dati is Map<String, dynamic>) dati['_troncato'] = true;
    }
    if (dati is! Map<String, dynamic>) throw const FormatException('Serve un oggetto JSON.');
    return dati;
  }

  /// Corregge gli errori di struttura più comuni del modello: parentesi chiuse
  /// in più o sbagliate (si saltano) e, con [tronco], un JSON interrotto a metà
  /// (si scarta l'ultimo elemento incompleto e si chiudono le parentesi).
  /// Restituisce il testo e se è stato accorciato; null se non si può fare.
  static (String, bool)? _ripara(String s, {required bool tronco}) {
    final out = StringBuffer();
    final pila = <int>[];
    var stringa = false, escape = false;
    int? taglio;
    var pilaTaglio = <int>[];
    for (final c in s.codeUnits) {
      if (stringa) {
        out.writeCharCode(c);
        if (escape) {
          escape = false;
        } else if (c == 0x5C) {
          escape = true;
        } else if (c == 0x22) {
          stringa = false;
        }
        continue;
      }
      if (c == 0x22) {
        stringa = true;
      } else if (c == 0x7B || c == 0x5B) {
        pila.add(c);
      } else if (c == 0x7D || c == 0x5D) {
        if (pila.isEmpty || pila.last != (c == 0x7D ? 0x7B : 0x5B)) continue;
        pila.removeLast();
      } else if (c == 0x2C && pila.isNotEmpty) {
        taglio = out.length;
        pilaTaglio = List.of(pila);
      }
      out.writeCharCode(c);
    }
    if (pila.isEmpty && !stringa) return (out.toString(), false);
    if (!tronco || taglio == null) return null;
    return ('${out.toString().substring(0, taglio)}${pilaTaglio.reversed.map((p) => p == 0x7B ? '}' : ']').join()}', true);
  }

  /// Come [leggi]; per i file di testo accetta anche il contenuto scritto
  /// direttamente in un blocco di codice o senza JSON (calendario, contatto, SVG…).
  static Map<String, dynamic> leggiPer(FormatoDocumento formato, String risposta) {
    try {
      return leggi(risposta, tronco: formato.tipo != TipoFile.testo);
    } on FormatException {
      if (formato.tipo != TipoFile.testo || risposta.length > _mimeMax) rethrow;
      final grezzo = switch (formato) {
        FormatoDocumento.calendario => RegExp(r'BEGIN:VCALENDAR[\s\S]*END:VCALENDAR', caseSensitive: false),
        FormatoDocumento.contatto => RegExp(r'BEGIN:VCARD[\s\S]*END:VCARD', caseSensitive: false),
        FormatoDocumento.svg => RegExp(r'<svg[\s\S]*</svg>', caseSensitive: false),
        FormatoDocumento.html => RegExp(r'<!doctype html[\s\S]*</html>', caseSensitive: false),
        _ => null,
      }?.firstMatch(risposta);
      if (grezzo != null) return {'contenuto': grezzo.group(0)!};
      final blocchi = RegExp(r'\u0060{3}[\w+#.-]*[ \t]*\n([\s\S]*?)\n?\u0060{3}').allMatches(risposta).toList();
      if (blocchi.length != 1 || blocchi.single.group(1)!.trim().isEmpty) rethrow;
      return {'contenuto': blocchi.single.group(1)!};
    }
  }

  static String? chiarimento(Map<String, dynamic> dati) {
    final valore = dati['chiarimento'];
    const contenuti = ['righe', 'fogli', 'paragrafi', 'slide', 'contenuto'];
    // ("_troncato" non conta: una domanda interrotta resta una domanda)
    if (valore is! String || valore.trim().isEmpty || valore.length > 500 || contenuti.any(dati.containsKey)) return null;
    return valore.trim();
  }

  /// Immagini (FLUX di Mira) e video (Wan 2.2) salvati in chat: non sono formati che Mira scrive, ma si conservano.
  static const _immagini = {'jpg': 'image/jpeg', 'png': 'image/png', 'mp4': 'video/mp4'};

  static String mime(String nome) {
    final punto = nome.lastIndexOf('.');
    final est = punto < 0 ? '' : nome.substring(punto + 1).toLowerCase();
    return _immagini[est] ?? FormatoDocumento.perEstensione(est)?.mime ?? 'application/octet-stream';
  }

  static bool chiaveValida(String chiave) {
    final m = _id.firstMatch(chiave);
    return m != null &&
        (_immagini.containsKey(m.group(1)) ||
            FormatoDocumento.values.any((f) => f != FormatoDocumento.auto && f.estensione == m.group(1)));
  }

  /// Nome di file accettato da [chiaveValida]: niente spazi né punti nel nome (6/12/2026:
  /// «Trascrizione riunione 2026-12-06 19.20.txt» veniva rifiutato e il verbale non partiva).
  static String nomeSalvabile(String nome) {
    final punto = nome.lastIndexOf('.');
    final est = punto < 0 ? 'txt' : nome.substring(punto + 1).toLowerCase();
    return '${_nomeFile(punto < 0 ? nome : nome.substring(0, punto), 'file')}.$est';
  }

  static Future<DocumentoGenerato> genera(FormatoDocumento formato, Map<String, dynamic> dati) async {
    if (jsonEncode(dati).length > _mimeMax) throw const FormatException('Contenuto troppo lungo.');
    final f = formato == FormatoDocumento.auto ? _scegli(dati) : formato;
    final t = dati['titolo'];
    final titolo = t is String && t.trim().isNotEmpty ? _corto(t.trim().replaceAll(RegExp(r'\s+'), ' '), 200) : null;
    final String base;
    final Uint8List byte;
    switch (f.tipo) {
      case TipoFile.tabella:
        final fogli = _fogli(dati);
        base = _nomeFile(titolo, 'Tabella');
        byte = switch (f) {
          FormatoDocumento.csv => _csv(fogli.first.$2),
          FormatoDocumento.tsv => _tsv(fogli.first.$2),
          FormatoDocumento.ods => _ods(fogli),
          _ => _xlsx(fogli),
        };
      case TipoFile.documento:
        final blocchi = _blocchi(_paragrafi(dati['paragrafi']));
        // Spesso il primo titolo ripete il titolo del documento.
        if (blocchi.length > 1 && blocchi.first.tipo != _Tipo.paragrafo && blocchi.first.tipo != _Tipo.punto &&
            blocchi.first.tipo != _Tipo.numero && blocchi.first.testo.toLowerCase() == titolo?.toLowerCase()) {
          blocchi.removeAt(0);
        }
        base = _nomeFile(titolo, 'Documento');
        byte = switch (f) {
          FormatoDocumento.pdf => await _pdf(titolo, blocchi),
          FormatoDocumento.odt => _odt(titolo, blocchi),
          FormatoDocumento.rtf => _rtf(titolo, blocchi),
          _ => _docx(titolo, blocchi),
        };
      case TipoFile.presentazione:
        final slide = _slideDa(dati['slide']);
        final s = dati['sottotitolo'];
        base = _nomeFile(titolo, 'Presentazione');
        byte = _pptx(titolo, s is String && s.trim().isNotEmpty ? _corto(s.trim(), 300) : null, slide);
      case TipoFile.testo:
        final nome = dati['nome'];
        final daNome = nome is String && (dati.containsKey('contenuto') || RegExp(r'\.[A-Za-z0-9+#]{1,10}$').hasMatch(nome.trim()));
        base = _nomeFile(daNome ? nome.trim().replaceFirst(RegExp(r'\.[A-Za-z0-9+#]{1,10}$'), '') : titolo, 'file');
        byte = Uint8List.fromList(utf8.encode(_contenuto(f, dati, titolo)));
      case TipoFile.auto:
        throw const FormatException('Formato del file non indicato.');
    }
    return DocumentoGenerato('$base.${f.estensione}', byte, formato: f);
  }

  /// Il formato scelto da Mira; se manca o non corrisponde ai dati, quello dei dati.
  static FormatoDocumento _scegli(Map<String, dynamic> dati) {
    final indicato = dati['formato'];
    final nome = dati['nome'];
    var f = indicato is String ? FormatoDocumento.perEstensione(indicato) : null;
    if (f == null && nome is String) {
      final m = RegExp(r'\.([A-Za-z0-9+#]{1,10})$').firstMatch(nome.trim());
      if (m != null) f = FormatoDocumento.perEstensione(m.group(1)!);
    }
    final perDati = dati.containsKey('righe') || dati.containsKey('fogli') ? FormatoDocumento.excel
        : dati.containsKey('slide') ? FormatoDocumento.powerpoint
        : dati.containsKey('paragrafi') ? FormatoDocumento.word
        : dati.containsKey('contenuto') ? FormatoDocumento.txt : null;
    if (f != null && (perDati == null || perDati.tipo == f.tipo)) return f;
    if (perDati == null) throw const FormatException('Formato del file non indicato.');
    return perDati;
  }

  static String _corto(String s, int n) => s.length <= n ? s : s.substring(0, n);

  static const _accenti = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', 'ø': 'o',
  };

  static String _nomeFile(String? grezzo, String predefinito) {
    final senza = (grezzo ?? '').split('').map((ch) => _accenti[ch] ?? _accenti[ch.toLowerCase()]?.toUpperCase() ?? ch).join();
    final s = senza.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    if (s.isEmpty) return predefinito;
    return _corto(s, 60).replaceAll(RegExp(r'_+$'), '');
  }

  // ---------------------------------------------------------------- tabelle

  static List<_Foglio> _fogli(Map<String, dynamic> dati) {
    final raw = dati['fogli'];
    final usati = <String>{};
    if (raw is List && raw.isNotEmpty) {
      if (raw.length > 12) throw const FormatException('Troppi fogli.');
      final fogli = <_Foglio>[];
      for (var i = 0; i < raw.length; i++) {
        final f = raw[i];
        if (f is! Map) throw const FormatException('Foglio non valido.');
        fogli.add((_nomeFoglio(f['nome'], i, usati), _righe(f['righe'])));
      }
      if (fogli.fold<int>(0, (n, f) => n + f.$2.length) > 3000) throw const FormatException('Troppe righe.');
      return fogli;
    }
    return [(_nomeFoglio(null, 0, usati), _righe(dati['righe']))];
  }

  static String _nomeFoglio(Object? nome, int i, Set<String> usati) {
    var s = (nome is String ? nome : '').replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()
        .replaceAll(RegExp(r"^'+|'+$"), '').trim();
    if (s.isEmpty) s = i == 0 ? 'Dati' : 'Foglio ${i + 1}';
    s = _corto(s, 31).trim();
    var unico = s;
    for (var n = 2; usati.contains(unico.toLowerCase()); n++) {
      final suffisso = ' ($n)';
      unico = '${_corto(s, 31 - suffisso.length)}$suffisso';
    }
    usati.add(unico.toLowerCase());
    return unico;
  }

  static List<List<Object?>> _righe(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > 500) throw const FormatException('Numero di righe non valido.');
    List<Object?> riga(Object? r) {
      if (r is! List || r.isEmpty || r.length > 50) throw const FormatException('Riga non valida.');
      for (final v in r) {
        if (!(v == null || v is String && v.length <= 4000 || v is num && v.isFinite || v is bool)) {
          throw const FormatException('Celle non valide.');
        }
      }
      return r.cast<Object?>();
    }
    // Righe scritte come oggetti {"Voce":…,"Importo":…}: le chiavi diventano le intestazioni.
    if (raw.every((r) => r is Map)) {
      final chiavi = <String>[];
      for (final r in raw.cast<Map>()) {
        for (final k in r.keys) {
          if (k is String && !chiavi.contains(k)) chiavi.add(k);
        }
      }
      if (chiavi.isEmpty || raw.length >= 500) throw const FormatException('Righe non valide.');
      return [riga(chiavi), for (final r in raw.cast<Map>()) riga([for (final k in chiavi) r[k]])];
    }
    return [for (final r in raw) riga(r)];
  }

  static String _sicura(Object? v) {
    final s = v?.toString() ?? '';
    // I numeri sono dati; il testo non deve diventare una formula quando Excel apre il file.
    if (v is String && (RegExp(r'^\s*[=+\-@＝＋－＠]').hasMatch(s) ||
        s.startsWith('\t') || s.startsWith('\n') || s.startsWith('\r'))) {
      return "'$s";
    }
    return s;
  }

  // Separatore «;» come l'Excel italiano, quindi anche la virgola decimale.
  static String _csvCella(Object? v) =>
      '"${(v is double ? v.toString().replaceAll('.', ',') : _sicura(v)).replaceAll('"', '""')}"';

  static Uint8List _csv(List<List<Object?>> righe) => Uint8List.fromList(
      utf8.encode('\uFEFF${righe.map((r) => r.map(_csvCella).join(';')).join('\r\n')}\r\n'));

  static Uint8List _tsv(List<List<Object?>> righe) => Uint8List.fromList(utf8.encode(
      '\uFEFF${righe.map((r) => r.map((v) => _sicura(v).replaceAll(RegExp(r'[\t\r\n]+'), ' ')).join('\t')).join('\r\n')}\r\n'));

  static String _colonna(int j) {
    var n = j + 1;
    var s = '';
    while (n > 0) {
      s = String.fromCharCode(65 + (n - 1) % 26) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  static bool _haIntestazione(List<List<Object?>> righe) =>
      righe.length > 1 && righe.first.every((v) => v == null || v is String) &&
      righe.first.any((v) => v is String && v.trim().isNotEmpty);

  /// Larghezza delle colonne in caratteri, dal testo più lungo di ogni colonna.
  static List<double> _larghezze(List<List<Object?>> righe) {
    final n = righe.fold<int>(0, (m, r) => max(m, r.length));
    return [
      for (var j = 0; j < n; j++)
        min(60.0, max(8.0, righe.fold<int>(0, (m, r) => j < r.length && r[j] != null
            ? max(m, r[j].toString().split('\n').fold<int>(0, (a, l) => max(a, l.length))) : m) * 1.1 + 2)),
    ];
  }

  static String _xml(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(_pulito(s));
  static String _attr(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(_pulito(s));
  static String _pulito(String s) => String.fromCharCodes(s.runes.where((c) => c == 9 || c == 10 || c == 13 ||
      (c >= 32 && c <= 0xD7FF) || (c >= 0xE000 && c <= 0xFFFD) || c >= 0x10000));

  static Uint8List _zip(Map<String, String> parti, {String? mimetype}) {
    final a = Archive();
    if (mimetype != null) {
      // ODF: «mimetype» per primo e non compresso.
      final b = ascii.encode(mimetype);
      a.addFile(ArchiveFile('mimetype', b.length, b)..compress = false);
    }
    for (final e in parti.entries) {
      final bytes = utf8.encode(e.value);
      a.addFile(ArchiveFile(e.key, bytes.length, bytes));
    }
    final out = ZipEncoder().encode(a);
    if (out == null) throw StateError('Impossibile creare il documento.');
    return Uint8List.fromList(out);
  }

  static String _tipi(Map<String, String> parti) => '$_xmlHeader<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '${parti.entries.map((e) => '<Override PartName="/${e.key}" ContentType="${e.value}"/>').join()}</Types>';

  static String _legame(String file) => '$_xmlHeader<Relationships xmlns="$_rels">'
      '<Relationship Id="rId1" Type="$_officeRel/officeDocument" Target="$file"/></Relationships>';

  static const _stiliExcel = '$_xmlHeader<styleSheet xmlns="$_sheetNs">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font></fonts>'
      '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFF4EFE8"/><bgColor indexed="64"/></patternFill></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf></cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';

  static Uint8List _xlsx(List<_Foglio> fogli) {
    final parti = <String, String>{};
    final elenco = StringBuffer();
    final legami = StringBuffer();
    for (var k = 0; k < fogli.length; k++) {
      final (nome, dati) = fogli[k];
      final intestazione = _haIntestazione(dati);
      final b = StringBuffer('$_xmlHeader<worksheet xmlns="$_sheetNs" xmlns:r="$_officeRel">'
          '<sheetViews><sheetView workbookViewId="0"${k == 0 ? ' tabSelected="1"' : ''}>'
          '${intestazione ? '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>' : ''}'
          '</sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/><cols>');
      final larghezze = _larghezze(dati);
      for (var j = 0; j < larghezze.length; j++) {
        b.write('<col min="${j + 1}" max="${j + 1}" width="${larghezze[j].toStringAsFixed(1)}" customWidth="1"/>');
      }
      b.write('</cols><sheetData>');
      for (var i = 0; i < dati.length; i++) {
        b.write('<row r="${i + 1}">');
        for (var j = 0; j < dati[i].length; j++) {
          final v = dati[i][j];
          if (v == null) continue;
          final r = '${_colonna(j)}${i + 1}';
          final stile = i == 0 && intestazione ? ' s="1"' : v is String && v.contains('\n') ? ' s="2"' : '';
          if (v is num) {
            b.write('<c r="$r"$stile><v>$v</v></c>');
          } else if (v is bool) {
            b.write('<c r="$r"$stile t="b"><v>${v ? 1 : 0}</v></c>');
          } else {
            b.write('<c r="$r"$stile t="inlineStr"><is><t xml:space="preserve">${_xml(v.toString())}</t></is></c>');
          }
        }
        b.write('</row>');
      }
      b.write('</sheetData></worksheet>');
      parti['xl/worksheets/sheet${k + 1}.xml'] = b.toString();
      elenco.write('<sheet name="${_attr(nome)}" sheetId="${k + 1}" r:id="rId${k + 1}"/>');
      legami.write('<Relationship Id="rId${k + 1}" Type="$_officeRel/worksheet" Target="worksheets/sheet${k + 1}.xml"/>');
    }
    return _zip({
      '[Content_Types].xml': _tipi({
        'xl/workbook.xml': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml',
        'xl/styles.xml': 'application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml',
        for (var k = 1; k <= fogli.length; k++)
          'xl/worksheets/sheet$k.xml': 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml',
      }),
      '_rels/.rels': _legame('xl/workbook.xml'),
      'xl/workbook.xml': '$_xmlHeader<workbook xmlns="$_sheetNs" xmlns:r="$_officeRel"><sheets>$elenco</sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '$_xmlHeader<Relationships xmlns="$_rels">$legami'
          '<Relationship Id="rId${fogli.length + 1}" Type="$_officeRel/styles" Target="styles.xml"/></Relationships>',
      'xl/styles.xml': _stiliExcel,
      ...parti,
    });
  }

  static String _manifest(String mime) => '$_xmlHeader<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">'
      '<manifest:file-entry manifest:full-path="/" manifest:version="1.2" manifest:media-type="$mime"/>'
      '<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/></manifest:manifest>';

  static Uint8List _ods(List<_Foglio> fogli) {
    final stili = StringBuffer('<style:style style:name="ce1" style:family="table-cell"><style:text-properties fo:font-weight="bold"/></style:style>');
    final corpo = StringBuffer();
    var colonne = 0;
    for (final (nome, dati) in fogli) {
      final intestazione = _haIntestazione(dati);
      corpo.write('<table:table table:name="${_attr(nome)}">');
      for (final w in _larghezze(dati)) {
        colonne++;
        stili.write('<style:style style:name="co$colonne" style:family="table-column">'
            '<style:table-column-properties style:column-width="${(w * 0.2).toStringAsFixed(2)}cm"/></style:style>');
        corpo.write('<table:table-column table:style-name="co$colonne"/>');
      }
      for (var i = 0; i < dati.length; i++) {
        corpo.write('<table:table-row>');
        for (final v in dati[i]) {
          final st = i == 0 && intestazione ? ' table:style-name="ce1"' : '';
          if (v == null) {
            corpo.write('<table:table-cell$st/>');
          } else if (v is num) {
            corpo.write('<table:table-cell$st office:value-type="float" office:value="$v"><text:p>$v</text:p></table:table-cell>');
          } else if (v is bool) {
            corpo.write('<table:table-cell$st office:value-type="boolean" office:boolean-value="$v"><text:p>${v ? 'VERO' : 'FALSO'}</text:p></table:table-cell>');
          } else {
            corpo.write('<table:table-cell$st office:value-type="string">'
                '${v.toString().split('\n').map((l) => '<text:p>${_xml(l)}</text:p>').join()}</table:table-cell>');
          }
        }
        corpo.write('</table:table-row>');
      }
      corpo.write('</table:table>');
    }
    return _zip({
      'META-INF/manifest.xml': _manifest(FormatoDocumento.ods.mime),
      'content.xml': '$_xmlHeader<office:document-content $_odfNs office:version="1.2">'
          '<office:automatic-styles>$stili</office:automatic-styles>'
          '<office:body><office:spreadsheet>$corpo</office:spreadsheet></office:body></office:document-content>',
    }, mimetype: FormatoDocumento.ods.mime);
  }

  // -------------------------------------------------------------- documenti

  static List<String> _paragrafi(Object? raw) {
    if (raw is String) raw = [raw];
    if (raw is! List || raw.isEmpty || raw.length > 400) throw const FormatException('Paragrafi non validi.');
    final pp = <String>[];
    for (final p in raw) {
      if (p is String) {
        pp.add(p);
      } else if (p is List && p.every((x) => x is String)) {
        pp.addAll(p.map((x) => '- $x'));
      } else if (p is Map && (p['titolo'] is String || p['testo'] is String)) {
        if (p['titolo'] is String) pp.add('## ${p['titolo']}');
        if (p['testo'] is String) pp.add(p['testo'] as String);
      } else {
        throw const FormatException('Paragrafi non validi.');
      }
    }
    if (pp.length > 600 || pp.any((p) => p.length > 8000) || pp.every((p) => p.trim().isEmpty)) {
      throw const FormatException('Paragrafi non validi.');
    }
    return pp;
  }

  /// Titoli («# »), elenchi («- », «1. ») e paragrafi; le righe di un
  /// paragrafo restano unite con un a capo.
  static List<_Blocco> _blocchi(List<String> pp) {
    final out = <_Blocco>[];
    final testo = <String>[];
    void chiudi() {
      if (testo.isNotEmpty) out.add(_Blocco(_Tipo.paragrafo, testo.join('\n')));
      testo.clear();
    }
    const livelli = [_Tipo.titolo1, _Tipo.titolo2, _Tipo.titolo3];
    for (final p in pp) {
      for (final riga in p.replaceAll('\r', '').split('\n')) {
        final h = RegExp(r'^\s{0,3}(#{1,6})\s+(.+)$').firstMatch(riga);
        final b = RegExp(r'^\s*[-*•]\s+(.+)$').firstMatch(riga);
        final n = RegExp(r'^\s*(\d{1,3}[.)])\s+(.+)$').firstMatch(riga);
        if (h != null) {
          chiudi();
          out.add(_Blocco(livelli[min(h.group(1)!.length, 3) - 1], h.group(2)!.replaceAll(RegExp(r'\s*#+\s*$'), '').replaceAll('**', '').trim()));
        } else if (b != null) {
          chiudi();
          out.add(_Blocco(_Tipo.punto, b.group(1)!.trim()));
        } else if (n != null) {
          chiudi();
          out.add(_Blocco(_Tipo.numero, n.group(2)!.trim(), n.group(1)!));
        } else if (riga.trim().isEmpty || RegExp(r'^\s*([-*_])\s*\1\s*\1[\s\-*_]*$').hasMatch(riga)) {
          chiudi();
        } else {
          testo.add(riga.trimRight());
        }
      }
      chiudi();
    }
    if (out.isEmpty) throw const FormatException('Paragrafi non validi.');
    return out;
  }

  /// Parti in **grassetto**; un ** senza chiusura resta testo normale.
  static List<(String, bool)> _segmenti(String s) {
    final parti = s.split('**');
    if (parti.length < 3) return [(s, false)];
    if (parti.length.isEven) {
      final ultimo = parti.removeLast();
      parti[parti.length - 1] = '${parti.last}**$ultimo';
    }
    final out = [for (var i = 0; i < parti.length; i++) if (parti[i].isNotEmpty) (parti[i], i.isOdd)];
    return out.isEmpty ? [(s, false)] : out;
  }

  static const _stiliWord = '$_xmlHeader<w:styles xmlns:w="$_wordNs">'
      '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/>'
      '<w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="it-IT"/></w:rPr></w:rPrDefault>'
      '<w:pPrDefault><w:pPr><w:spacing w:after="140" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
      '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:spacing w:after="240"/></w:pPr><w:rPr><w:b/><w:sz w:val="40"/><w:szCs w:val="40"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/><w:szCs w:val="32"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="200" w:after="100"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="160" w:after="80"/><w:outlineLvl w:val="2"/></w:pPr><w:rPr><w:b/><w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:spacing w:after="60"/><w:ind w:left="720" w:hanging="360"/></w:pPr></w:style></w:styles>';

  static const _numerazioneWord = '$_xmlHeader<w:numbering xmlns:w="$_wordNs">'
      '<w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="singleLevel"/>'
      '<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/><w:lvlJc w:val="left"/>'
      '<w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>'
      '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>';

  static Uint8List _docx(String? titolo, List<_Blocco> blocchi) {
    String runs(String t) => t.split('\n').map((riga) => _segmenti(riga).map((s) =>
        '<w:r>${s.$2 ? '<w:rPr><w:b/></w:rPr>' : ''}<w:t xml:space="preserve">${_xml(s.$1)}</w:t></w:r>').join()).join('<w:r><w:br/></w:r>');
    String p(String stile, String testo, {bool elenco = false}) => '<w:p><w:pPr>'
        '${stile.isEmpty ? '' : '<w:pStyle w:val="$stile"/>'}'
        '${elenco ? '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>' : ''}</w:pPr>${runs(testo)}</w:p>';
    final corpo = StringBuffer();
    if (titolo != null) corpo.write(p('Title', titolo));
    for (final b in blocchi) {
      corpo.write(switch (b.tipo) {
        _Tipo.titolo1 => p('Heading1', b.testo),
        _Tipo.titolo2 => p('Heading2', b.testo),
        _Tipo.titolo3 => p('Heading3', b.testo),
        _Tipo.punto => p('ListParagraph', b.testo, elenco: true),
        _Tipo.numero => p('ListParagraph', '${b.numero}\u00a0${b.testo}'),
        _Tipo.paragrafo => p('', b.testo),
      });
    }
    return _zip({
      '[Content_Types].xml': _tipi({
        'word/document.xml': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml',
        'word/styles.xml': 'application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml',
        'word/numbering.xml': 'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml',
      }),
      '_rels/.rels': _legame('word/document.xml'),
      'word/_rels/document.xml.rels': '$_xmlHeader<Relationships xmlns="$_rels">'
          '<Relationship Id="rId1" Type="$_officeRel/styles" Target="styles.xml"/>'
          '<Relationship Id="rId2" Type="$_officeRel/numbering" Target="numbering.xml"/></Relationships>',
      'word/document.xml': '$_xmlHeader<w:document xmlns:w="$_wordNs" xmlns:r="$_officeRel"><w:body>$corpo'
          '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
          '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>'
          '</w:body></w:document>',
      'word/styles.xml': _stiliWord,
      'word/numbering.xml': _numerazioneWord,
    });
  }

  static Future<Uint8List> _pdf(String? titolo, List<_Blocco> blocchi) async {
    final d = PdfDocument();
    try {
      d.pageSettings.size = PdfPageSize.a4;
      d.pageSettings.margins.all = 44;
      var pagina = d.pages.add();
      final larghezza = pagina.getClientSize().width;
      final altezza = pagina.getClientSize().height;
      var y = 0.0;
      PdfFont font(double dimensione, [bool grassetto = false]) => PdfStandardFont(PdfFontFamily.helvetica, dimensione,
          style: grassetto ? PdfFontStyle.bold : PdfFontStyle.regular);
      void scrivi(String testo, PdfFont f, {double rientro = 0, double prima = 0, double dopo = 8}) {
        y += prima;
        if (y > altezza - 40) {
          pagina = d.pages.add();
          y = 0;
        }
        final r = PdfTextElement(text: _perPdf(testo), font: f).draw(page: pagina,
            bounds: Rect.fromLTWH(rientro, y, larghezza - rientro, 0),
            format: PdfLayoutFormat(layoutType: PdfLayoutType.paginate));
        if (r != null) {
          pagina = r.page;
          y = r.bounds.bottom + dopo;
        }
      }
      if (titolo != null) scrivi(titolo, font(18, true), dopo: 14);
      for (final b in blocchi) {
        final t = b.testo.replaceAll('**', '');
        switch (b.tipo) {
          case _Tipo.titolo1:
            scrivi(t, font(15, true), prima: 6, dopo: 6);
          case _Tipo.titolo2:
            scrivi(t, font(13, true), prima: 4, dopo: 5);
          case _Tipo.titolo3:
            scrivi(t, font(11, true), prima: 2, dopo: 4);
          case _Tipo.punto:
            scrivi('•  $t', font(11), rientro: 14, dopo: 4);
          case _Tipo.numero:
            scrivi('${b.numero}  $t', font(11), rientro: 14, dopo: 4);
          case _Tipo.paragrafo:
            scrivi(t, font(11));
        }
      }
      return Uint8List.fromList(await d.save());
    } finally {
      d.dispose();
    }
  }

  // I font standard del PDF hanno solo i caratteri Windows-1252: gli altri
  // farebbero fallire tutto il file (bastava un'emoji).
  // Il PDF dichiara WinAnsiEncoding ma syncfusion scrive solo il byte basso
  // del carattere: €, •, “ ” e simili vanno passati col loro codice Windows-1252.
  static const _cp1252 = {
    '€': 0x80, '‚': 0x82, 'ƒ': 0x83, '„': 0x84, '…': 0x85, '†': 0x86, '‡': 0x87, 'ˆ': 0x88, '‰': 0x89,
    'Š': 0x8A, '‹': 0x8B, 'Œ': 0x8C, 'Ž': 0x8E, '‘': 0x91, '’': 0x92, '“': 0x93, '”': 0x94, '•': 0x95,
    '–': 0x96, '—': 0x97, '˜': 0x98, '™': 0x99, 'š': 0x9A, '›': 0x9B, 'œ': 0x9C, 'ž': 0x9E, 'Ÿ': 0x9F,
  };
  static const _sostitutiPdf = {
    '→': '->', '←': '<-', '⇒': '=>', '↔': '<->', '≤': '<=', '≥': '>=', '≠': '!=', '≈': '~', '−': '-', '‐': '-',
    '‑': '-', '‒': '-', '―': '-', '′': "'", '″': '"', '✓': 'v', '✔': 'v', '✗': 'x', '✘': 'x', '★': '*', '☆': '*',
    '\u2009': ' ', '\u202f': ' ', '\u2007': ' ', '\u2002': ' ', '\u2003': ' ',
  };

  static String _perPdf(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      final ch = String.fromCharCode(r);
      if (r == 10) {
        b.write(ch);
      } else if (r == 9) {
        b.write('    ');
      } else if (r < 32 || r == 0x7F || (r >= 0x80 && r < 0xA0)) {
        continue;
      } else if (r < 256) {
        b.write(ch);
      } else if (_cp1252.containsKey(ch)) {
        b.writeCharCode(_cp1252[ch]!);
      } else if (_sostitutiPdf.containsKey(ch)) {
        b.write(_sostitutiPdf[ch]);
      } else if (r >= 0x1F000 || (r >= 0x2600 && r <= 0x27BF) || (r >= 0xFE00 && r <= 0xFE0F) || (r >= 0x200B && r <= 0x200D)) {
        continue; // emoji e simboli: si tolgono
      } else {
        b.write('?');
      }
    }
    return b.toString().replaceAll(RegExp(r'[ ]{2,}(?=\n|$)'), '');
  }

  static Uint8List _odt(String? titolo, List<_Blocco> blocchi) {
    String testo(String t) => t.split('\n').map((riga) => _segmenti(riga).map((s) {
          final x = _xml(s.$1).replaceAll('\t', '<text:tab/>');
          return s.$2 ? '<text:span text:style-name="G">$x</text:span>' : x;
        }).join()).join('<text:line-break/>');
    final corpo = StringBuffer();
    if (titolo != null) corpo.write('<text:p text:style-name="Titolo">${testo(titolo)}</text:p>');
    for (final b in blocchi) {
      corpo.write(switch (b.tipo) {
        _Tipo.titolo1 => '<text:h text:style-name="H1" text:outline-level="1">${testo(b.testo)}</text:h>',
        _Tipo.titolo2 => '<text:h text:style-name="H2" text:outline-level="2">${testo(b.testo)}</text:h>',
        _Tipo.titolo3 => '<text:h text:style-name="H3" text:outline-level="3">${testo(b.testo)}</text:h>',
        _Tipo.punto => '<text:p text:style-name="Elenco">•<text:s/>${testo(b.testo)}</text:p>',
        _Tipo.numero => '<text:p text:style-name="Elenco">${b.numero}<text:s/>${testo(b.testo)}</text:p>',
        _Tipo.paragrafo => '<text:p text:style-name="P">${testo(b.testo)}</text:p>',
      });
    }
    String stile(String nome, String paragrafo, String testo) => '<style:style style:name="$nome" style:family="paragraph">'
        '<style:paragraph-properties $paragrafo/><style:text-properties $testo/></style:style>';
    final stili = [
      stile('Titolo', 'fo:margin-bottom="0.35cm"', 'fo:font-size="20pt" fo:font-weight="bold"'),
      stile('H1', 'fo:margin-top="0.4cm" fo:margin-bottom="0.2cm" fo:keep-with-next="always"', 'fo:font-size="16pt" fo:font-weight="bold"'),
      stile('H2', 'fo:margin-top="0.35cm" fo:margin-bottom="0.18cm" fo:keep-with-next="always"', 'fo:font-size="14pt" fo:font-weight="bold"'),
      stile('H3', 'fo:margin-top="0.3cm" fo:margin-bottom="0.15cm" fo:keep-with-next="always"', 'fo:font-size="12pt" fo:font-weight="bold"'),
      stile('P', 'fo:margin-bottom="0.25cm"', 'fo:font-size="11pt"'),
      stile('Elenco', 'fo:margin-left="0.9cm" fo:text-indent="-0.45cm" fo:margin-bottom="0.1cm"', 'fo:font-size="11pt"'),
      '<style:style style:name="G" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>',
    ].join();
    return _zip({
      'META-INF/manifest.xml': _manifest(FormatoDocumento.odt.mime),
      'content.xml': '$_xmlHeader<office:document-content $_odfNs office:version="1.2">'
          '<office:automatic-styles>$stili</office:automatic-styles>'
          '<office:body><office:text>$corpo</office:text></office:body></office:document-content>',
    }, mimetype: FormatoDocumento.odt.mime);
  }

  static String _rtfTesto(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if (r == 0x5C) {
        b.write(r'\\');
      } else if (r == 0x7B) {
        b.write(r'\{');
      } else if (r == 0x7D) {
        b.write(r'\}');
      } else if (r == 0x0A) {
        b.write(r'\line ');
      } else if (r == 0x09) {
        b.write(r'\tab ');
      } else if (r < 0x20) {
        continue;
      } else if (r < 0x80) {
        b.writeCharCode(r);
      } else if (r <= 0xFFFF) {
        b.write('\\u${r > 0x7FFF ? r - 0x10000 : r}?');
      } else {
        final v = r - 0x10000;
        b.write('\\u${0xD800 + (v >> 10) - 0x10000}?\\u${0xDC00 + (v & 0x3FF) - 0x10000}?');
      }
    }
    return b.toString();
  }

  static Uint8List _rtf(String? titolo, List<_Blocco> blocchi) {
    String runs(String t) => _segmenti(t).map((s) => s.$2 ? '{\\b ${_rtfTesto(s.$1)}}' : _rtfTesto(s.$1)).join();
    final b = StringBuffer('{\\rtf1\\ansi\\ansicpg1252\\deff0\\uc1{\\fonttbl{\\f0\\fswiss\\fcharset0 Helvetica;}}\\viewkind4\\f0\\fs22\n');
    if (titolo != null) b.write('\\pard\\sa240\\b\\fs36 ${_rtfTesto(titolo)}\\b0\\fs22\\par\n');
    for (final x in blocchi) {
      b.write(switch (x.tipo) {
        _Tipo.titolo1 => '\\pard\\sb240\\sa120\\keepn\\b\\fs30 ${runs(x.testo)}\\b0\\fs22\\par\n',
        _Tipo.titolo2 => '\\pard\\sb200\\sa100\\keepn\\b\\fs26 ${runs(x.testo)}\\b0\\fs22\\par\n',
        _Tipo.titolo3 => '\\pard\\sb160\\sa80\\keepn\\b\\fs22 ${runs(x.testo)}\\b0\\par\n',
        _Tipo.punto => '\\pard\\li567\\fi-283\\tx567\\sa60 \\u8226?\\tab ${runs(x.testo)}\\par\n',
        _Tipo.numero => '\\pard\\li567\\fi-283\\tx567\\sa60 ${_rtfTesto(x.numero)}\\tab ${runs(x.testo)}\\par\n',
        _Tipo.paragrafo => '\\pard\\sa160 ${runs(x.testo)}\\par\n',
      });
    }
    b.write('}');
    return Uint8List.fromList(ascii.encode(b.toString()));
  }

  // ---------------------------------------------------------- presentazioni

  static List<_Slide> _slideDa(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > 40) throw const FormatException('Slide non valide.');
    final out = <_Slide>[];
    for (final s in raw) {
      if (s is! Map) throw const FormatException('Slide non valida.');
      final t = s['titolo'];
      Object? punti = s['punti'] ?? s['testo'] ?? s['contenuto'];
      if (punti is String) {
        punti = punti.split('\n').map((x) => x.replaceFirst(RegExp(r'^\s*[-*•]\s+'), '').trim()).where((x) => x.isNotEmpty).toList();
      }
      punti ??= const <String>[];
      if ((t != null && t is! String) || punti is! List || punti.length > 15 ||
          punti.any((p) => p is! String || p.length > 800)) {
        throw const FormatException('Slide non valida.');
      }
      final titolo = _corto(((t as String?) ?? '').trim(), 200);
      final elenco = [for (final p in punti) (p as String).trim()]..removeWhere((p) => p.isEmpty);
      if (titolo.isEmpty && elenco.isEmpty) throw const FormatException('Slide vuota.');
      out.add((titolo, elenco));
    }
    return out;
  }

  static const _albero = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
      '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>';

  static const _riempi = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>';
  static const _tema = '$_xmlHeader<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Surrexi"><a:themeElements>'
      '<a:clrScheme name="Surrexi"><a:dk1><a:srgbClr val="302A26"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
      '<a:dk2><a:srgbClr val="44546A"/></a:dk2><a:lt2><a:srgbClr val="F4EFE8"/></a:lt2>'
      '<a:accent1><a:srgbClr val="B8862B"/></a:accent1><a:accent2><a:srgbClr val="4472C4"/></a:accent2>'
      '<a:accent3><a:srgbClr val="A5A5A5"/></a:accent3><a:accent4><a:srgbClr val="FFC000"/></a:accent4>'
      '<a:accent5><a:srgbClr val="5B9BD5"/></a:accent5><a:accent6><a:srgbClr val="70AD47"/></a:accent6>'
      '<a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme>'
      '<a:fontScheme name="Surrexi"><a:majorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>'
      '<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>'
      '<a:fmtScheme name="Surrexi"><a:fillStyleLst>$_riempi$_riempi$_riempi</a:fillStyleLst>'
      '<a:lnStyleLst><a:ln w="6350">$_riempi</a:ln><a:ln w="12700">$_riempi</a:ln><a:ln w="19050">$_riempi</a:ln></a:lnStyleLst>'
      '<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>'
      '<a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>'
      '<a:bgFillStyleLst>$_riempi$_riempi$_riempi</a:bgFillStyleLst></a:fmtScheme></a:themeElements>'
      '<a:objectDefaults/><a:extraClrSchemeLst/></a:theme>';

  static String _paragrafoSlide(String testo, int sz, {bool punto = false, bool grassetto = false, String colore = '302A26'}) {
    final pPr = punto
        ? '<a:pPr marL="342900" indent="-342900"><a:spcBef><a:spcPts val="1000"/></a:spcBef>'
            '<a:buClr><a:srgbClr val="B8862B"/></a:buClr><a:buFont typeface="Arial"/><a:buChar char="•"/></a:pPr>'
        : '<a:pPr><a:buNone/></a:pPr>';
    String run(String t, bool b) => '<a:r><a:rPr lang="it-IT" sz="$sz"${b ? ' b="1"' : ''} dirty="0">'
        '<a:solidFill><a:srgbClr val="$colore"/></a:solidFill></a:rPr><a:t>${_xml(t)}</a:t></a:r>';
    final righe = testo.split('\n').map((riga) => _segmenti(riga).map((s) => run(s.$1, grassetto || s.$2)).join());
    return '<a:p>$pPr${righe.join('<a:br><a:rPr lang="it-IT" sz="$sz"/></a:br>')}<a:endParaRPr lang="it-IT" sz="$sz" dirty="0"/></a:p>';
  }

  static String _casella(int id, String nome, List<int> box, String paragrafi, {String ancora = 't'}) =>
      '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="${_attr(nome)}"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="${box[0]}" y="${box[1]}"/><a:ext cx="${box[2]}" cy="${box[3]}"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
      '<p:txBody><a:bodyPr wrap="square" lIns="91440" tIns="45720" rIns="91440" bIns="45720" anchor="$ancora"><a:normAutofit/></a:bodyPr>'
      '<a:lstStyle/>$paragrafi</p:txBody></p:sp>';

  static String _barra(int id, List<int> box) =>
      '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Barra $id"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="${box[0]}" y="${box[1]}"/><a:ext cx="${box[2]}" cy="${box[3]}"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="B8862B"/></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr></p:sp>';

  static String _slide(String forme, {String? sfondo}) => '$_xmlHeader<p:sld $_pNs><p:cSld>'
      '${sfondo == null ? '' : '<p:bg><p:bgPr><a:solidFill><a:srgbClr val="$sfondo"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>'}'
      '<p:spTree>$_albero$forme</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';

  static Uint8List _pptx(String? titolo, String? sottotitolo, List<_Slide> slide) {
    const larghezza = 12192000, altezza = 6858000, margine = 548640, utile = larghezza - 2 * margine;
    final pagine = <String>[
      if (titolo != null)
        _slide(sfondo: '302A26', [
          _barra(2, [margine, 2286000, 1371600, 54864]),
          _casella(3, 'Titolo', [margine, 2468880, utile, 1463040], _paragrafoSlide(titolo, 4400, grassetto: true, colore: 'FFFFFF')),
          if (sottotitolo != null)
            _casella(4, 'Sottotitolo', [margine, 3977640, utile, 914400], _paragrafoSlide(sottotitolo, 2200, colore: 'D9C9A8')),
        ].join()),
      for (final (t, punti) in slide)
        _slide([
          if (t.isNotEmpty) _casella(2, 'Titolo', [margine, 365760, utile, 1005840], _paragrafoSlide(t, 3200, grassetto: true), ancora: 'b'),
          _barra(3, [margine, 1417320, 1371600, 54864]),
          if (punti.isNotEmpty)
            _casella(4, 'Contenuto', [margine, 1600200, utile, 4846320], punti.map((p) {
              final caratteri = punti.fold<int>(0, (n, x) => n + x.length);
              final sz = punti.length <= 4 && caratteri < 400 ? 2400 : punti.length <= 6 && caratteri < 650 ? 2000 : 1600;
              return _paragrafoSlide(p, sz, punto: true);
            }).join()),
        ].join()),
    ];
    final n = pagine.length;
    String relazioni(String corpo) => '$_xmlHeader<Relationships xmlns="$_rels">$corpo</Relationships>';
    return _zip({
      '[Content_Types].xml': _tipi({
        'ppt/presentation.xml': 'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml',
        'ppt/presProps.xml': 'application/vnd.openxmlformats-officedocument.presentationml.presProps+xml',
        'ppt/slideMasters/slideMaster1.xml': 'application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml',
        'ppt/slideLayouts/slideLayout1.xml': 'application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml',
        'ppt/theme/theme1.xml': 'application/vnd.openxmlformats-officedocument.theme+xml',
        for (var i = 1; i <= n; i++) 'ppt/slides/slide$i.xml': 'application/vnd.openxmlformats-officedocument.presentationml.slide+xml',
      }),
      '_rels/.rels': _legame('ppt/presentation.xml'),
      'ppt/presentation.xml': '$_xmlHeader<p:presentation $_pNs saveSubsetFonts="1">'
          '<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
          '<p:sldIdLst>${[for (var i = 1; i <= n; i++) '<p:sldId id="${255 + i}" r:id="rId${10 + i}"/>'].join()}</p:sldIdLst>'
          '<p:sldSz cx="$larghezza" cy="$altezza"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
      'ppt/_rels/presentation.xml.rels': relazioni(
          '<Relationship Id="rId1" Type="$_officeRel/slideMaster" Target="slideMasters/slideMaster1.xml"/>'
          '<Relationship Id="rId2" Type="$_officeRel/theme" Target="theme/theme1.xml"/>'
          '<Relationship Id="rId3" Type="$_officeRel/presProps" Target="presProps.xml"/>'
          '${[for (var i = 1; i <= n; i++) '<Relationship Id="rId${10 + i}" Type="$_officeRel/slide" Target="slides/slide$i.xml"/>'].join()}'),
      'ppt/presProps.xml': '$_xmlHeader<p:presentationPr $_pNs/>',
      'ppt/slideMasters/slideMaster1.xml': '$_xmlHeader<p:sldMaster $_pNs><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg>'
          '<p:spTree>$_albero</p:spTree></p:cSld>'
          '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" '
          'accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
          '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>'
          '<p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz="3200"/></a:lvl1pPr></p:titleStyle>'
          '<p:bodyStyle><a:lvl1pPr><a:defRPr sz="2000"/></a:lvl1pPr></p:bodyStyle>'
          '<p:otherStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:otherStyle></p:txStyles></p:sldMaster>',
      'ppt/slideMasters/_rels/slideMaster1.xml.rels': relazioni(
          '<Relationship Id="rId1" Type="$_officeRel/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
          '<Relationship Id="rId2" Type="$_officeRel/theme" Target="../theme/theme1.xml"/>'),
      'ppt/slideLayouts/slideLayout1.xml': '$_xmlHeader<p:sldLayout $_pNs preserve="1"><p:cSld name="Surrexi">'
          '<p:spTree>$_albero</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>',
      'ppt/slideLayouts/_rels/slideLayout1.xml.rels': relazioni(
          '<Relationship Id="rId1" Type="$_officeRel/slideMaster" Target="../slideMasters/slideMaster1.xml"/>'),
      'ppt/theme/theme1.xml': _tema,
      for (var i = 1; i <= n; i++) 'ppt/slides/slide$i.xml': pagine[i - 1],
      for (var i = 1; i <= n; i++)
        'ppt/slides/_rels/slide$i.xml.rels': relazioni(
            '<Relationship Id="rId1" Type="$_officeRel/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'),
    });
  }

  // ---------------------------------------------------------- file di testo

  static String _contenuto(FormatoDocumento f, Map<String, dynamic> dati, String? titolo) {
    final grezzo = dati['contenuto'];
    if (f == FormatoDocumento.json && grezzo is! String) {
      // Mira ha scritto direttamente i dati JSON.
      final Object? valore = grezzo ?? (Map<String, dynamic>.of(dati)
        ..remove('formato')
        ..remove('_troncato')
        ..removeWhere((k, v) => k == 'nome' && v is String && v.toLowerCase().endsWith('.json')));
      return '${const JsonEncoder.withIndent('  ').convert(valore)}\n';
    }
    if (grezzo is! String || grezzo.trim().isEmpty || grezzo.length > 150000) {
      throw const FormatException('Contenuto del file non valido.');
    }
    var s = grezzo.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final recinto = RegExp(r'^\s*\u0060{3}[\w+#.-]*[ \t]*\n([\s\S]*?)\n?\u0060{3}\s*$').firstMatch(s);
    if (recinto != null) s = recinto.group(1)!;
    if (s.trim().isEmpty) throw const FormatException('Contenuto del file vuoto.');
    switch (f) {
      case FormatoDocumento.json:
        try {
          s = const JsonEncoder.withIndent('  ').convert(jsonDecode(s));
        } on FormatException {
          throw const FormatException('JSON non valido.');
        }
      case FormatoDocumento.xml:
        s = s.trim();
        if (!s.startsWith('<')) throw const FormatException('XML non valido.');
        if (!s.startsWith('<?xml')) s = '<?xml version="1.0" encoding="UTF-8"?>\n$s';
      case FormatoDocumento.svg:
        s = s.trim().replaceAll(RegExp(r'<script[\s\S]*?</script\s*>', caseSensitive: false), '');
        if (!s.contains('<svg') || !s.contains('</svg>')) throw const FormatException('SVG non valido.');
        if (!s.contains('xmlns="http://www.w3.org/2000/svg"')) {
          s = s.replaceFirst('<svg', '<svg xmlns="http://www.w3.org/2000/svg"');
        }
      case FormatoDocumento.html:
        if (!RegExp(r'<html|<!doctype', caseSensitive: false).hasMatch(s)) {
          s = '<!DOCTYPE html>\n<html lang="it">\n<head>\n<meta charset="utf-8">\n'
              '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
              '<title>${_xml(titolo ?? 'Pagina')}</title>\n</head>\n<body>\n$s\n</body>\n</html>';
        }
      case FormatoDocumento.calendario:
        return _ics(s);
      case FormatoDocumento.contatto:
        return _vcf(s);
      default:
        break;
    }
    return s.endsWith('\n') ? s : '$s\n';
  }

  static List<String> _righeTesto(String s) =>
      s.split('\n').map((r) => r.trimRight()).where((r) => r.trim().isNotEmpty).toList();

  /// Righe lunghe di calendari e contatti: al massimo 75 byte, poi a capo e spazio.
  static String _piega(String riga) {
    if (utf8.encode(riga).length <= 75) return riga;
    final parti = <String>[];
    var corrente = StringBuffer();
    var n = 0;
    for (final r in riga.runes) {
      final l = r < 0x80 ? 1 : r < 0x800 ? 2 : r < 0x10000 ? 3 : 4;
      if (n + l > (parti.isEmpty ? 75 : 74)) {
        parti.add(corrente.toString());
        corrente = StringBuffer();
        n = 0;
      }
      corrente.writeCharCode(r);
      n += l;
    }
    parti.add(corrente.toString());
    return parti.join('\r\n ');
  }

  static String _casuale() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static String _ics(String s) {
    final righe = _righeTesto(s);
    String su(String r) => r.trim().toUpperCase();
    if (!righe.any((r) => su(r) == 'BEGIN:VEVENT' || su(r) == 'BEGIN:VTODO')) {
      throw const FormatException('Nessun evento nel calendario.');
    }
    if (su(righe.first) != 'BEGIN:VCALENDAR') righe.insert(0, 'BEGIN:VCALENDAR');
    if (su(righe.last) != 'END:VCALENDAR') righe.add('END:VCALENDAR');
    if (!righe.any((r) => su(r).startsWith('VERSION:'))) righe.insert(1, 'VERSION:2.0');
    if (!righe.any((r) => su(r).startsWith('PRODID:'))) righe.insert(1, 'PRODID:-//Surrexi//Mira//IT');
    final ora = DateTime.now().toUtc();
    String due(int n) => n.toString().padLeft(2, '0');
    final timbro = '${ora.year}${due(ora.month)}${due(ora.day)}T${due(ora.hour)}${due(ora.minute)}${due(ora.second)}Z';
    final out = <String>[];
    for (var i = 0; i < righe.length; i++) {
      out.add(righe[i]);
      final u = su(righe[i]);
      if (u == 'BEGIN:VEVENT' || u == 'BEGIN:VTODO') {
        // UID e DTSTAMP sono obbligatori: senza, alcuni calendari rifiutano l'evento.
        final fine = righe.indexWhere((r) => su(r) == 'END:${u.substring(6)}', i + 1);
        final blocco = righe.sublist(i + 1, fine < 0 ? righe.length : fine).map(su).toList();
        if (!blocco.any((r) => r.startsWith('UID:') || r.startsWith('UID;'))) out.add('UID:${_casuale()}@surrexi');
        if (!blocco.any((r) => r.startsWith('DTSTAMP'))) out.add('DTSTAMP:$timbro');
      }
    }
    return '${out.map(_piega).join('\r\n')}\r\n';
  }

  static String _vcf(String s) {
    var righe = _righeTesto(s);
    String su(String r) => r.trim().toUpperCase();
    if (!righe.any((r) => su(r) == 'BEGIN:VCARD')) righe = ['BEGIN:VCARD', ...righe, 'END:VCARD'];
    if (su(righe.last) != 'END:VCARD') righe.add('END:VCARD');
    if (!righe.any((r) => RegExp(r'^(?:FN|N)[:;]').hasMatch(su(r)))) throw const FormatException('Contatto senza nome.');
    final out = <String>[];
    for (var i = 0; i < righe.length; i++) {
      out.add(righe[i]);
      if (su(righe[i]) == 'BEGIN:VCARD') {
        final fine = righe.indexWhere((r) => su(r) == 'END:VCARD', i + 1);
        if (!righe.sublist(i + 1, fine < 0 ? righe.length : fine).any((r) => su(r).startsWith('VERSION:'))) {
          out.add('VERSION:3.0');
        }
      }
    }
    return '${out.map(_piega).join('\r\n')}\r\n';
  }

  // ------------------------------------------------------------- salvataggio

  static Future<String> salva(DocumentoGenerato file) async {
    final rand = Random.secure();
    final id = List.generate(12, (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final chiave = '$id/${nomeSalvabile(file.nome)}';
    final f = await apri(chiave);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(file.byte, flush: true);
    return chiave;
  }

  static Future<File> apri(String chiave) async {
    if (!chiaveValida(chiave)) throw const FormatException('Riferimento al file non valido.');
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/surrexi-documenti/$chiave');
  }
}
