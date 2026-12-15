import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/controllo_documento.dart';
import 'package:surrexi/servizi/documenti_chat.dart';

void main() {
  test('Una tabella ben fatta non ha difetti', () {
    final d = {'titolo': 'Spese', 'righe': [['Voce', 'Importo'], ['Affitto', 800], ['Luce', 60]]};
    expect(ControlloDocumento.difettiDeiDati(d), isEmpty);
  });

  test('Trova righe storte, vuote e colonne vuote', () {
    final d = {'righe': [['Voce', 'Importo', 'Note'], ['Affitto', 800], ['', null, ''], ['Luce', 60, null], ['Gas', 40, null]]};
    final p = ControlloDocumento.difettiDeiDati(d);
    expect(p.any((e) => e.contains('numero di colonne')), isTrue);
    expect(p.any((e) => e.contains('vuote')), isTrue);
    expect(p.any((e) => e.contains('colonna 3')), isTrue);
  });

  test('Trova tabelle finte con le barre e simboli grezzi', () {
    final d = {'paragrafi': ['# Titolo', '| a | b |', '|---|---|', 'Testo **grassetto**']};
    final p = ControlloDocumento.difettiDeiDati(d);
    expect(p.any((e) => e.contains('barre')), isTrue);
    expect(p.any((e) => e.contains('simboli')), isTrue);
  });

  test('Il file riaperto deve contenere il testo scritto nei dati', () async {
    final dati = {'titolo': 'Preventivo cucina', 'paragrafi': ['Fornitura mobili componibili', 'Installazione completa elettrodomestici', 'Pagamento trenta giorni']};
    final file = await DocumentiChat.genera(FormatoDocumento.word, dati);
    final r = await ControlloDocumento.riapri(file, dati);
    expect(r.problemi, isEmpty, reason: r.problemi.join('; '));
    expect(r.testo, contains('Fornitura mobili'));
  });

  test('Excel, PDF e CSV si riaprono senza perdite', () async {
    final dati = {'titolo': 'Spese mensili', 'righe': [['Voce', 'Importo'], ['Affitto', 800], ['Bolletta luce', 60], ['Abbonamento palestra', 35], ['Spesa alimentare', 300]]};
    for (final f in [FormatoDocumento.excel, FormatoDocumento.csv, FormatoDocumento.ods]) {
      final file = await DocumentiChat.genera(f, dati);
      final r = await ControlloDocumento.riapri(file, dati);
      expect(r.problemi, isEmpty, reason: '${f.estensione}: ${r.problemi.join('; ')}');
    }
    final doc = {'titolo': 'Relazione', 'paragrafi': ['Introduzione generale', 'Il progetto riguarda la sistemazione completa del giardino comunale']};
    final pdf = await DocumentiChat.genera(FormatoDocumento.pdf, doc);
    expect((await ControlloDocumento.riapri(pdf, doc)).problemi, isEmpty);
    // Mira dice cosa ha controllato davvero (15/12/2026).
    final rp = await ControlloDocumento.riapri(pdf, doc);
    expect(rp.controlli.first, matches(RegExp(r'^riaperto il file \(1 pagina, \d+ parole rilette\)$')));
    expect(rp.controlli, contains('2 paragrafi'));
    final xls = await ControlloDocumento.riapri(await DocumentiChat.genera(FormatoDocumento.excel, dati), dati);
    expect(xls.controlli, contains('tabella di 5 righe × 2 colonne'));
    expect(ControlloDocumento.notaOk(xls.controlli, riletto: true), endsWith('riletto e confrontato con la tua richiesta.'));
  });

  test('Un file danneggiato o che ha perso il contenuto viene segnalato', () async {
    final dati = {'titolo': 'Prova', 'paragrafi': ['Alpha bravo charlie delta echo', 'Foxtrot golf hotel india juliet']};
    final file = await DocumentiChat.genera(FormatoDocumento.word, dati);
    final rotto = DocumentoGenerato(file.nome, file.byte.sublist(0, 40), formato: file.formato);
    expect((await ControlloDocumento.riapri(rotto, dati)).problemi.single, contains('danneggiato'));
    final altro = {'titolo': 'Prova', 'paragrafi': ['Kilo lima mike november oscar', 'Papa quebec romeo sierra tango']};
    expect((await ControlloDocumento.riapri(file, altro)).problemi.single, contains('manca parte del testo'));
    expect((await ControlloDocumento.riapri(DocumentoGenerato('v.docx', file.byte.sublist(0, 0)), dati)).problemi, isNotEmpty);
  });
}
