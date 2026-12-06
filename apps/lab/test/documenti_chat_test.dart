import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/documenti_chat.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

String parte(DocumentoGenerato doc, String nome) {
  final z = ZipDecoder().decodeBytes(doc.byte, verify: true);
  return utf8.decode(z.findFile(nome)!.content as List<int>);
}

void main() {
  test('Distingue richieste di creazione da domande normali', () {
    expect(FormatoDocumento.richiesto('Creami un Excel con gli incassi'), FormatoDocumento.excel);
    expect(FormatoDocumento.richiesto('/xlsx inventario'), FormatoDocumento.excel);
    expect(FormatoDocumento.richiesto('genera un PDF'), FormatoDocumento.pdf);
    expect(FormatoDocumento.richiesto('/docx relazione'), FormatoDocumento.word);
    expect(FormatoDocumento.richiesto('Come si fa un PDF?'), isNull);
    expect(FormatoDocumento.richiesto('Leggi questo PDF'), isNull);
    expect(FormatoDocumento.richiesto('Guarda il pdf e fammi un elenco dei punti'), isNull);
  });

  test('Capisce le richieste di file scritte in modo naturale', () {
    const attesi = {
      'Mi fai un excel con le spese del mese?': FormatoDocumento.excel,
      'Sì invece guarda creami un file chiedendomi scusa perché sei stupida': FormatoDocumento.auto,
      'Guarda, fammi un pdf con le scuse': FormatoDocumento.pdf,
      'Puoi creare un file Excel con i compiti della settimana?': FormatoDocumento.excel,
      'Vorrei un foglio di calcolo con le entrate': FormatoDocumento.excel,
      'Mira, per favore fammi un excel con i voti': FormatoDocumento.excel,
      'mettilo in un excel': FormatoDocumento.excel,
      'salvalo come spese.xlsx': FormatoDocumento.excel,
      'Esporta la conversazione in PDF': FormatoDocumento.pdf,
      'Converti il PDF in Word': FormatoDocumento.word,
      'Ho bisogno di un pdf con il curriculum': FormatoDocumento.pdf,
      'Riassumi la chat in un pdf': FormatoDocumento.pdf,
      'Mi traduci in inglese e me lo metti in un pdf?': FormatoDocumento.pdf,
      'dammi un csv con le capitali europee': FormatoDocumento.csv,
      'Fammi una presentazione PowerPoint su Roma': FormatoDocumento.powerpoint,
      'fammi 5 slide sul sistema solare': FormatoDocumento.powerpoint,
      'Aggiungi al calendario la riunione di domani alle 10': FormatoDocumento.calendario,
      'fammi un file .ics per il compleanno di Anna': FormatoDocumento.calendario,
      'Salva tra i contatti Mario Rossi 3331234567': FormatoDocumento.contatto,
      'Creami una pagina web per il mio negozio': FormatoDocumento.html,
      'fammi un json con le regioni italiane': FormatoDocumento.json,
      'creami un svg con un cerchio rosso': FormatoDocumento.svg,
      'Fammi un file di testo con gli appunti': FormatoDocumento.txt,
      'Creami un file python che calcola la media': FormatoDocumento.python,
      'creami un file c++ con una classe': FormatoDocumento.cpp,
      'fammi un bash script scaricabile che fa il backup': FormatoDocumento.shell,
      'Fammi un file con la lista della spesa': FormatoDocumento.auto,
      'Prepara un documento con il verbale della riunione': FormatoDocumento.auto,
      '/file appunti della lezione': FormatoDocumento.auto,
      'in pdf': FormatoDocumento.pdf,
      'ora in excel per favore': FormatoDocumento.excel,
      'me lo fai in pdf?': FormatoDocumento.pdf,
      'puoi darmelo in excel?': FormatoDocumento.excel,
      'creami un calendario delle pulizie in excel': FormatoDocumento.excel,
      'Fammi un excel con le spese di aprile': FormatoDocumento.excel,
    };
    attesi.forEach((frase, formato) => expect(FormatoDocumento.richiesto(frase), formato, reason: frase));
  });

  test('Domande, file da leggere e codice senza «file» restano in chat', () {
    for (final frase in [
      'Come faccio a creare un Excel?', 'Cos\'è un file CSV?', 'Quale formato è meglio, excel o csv?',
      'A cosa serve il formato pdf?', 'C\'è un modo per fare un pdf?', 'Il PDF che mi hai mandato non si apre',
      'Riassumi il pdf', 'Creami un riassunto del PDF', 'Scrivimi la formula excel per sommare',
      'Ho bisogno di aiuto con excel', 'voglio imparare word', 'non voglio un pdf, scrivilo qui',
      'Ho fatto un excel. Scrivimi una poesia.', 'Scrivimi uno script Python che rinomina i file',
      'scrivimi il codice html per un bottone', 'e in python?', 'posso aprirlo in excel?',
      'Fammi un calendario di allenamento', 'Crea una tabella con i pianeti', 'Scrivi una poesia', '/ciao',
    ]) {
      expect(FormatoDocumento.richiesto(frase), isNull, reason: frase);
    }
  });

  test('Estensioni, alias, MIME e riferimenti ai file salvati', () {
    expect(FormatoDocumento.perEstensione('.XLS'), FormatoDocumento.excel);
    expect(FormatoDocumento.perEstensione('python'), FormatoDocumento.python);
    expect(FormatoDocumento.perEstensione('exe'), isNull);
    expect(DocumentiChat.mime('Lista.ics'), 'text/calendar');
    expect(DocumentiChat.mime('x.sconosciuto'), 'application/octet-stream');
    expect(DocumentiChat.chiaveValida('abcdefabcdefabcdefabcdef/Spese.pptx'), isTrue);
    expect(DocumentiChat.chiaveValida('abcdefabcdefabcdefabcdef/script.py'), isTrue);
    expect(DocumentiChat.chiaveValida('abcdefabcdefabcdefabcdef/virus.exe'), isFalse);
    expect(DocumentiChat.chiaveValida('abcdefabcdefabcdefabcdef/../a.pdf'), isFalse);
  });

  test('Istruzione con la struttura del formato e la data di oggi', () {
    final i = DocumentiChat.istruzione(FormatoDocumento.calendario, 'dentista giovedì', oggi: DateTime(2026, 12, 13));
    expect(i, contains('file calendario'));
    expect(i, contains('BEGIN:VCALENDAR'));
    expect(i, contains('domenica 13/12/2026'));
    expect(i, endsWith('Richiesta: dentista giovedì'));
    expect(DocumentiChat.istruzione(FormatoDocumento.auto, 'x'), contains('"formato"'));
  });

  test('Rifiuta payload non validi e accetta una richiesta di chiarimento', () async {
    expect(() => DocumentiChat.leggi('testo prima del JSON {}'), throwsFormatException);
    expect(DocumentiChat.chiarimento(DocumentiChat.leggi('{"chiarimento":"Quali dati?"}')), 'Quali dati?');
    await expectLater(DocumentiChat.genera(FormatoDocumento.excel, {'titolo': 'Test', 'righe': [[{'url':'x'}]]}), throwsFormatException);
    await expectLater(DocumentiChat.genera(FormatoDocumento.auto, {'titolo': 'Test'}), throwsFormatException);
    await expectLater(DocumentiChat.genera(FormatoDocumento.json, {'nome': 'a.json', 'contenuto': '{rotto'}), throwsFormatException);
    await expectLater(DocumentiChat.genera(FormatoDocumento.calendario, {'contenuto': 'nessun evento'}), throwsFormatException);
    await expectLater(DocumentiChat.apri('../mio-file.pdf'), throwsFormatException);
  });

  test('Legge il JSON anche dentro un blocco e il codice senza JSON', () {
    expect(DocumentiChat.leggi('Ecco il file:\n\u0060\u0060\u0060json\n{"titolo":"x","righe":[[1]]}\n\u0060\u0060\u0060')['titolo'], 'x');
    expect(DocumentiChat.leggiPer(FormatoDocumento.python, 'Ecco:\n\u0060\u0060\u0060python\nprint(1)\n\u0060\u0060\u0060')['contenuto'], 'print(1)');
    expect(DocumentiChat.leggiPer(FormatoDocumento.calendario, 'Ecco\nBEGIN:VCALENDAR\nBEGIN:VEVENT\nEND:VEVENT\nEND:VCALENDAR\nfine')['contenuto'],
        startsWith('BEGIN:VCALENDAR'));
    expect(() => DocumentiChat.leggiPer(FormatoDocumento.excel, 'non è JSON'), throwsFormatException);
  });

  test('Ripara parentesi in più e risposte interrotte solo dove ha senso', () {
    final d = DocumentiChat.leggi('{"titolo":"x","paragrafi":["a","b"],"note":"c"]}');
    expect(d['paragrafi'], ['a', 'b']);
    expect(d.containsKey('_troncato'), isFalse);
    final t = DocumentiChat.leggiPer(FormatoDocumento.excel, '{"titolo":"x","righe":[["A"],[1],[2');
    expect(t['righe'], [['A'], [1]]);
    expect(t['_troncato'], isTrue);
    expect(() => DocumentiChat.leggi('{"titolo":"x","righe":[["A"],[1],[2'), throwsFormatException);
    expect(() => DocumentiChat.leggiPer(FormatoDocumento.python, '{"nome":"a.py","contenuto":"print('), throwsFormatException);
  });

  test('Il primo titolo uguale al titolo del documento non si ripete', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.word, {'titolo': 'Relazione', 'paragrafi': ['# Relazione', 'Testo']});
    expect('>Relazione<'.allMatches(parte(doc, 'word/document.xml')).length, 1);
  });

  test('CSV con BOM, escaping, zero e difesa contro formule nel testo', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.csv, {
      'titolo': '../Incassi', 'righe': [['Prodotto; "A"', '=1+2', 0, null, 82.5]]
    });
    final t = utf8.decode(doc.byte);
    expect(doc.nome, 'Incassi.csv');
    expect(doc.byte.take(3), orderedEquals([239, 187, 191]));
    expect(t, contains('"Prodotto; ""A""";"\'=1+2";"0";"";"82,5"'));
  });

  test('TSV senza tabulazioni nelle celle', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.tsv, {'titolo': 'Dati', 'righe': [['a\tb', '@x'], [1, true]]});
    expect(doc.byte.take(3), orderedEquals([239, 187, 191]));
    expect(utf8.decode(doc.byte.sublist(3)), 'a b\t\'@x\r\n1\ttrue\r\n');
  });

  test('Excel genera un workbook, numeri reali e stringhe senza formule', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.excel, {
      'titolo': 'Incassi', 'righe': [['A & B', 0, '=1+2']]
    });
    expect(doc.nome, 'Incassi.xlsx');
    final sheet = parte(doc, 'xl/worksheets/sheet1.xml');
    expect(parte(doc, 'xl/workbook.xml'), contains('r:id="rId1"'));
    expect(sheet, contains('<c r="B1"><v>0</v></c>'));
    expect(sheet, contains('A &amp; B'));
    expect(sheet, contains('>=1+2</t>'));
    expect(sheet, isNot(contains('<f>')));
  });

  test('Excel con più fogli, intestazione in grassetto e colonne oltre la Z', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.excel, {'titolo': 'Anno', 'fogli': [
      {'nome': 'Gennaio', 'righe': [['Voce', 'Importo'], ['Luce', 82.5]]},
      {'nome': 'Gennaio', 'righe': [{'Voce': 'Gas', 'Importo': 4}]},
      {'nome': 'a/b', 'righe': [List.generate(28, (i) => i)]},
    ]});
    final libro = parte(doc, 'xl/workbook.xml');
    expect(libro, contains('name="Gennaio"'));
    expect(libro, contains('name="Gennaio (2)"'));
    expect(libro, contains('name="a b"'));
    expect(parte(doc, 'xl/worksheets/sheet1.xml'), contains('<c r="A1" s="1" t="inlineStr">'));
    expect(parte(doc, 'xl/worksheets/sheet1.xml'), contains('state="frozen"'));
    expect(parte(doc, 'xl/worksheets/sheet2.xml'), contains('>Gas</t>'));
    expect(parte(doc, 'xl/worksheets/sheet3.xml'), contains('<c r="AB1"><v>27</v></c>'));
    expect(parte(doc, '[Content_Types].xml'), contains('/xl/worksheets/sheet3.xml'));
  });

  test('Word comprime testo con caratteri XML e paragrafi', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.word, {
      'titolo': 'Report <test>', 'paragrafi': ['Primo & secondo', 'Riga\nA capo']
    });
    expect(doc.nome, 'Report_test.docx');
    final xml = parte(doc, 'word/document.xml');
    expect(xml, contains('Report &lt;test&gt;'));
    expect(xml, contains('Primo &amp; secondo'));
    expect(xml, contains('<w:br/>'));
  });

  test('Word con titoli, elenchi e grassetto', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.word, {
      'titolo': 'Relazione è pronta', 'paragrafi': ['# Introduzione', 'Un **punto chiave** qui.', '- primo\n- secondo']
    });
    expect(doc.nome, 'Relazione_e_pronta.docx');
    final xml = parte(doc, 'word/document.xml');
    expect(xml, contains('<w:pStyle w:val="Heading1"/>'));
    expect(xml, contains('<w:rPr><w:b/></w:rPr><w:t xml:space="preserve">punto chiave</w:t>'));
    expect('<w:numId w:val="1"/>'.allMatches(xml).length, 2);
    expect(parte(doc, 'word/styles.xml'), contains('w:styleId="Heading1"'));
  });

  test('PDF apribile e con contenuto di testo', () async {
    final file = await DocumentiChat.genera(FormatoDocumento.pdf, {
      'titolo': 'Rapporto', 'paragrafi': ['Incasso: 300 euro.', 'Giornata conclusa.']
    });
    expect(file.byte.take(4), orderedEquals(ascii.encode('%PDF')));
    final d = PdfDocument(inputBytes: file.byte);
    try {
      expect(d.pages.count, greaterThan(0));
      expect(PdfTextExtractor(d).extractText(), contains('300 euro'));
    } finally {
      d.dispose();
    }
  });

  test('PDF con emoji, simboli e testo lungo non si blocca', () async {
    final file = await DocumentiChat.genera(FormatoDocumento.pdf, {
      'titolo': 'Prova 😀', 'paragrafi': ['# Costi', '- Totale: 30 € → pagato ✓', for (var i = 0; i < 80; i++) 'Paragrafo $i con abbastanza testo da riempire più pagine.']
    });
    final d = PdfDocument(inputBytes: file.byte);
    try {
      expect(d.pages.count, greaterThan(1));
      expect(PdfTextExtractor(d).extractText(), contains('Paragrafo 79'));
    } finally {
      d.dispose();
    }
  });

  test('ODS e ODT: mimetype per primo e non compresso', () async {
    for (final (formato, dati) in [
      (FormatoDocumento.ods, <String, dynamic>{'titolo': 'Foglio', 'righe': [['Voce', 'Valore'], ['A', 1.5], ['B', true]]}),
      (FormatoDocumento.odt, <String, dynamic>{'titolo': 'Testo', 'paragrafi': ['## Parte', 'Ciao **mondo**']}),
    ]) {
      final doc = await DocumentiChat.genera(formato, dati);
      final z = ZipDecoder().decodeBytes(doc.byte, verify: true);
      expect(z.files.first.name, 'mimetype');
      expect(utf8.decode(z.files.first.content as List<int>), formato.mime);
      expect(doc.byte.sublist(30, 38), orderedEquals(ascii.encode('mimetype')));
      expect(doc.byte.sublist(8, 10), orderedEquals([0, 0])); // nessuna compressione
      expect(parte(doc, 'META-INF/manifest.xml'), contains(formato.mime));
    }
    final ods = await DocumentiChat.genera(FormatoDocumento.ods, {'titolo': 'F', 'righe': [['x'], [2]]});
    expect(parte(ods, 'content.xml'), contains('office:value-type="float" office:value="2"'));
  });

  test('RTF con caratteri speciali e accenti', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.rtf, {'titolo': 'Città', 'paragrafi': ['a {b} \\ c', '- voce', '**forte**']});
    final t = ascii.decode(doc.byte);
    expect(t, startsWith('{\\rtf1'));
    expect(t, contains('Citt\\u224?'));
    expect(t, contains('a \\{b\\} \\\\ c'));
    expect(t, contains('\\u8226?'));
    expect(t, contains('{\\b forte}'));
    expect(t, endsWith('}'));
  });

  test('PowerPoint con copertina e una slide per argomento', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.powerpoint, {'titolo': 'Il Sole', 'sottotitolo': 'Breve', 'slide': [
      {'titolo': 'Cos\'è', 'punti': ['Una **stella**', 'Molto calda']},
      {'titolo': 'Età', 'testo': '- 4,6 miliardi di anni'},
    ]});
    expect(doc.nome, 'Il_Sole.pptx');
    final z = ZipDecoder().decodeBytes(doc.byte, verify: true);
    expect(z.files.where((f) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name)).length, 3);
    expect(parte(doc, 'ppt/presentation.xml'), contains('<p:sldId id="258" r:id="rId13"/>'));
    expect(parte(doc, 'ppt/slides/slide1.xml'), contains('>Il Sole</a:t>'));
    expect(parte(doc, 'ppt/slides/slide2.xml'), contains('b="1" dirty="0"><a:solidFill><a:srgbClr val="302A26"/></a:solidFill></a:rPr><a:t>stella</a:t>'));
    expect(parte(doc, 'ppt/slides/slide3.xml'), contains('>4,6 miliardi di anni</a:t>'));
    expect(parte(doc, '[Content_Types].xml'), contains('/ppt/theme/theme1.xml'));
  });

  test('File di testo: nome, estensione giusta e contenuto ripulito', () async {
    final py = await DocumentiChat.genera(FormatoDocumento.python, {'nome': 'Media voti.txt', 'contenuto': '\u0060\u0060\u0060python\nprint(1)\n\u0060\u0060\u0060'});
    expect(py.nome, 'Media_voti.py');
    expect(utf8.decode(py.byte), 'print(1)\n');
    final js = await DocumentiChat.genera(FormatoDocumento.json, {'regioni': ['Umbria']});
    expect(utf8.decode(js.byte), '{\n  "regioni": [\n    "Umbria"\n  ]\n}\n');
    final svg = await DocumentiChat.genera(FormatoDocumento.svg, {'nome': 'c.svg', 'contenuto': '<svg><script>x()</script><circle r="1"/></svg>'});
    expect(utf8.decode(svg.byte), '<svg xmlns="http://www.w3.org/2000/svg"><circle r="1"/></svg>\n');
    final html = await DocumentiChat.genera(FormatoDocumento.html, {'titolo': 'Prova', 'contenuto': '<h1>Ciao</h1>'});
    expect(html.nome, 'Prova.html');
    expect(utf8.decode(html.byte), contains('<!DOCTYPE html>'));
  });

  test('Calendario e contatto con i campi obbligatori e righe CRLF', () async {
    final ics = await DocumentiChat.genera(FormatoDocumento.calendario, {'nome': 'dentista.ics', 'contenuto':
        'BEGIN:VEVENT\nSUMMARY:Dentista NaN\nDTSTART:20270115T090000\nEND:VEVENT'});
    final t = utf8.decode(ics.byte);
    expect(ics.nome, 'dentista.ics');
    expect(t, startsWith('BEGIN:VCALENDAR\r\nPRODID:-//Surrexi//Mira//IT\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:'));
    expect(t, contains('\r\nDTSTAMP:'));
    expect(t, endsWith('END:VEVENT\r\nEND:VCALENDAR\r\n'));
    expect(t.split('\r\n').every((r) => utf8.encode(r).length <= 75), isTrue);
    final vcf = await DocumentiChat.genera(FormatoDocumento.contatto, {'nome': 'mario.vcf', 'contenuto': 'FN:Mario Rossi\nTEL:+39333'});
    expect(utf8.decode(vcf.byte), 'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Mario Rossi\r\nTEL:+39333\r\nEND:VCARD\r\n');
  });

  test('Con il formato scelto da Mira vale il campo «formato» o quello dei dati', () async {
    expect((await DocumentiChat.genera(FormatoDocumento.auto, {'formato': 'pptx', 'titolo': 'T', 'slide': [{'titolo': 'A'}]})).nome, 'T.pptx');
    expect((await DocumentiChat.genera(FormatoDocumento.auto, {'nome': 'lista.txt', 'contenuto': 'latte'})).formato, FormatoDocumento.txt);
    expect((await DocumentiChat.genera(FormatoDocumento.auto, {'formato': 'docx', 'titolo': 'T', 'righe': [['A']]})).nome, 'T.xlsx');
    expect((await DocumentiChat.genera(FormatoDocumento.auto, {'titolo': 'Note', 'paragrafi': ['x']})).nome, 'Note.docx');
  });

  test('Il riferimento locale resta nello storico, i vecchi messaggi restano leggibili', () {
    const m = MessaggioSalvato(false, 'A.csv', documento: 'abcdefabcdefabcdefabcdef/A.csv');
    expect(MessaggioSalvato.daJson(m.toJson()).documento, m.documento);
    expect(MessaggioSalvato.daJson({'io': true, 't':'ciao'}).documento, isNull);
  });
}
