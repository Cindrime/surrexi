import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Riconosce le richieste per il PC', () {
    expect(AzioniPC.richiesta('Sul PC crea una cartella Progetti sul desktop'), isTrue);
    expect(AzioniPC.richiesta('apri excel nel mio computer'), isTrue);
    expect(AzioniPC.richiesta('pc: apri notepad'), isTrue);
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
}
