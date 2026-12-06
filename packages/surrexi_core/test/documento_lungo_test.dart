import 'dart:convert';
import 'dart:io';
import 'package:surrexi_core/src/archivio_fatti.dart';
import 'package:surrexi_core/src/nota_contesto.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

/// Un documento di circa 60 pagine: capitoli tutti simili, con un solo dato
/// nascosto verso la fine.
String documentoDiProva() {
  final b = StringBuffer('Contratto di locazione — Condominio Aurora\n\nTra le parti si conviene quanto segue.\n\n');
  for (var c = 1; c <= 60; c++) {
    b.writeln('Capitolo $c. Norme generali di convivenza');
    b.writeln();
    for (var p = 0; p < 3; p++) {
      b.writeln('Gli inquilini rispettano gli orari di riposo, la pulizia delle scale e il regolamento '
          'del cortile. Le biciclette si lasciano nel locale apposito e i rifiuti si separano secondo '
          'il calendario comunale. Eventuali danni sono segnalati all\'amministratore entro sette giorni. ($c.$p)');
      b.writeln();
    }
    if (c == 47) {
      b.writeln('Il canone mensile dell\'appartamento di via Larici è di 845 euro, da versare entro il giorno 5.');
      b.writeln();
    }
  }
  b.writeln('Firmato a Torino.');
  return b.toString();
}

void main() {
  test('Divide senza superare la misura e senza spezzare i caratteri', () {
    final testo = '${List.filled(900, '🧮 ').join()}\n\n${documentoDiProva()}';
    final pezzi = DocumentoLungo.dividi(testo);
    expect(pezzi.length, greaterThan(20));
    for (final p in pezzi) {
      expect(utf8.encode(p).length, lessThanOrEqualTo(DocumentoLungo.bytePezzo));
      expect(() => utf8.decode(utf8.encode(p)), returnsNormally);
    }
    String senzaSpazi(String s) => s.replaceAll(RegExp(r'\s'), '');
    expect(senzaSpazi(pezzi.join()), senzaSpazi(testo));
  });

  test('Il dato in fondo a un documento lungo arriva a Mira', () {
    final d = DocumentoLungo('contratto.pdf', documentoDiProva());
    expect(d.lungo, isTrue);
    expect(d.byte, greaterThan(50000));
    final q = d.perDomanda('Quanto è il canone di via Larici?');
    expect(q, contains('845 euro'));
    expect(q, startsWith('Domanda: Quanto è il canone di via Larici?'));
    expect(q, contains(DocumentoLungo.intestazione));
    expect(q, contains('[parte 1 di ${d.pezzi.length}]'));
    // Resta dentro il limite del gateway (12.000 byte) con margine per la cronologia.
    expect(utf8.encode(q).length, lessThan(8000));
  });

  test('Caso peggiore: documento denso e domanda lunga restano sotto il limite del gateway', () {
    final denso = List.generate(400, (i) => 'Il canone, la caparra e le spese condominiali del box $i sono indicati qui.').join('\n\n');
    final d = DocumentoLungo('spese.pdf', denso);
    final domanda = 'Quanto costano canone caparra spese condominiali? ${'Spiegami bene ogni voce. ' * 150}';
    final q = d.perDomanda(domanda);
    expect(utf8.encode(q).length, lessThanOrEqualTo(11500));
    expect(q, contains('[parte'));
  });

  test('Un riassunto riceve parti da tutto il documento', () {
    final d = DocumentoLungo('contratto.pdf', documentoDiProva());
    final scelti = d.scegli('Riassumi il contenuto del file.');
    expect(scelti.first, 0);
    expect(scelti.last, greaterThan(d.pezzi.length * 3 ~/ 4));
    expect(scelti.length, greaterThan(3));
  });

  test('Un documento corto arriva intero', () {
    final d = DocumentoLungo('nota.txt', 'Riunione martedì alle 10.\n\nPortare il preventivo.');
    expect(d.lungo, isFalse);
    final q = d.perDomanda('Quando è la riunione?');
    expect(q, contains('testo completo'));
    expect(q, contains('Portare il preventivo.'));
    expect(q, isNot(contains('[parte')));
  });

  test('Le domande successive usano il documento solo se lo riguardano', () {
    final d = DocumentoLungo('contratto.pdf', documentoDiProva());
    expect(d.pertinente('E il canone di via Larici?'), isTrue);
    expect(d.pertinente('Cosa dice il capitolo 12?'), isTrue);
    expect(d.pertinente('Fammi un riassunto'), isTrue);
    expect(d.pertinente('Grazie mille!'), isFalse);
    expect(d.pertinente('Che tempo fa domani a Napoli?'), isFalse);
  });

  test('File vuoti respinti, file enormi tagliati', () {
    expect(() => DocumentoLungo('scansione.pdf', '   '), throwsFormatException);
    final enorme = DocumentoLungo('libro.txt', List.filled(DocumentoLungo.byteMassimo ~/ 10 + 10, 'abcdefghi ').join());
    expect(enorme.troncato, isTrue);
    expect(enorme.byte, lessThanOrEqualTo(DocumentoLungo.byteMassimo));
    final cronometro = Stopwatch()..start();
    expect(enorme.perDomanda('Cosa dice?'), contains('abcdefghi'));
    expect(enorme.pezzi.length, greaterThan(2000));
    // Sul telefono si prepara mentre si sceglie il file: deve restare rapido.
    expect(cronometro.elapsedMilliseconds, lessThan(3000));
  });

  group('Con l\'archivio della chat', () {
    late Directory dir;
    late ArchivioFatti db;
    late ArchivioInMemoria arc;
    Surrexi nuova() => Surrexi(
          memoria: Memoria(arc),
          modello: Modello(arc, serverBase: 'https://srv.test'),
          contenuti: Contenuti(dir, arc, Server()),
          feedback: CodaFeedback(dir, arc, Server()),
          archivio: arc,
          fattiChat: db,
        )..personalita = 'surrexi2';
    setUp(() {
      dir = Directory.systemTemp.createTempSync('mira-doc');
      db = ArchivioFatti(File('${dir.path}/memoria.sqlite'));
      arc = ArchivioInMemoria();
    });
    tearDown(() {
      db.chiudi();
      dir.deleteSync(recursive: true);
    });

    test('Il documento resta con la chat e se ne va quando la si elimina', () async {
      final a = nuova();
      a.allegaDocumento(DocumentoLungo('contratto.pdf', documentoDiProva()));
      final c = Conversazione('C1', 'Contratto', 0, 0, [
        const MessaggioSalvato(true, '📎 contratto.pdf\nDi cosa parla?'),
        const MessaggioSalvato(false, 'Di un contratto di locazione.'),
      ], personalita: 'surrexi2');
      await a.conversazioni.salva(c);
      a.conservaDocumento(c);
      a.nuovaChat();
      expect(a.documento, isNull);
      a.riprendi(a.conversazioni.leggi('C1')!);
      expect(a.documento?.nome, 'contratto.pdf');
      expect(a.documento!.perDomanda('Quanto è il canone di via Larici?'), contains('845 euro'));
      a.togliDocumento(conversazione: c);
      a.riprendi(c);
      expect(a.documento, isNull);

      a.allegaDocumento(DocumentoLungo('contratto.pdf', documentoDiProva()));
      a.conservaDocumento(c);
      await a.conversazioni.elimina('C1');
      expect(db.documento('C1'), isNull);
    });

    test('Ripartire da un messaggio dimentica ciò che veniva dopo', () {
      final a = nuova();
      final c = Conversazione('C2', '', 0, 0, [
        const MessaggioSalvato(true, 'Il codice è ZQ-2'),
        const MessaggioSalvato(false, 'Va bene.'),
        const MessaggioSalvato(true, 'Il codice è AB-7'),
        const MessaggioSalvato(false, 'Aggiornato.'),
      ], personalita: 'surrexi2');
      String citazioni(String domanda) => NotaContesto.prepara(c, [Turno(true, domanda)], archivio: db)
          .map((t) => t.testo)
          .where((t) => t.contains('citazioni_utente'))
          .join();
      // Lo scambio più vecchio esce dalla cronologia e resta solo come citazione.
      for (var i = 0; i < 10; i++) {
        c.messaggi.addAll([MessaggioSalvato(true, 'Parliamo del film $i ${'x' * 600}?'), const MessaggioSalvato(false, 'Certo.')]);
      }
      expect(citazioni('Qual è il codice?'), contains('AB-7'));
      expect(db.cursore('C2'), greaterThan(2));

      // Modifica del secondo messaggio: restano solo i primi due.
      a.tornaA(c.messaggi.take(2).toList(), conversazione: c);
      expect(c.messaggi.length, 2);
      expect(a.storia.map((t) => t.testo), ['Il codice è ZQ-2', 'Va bene.']);
      expect(db.cursore('C2'), 0);
      for (var i = 0; i < 10; i++) {
        c.messaggi.addAll([MessaggioSalvato(true, 'Parliamo del libro $i ${'y' * 600}?'), const MessaggioSalvato(false, 'Certo.')]);
      }
      final dopo = citazioni('Qual è il codice?');
      expect(dopo, contains('ZQ-2'));
      expect(dopo, isNot(contains('AB-7')));
    });
  });
}
