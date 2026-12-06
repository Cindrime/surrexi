import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/documenti_chat.dart';
import 'package:surrexi/servizi/esporta_chat.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  const chat = [
    (io: true, testo: 'Come si fa la carbonara?'),
    (io: false, testo: '## Ingredienti\n- **guanciale**\n- uova\n\n```\nnon serve codice\n```\nBuon appetito!'),
  ];

  test('Word: un titolo per ogni messaggio e il testo sotto', () async {
    final doc = await EsportaChat.genera(FormatoDocumento.word, 'Ricetta carbonara', 'Mira', chat);
    expect(doc.nome, endsWith('.docx'));
    final z = ZipDecoder().decodeBytes(doc.byte, verify: true);
    final xml = utf8.decode(z.findFile('word/document.xml')!.content as List<int>);
    expect(xml, contains('Ricetta carbonara'));
    expect(xml, contains('>Tu<'));
    expect(xml, contains('>Mira<'));
    expect(xml, contains('guanciale'));
    expect(xml, contains('Buon appetito!'));
    expect(xml, isNot(contains('```')));
  });

  test('PDF: si apre e contiene la conversazione', () async {
    final doc = await EsportaChat.genera(FormatoDocumento.pdf, '', 'Mira', chat);
    expect(doc.nome, endsWith('.pdf'));
    final d = PdfDocument(inputBytes: doc.byte);
    try {
      final testo = PdfTextExtractor(d).extractText();
      expect(testo, contains('Chat con Mira'));
      expect(testo, contains('Come si fa la carbonara?'));
      expect(testo, contains('guanciale'));
    } finally {
      d.dispose();
    }
  });

  test('chat lunghissima: entra nei limiti e lo dice', () async {
    final lunga = [for (var i = 0; i < 600; i++) (io: i.isEven, testo: 'Messaggio $i ${'parola ' * 300}')];
    final dati = EsportaChat.dati('Lunga', 'Mira', lunga);
    expect((dati['paragrafi'] as List).last, contains('troppo lunga'));
    final doc = await EsportaChat.genera(FormatoDocumento.word, 'Lunga', 'Mira', lunga);
    expect(doc.byte, isNotEmpty);
    // Un messaggio da solo più lungo di 8000 caratteri viene spezzato.
    final enorme = await EsportaChat.genera(FormatoDocumento.pdf, 'Enorme', 'Mira', [(io: false, testo: 'a b ' * 9000)]);
    expect(enorme.byte, isNotEmpty);
  });
}
