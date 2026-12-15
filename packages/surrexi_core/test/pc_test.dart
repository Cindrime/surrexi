import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Riconosce le richieste per il PC', () {
    expect(AzioniPC.richiesta('Sul PC crea una cartella Progetti sul desktop'), isTrue);
    expect(AzioniPC.richiesta('apri excel nel mio computer'), isTrue);
    expect(AzioniPC.richiesta('pc: apri notepad'), isTrue);
    expect(AzioniPC.richiesta('Creami una cartella sul desktop chiamata Foto'), isTrue);
    expect(AzioniPC.richiesta('crea una cartella Progetti'), isTrue);
    expect(AzioniPC.richiesta('scrivi un file nella scrivania'), isTrue);
    expect(AzioniPC.richiesta('Che sfondo metto sul desktop?'), isFalse);
    expect(AzioniPC.richiesta('Salvami la lista della spesa in un file sul desktop'), isTrue);
    expect(AzioniPC.richiesta('Come si organizzano le cartelle del telefono?'), isFalse);
    expect(AzioniPC.titoloEsito(2, 2), startsWith('Fatto sul PC'));
    expect(AzioniPC.titoloEsito(0, 2), 'Sul PC non è stato fatto niente:');
    expect(AzioniPC.titoloEsito(1, 3), 'Sul PC ho fatto solo 1 azioni su 3:');
    expect(AzioniPC.esito(const ComandoPC('crea_cartella', percorso: '%USERPROFILE%\\Desktop\\Foto'), 'fatto',
            'Cartella creata e ricontrollata: C:\\Users\\a\\OneDrive\\Desktop\\Foto'),
        contains('OneDrive'));
    expect(AzioniPC.richiesta('Che computer mi consigli?'), isFalse);
    expect(AzioniPC.richiesta('Quanto costa un PC portatile?'), isFalse);
  });

  test('Legge il piano, scarta le azioni non previste, dice quelle delicate', () {
    final p = AzioniPC.leggiPiano('```json\n{"azioni":['
        '{"azione":"crea_cartella","percorso":"%USERPROFILE%\\\\Desktop\\\\Progetti","spiegazione":"cartella nuova"},'
        '{"azione":"scrivi_file","percorso":"%USERPROFILE%\\\\Desktop\\\\Progetti\\\\note.txt","contenuto":"ciao"},'
        '{"azione":"cancella","percorso":"C:\\\\"},'
        '{"azione":"esegui","script":"Get-Date"},'
        '{"azione":"apri","percorso":"notepad"},{"azione":"apri","percorso":"C:\\\\x\\\\y.bat"}]}\n```');
    expect(p.azioni.map((c) => c.azione), ['crea_cartella', 'scrivi_file', 'esegui', 'apri', 'apri']);
    expect(p.azioni.map((c) => c.delicata), [false, false, true, false, true]);
    expect(p.azioni[1].toJson()['contenuto'], 'ciao');
    expect(p.azioni[0].descrizione, startsWith('Crea la cartella'));
    final d = AzioniPC.leggiPiano('{"azioni":[],"domanda":"Quale file vuoi aprire?"}');
    expect(d.azioni, isEmpty);
    expect(d.domanda, 'Quale file vuoi aprire?');
    expect(AzioniPC.leggiPiano('boh').azioni, isEmpty);
  });

  test('Righe di esito', () {
    const c = ComandoPC('elenca', percorso: 'Desktop');
    expect(AzioniPC.esito(c, 'fatto', 'a.txt\nb.txt'), contains('```\na.txt'));
    expect(AzioniPC.esito(const ComandoPC('esegui', script: 'x'), 'rifiutato', ''), startsWith('✋'));
    expect(AzioniPC.esito(const ComandoPC('apri', percorso: 'notepad'), 'scaduto', ''), contains('non l’ha preso'));
  });

  test('Interruttore acceso di default', () {
    final a = ArchivioInMemoria();
    expect(Modello(a).pcAttivo, isTrue);
    a.scrivi(AzioniPC.chiave, '0');
    expect(Modello(a).pcAttivo, isFalse);
  });

  test('file lunghi per il PC: piano con «genera», scrittura a parti', () {
    final piano = AzioniPC.leggiPiano('{"azioni":[{"azione":"scrivi_file","percorso":"%USERPROFILE%\\\\Desktop\\\\tetris.html",'
        '"contenuto":"","genera":"Tetris neon con power-up"},{"azione":"apri","percorso":"%USERPROFILE%\\\\Desktop\\\\tetris.html"}]}');
    expect(piano.azioni, hasLength(2));
    expect(piano.azioni.first.genera, 'Tetris neon con power-up');
    expect(piano.azioni.first.toJson().containsKey('genera'), isFalse);
    expect(AzioniPC.domandaPiano('crealo sul pc', precedente: '8. Tetris neon edition'), contains('8. Tetris neon edition'));
    expect(AzioniPC.domandaContenuto(piano.azioni.first, 'crea tetris'), contains('HTML'));
    expect(AzioniPC.pulisciContenuto('```html\n<html></html>\n```'), '<html></html>');
    expect(AzioniPC.finito('a.html', '<html>\n</html>\n', 100), isTrue);
    expect(AzioniPC.finito('a.html', '<html>\n<body>', 100), isFalse);
    expect(AzioniPC.unisci('riga1\nriga2\nrig', 'riga2\nriga3\n</html>'), 'riga1\nriga2\nriga3\n</html>');
    expect(AzioniPC.unisci('riga1\nriga2\n', 'riga3'), 'riga1\nriga2\nriga3');
    expect(piano.azioni.first.conContenuto('x').toJson()['contenuto'], 'x');
  });
}
