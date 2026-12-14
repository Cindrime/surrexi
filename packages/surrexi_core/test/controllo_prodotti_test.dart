import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Legge un esito positivo e uno con difetti', () {
    final ok = ControlloProdotti.leggi('{"ok":true,"mancano":[]}')!;
    expect(ok.ok, isTrue);
    final no = ControlloProdotti.leggi('```json\n{"ok":false,"mancano":["manca la neve","cane assente"]}\n```')!;
    expect(no.ok, isFalse);
    expect(no.problemi, ['manca la neve', 'cane assente']);
  });

  test('ok:true con difetti elencati non è un via libera', () {
    final e = ControlloProdotti.leggi('Ecco: {"ok":true,"mancano":["tabella storta"]}')!;
    expect(e.ok, isFalse);
  });

  test('Risposte illeggibili non contano come controllo riuscito', () {
    expect(ControlloProdotti.leggi('Sì, va tutto bene'), isNull);
    expect(ControlloProdotti.leggi('{"ok":"forse"}'), isNull);
    expect(ControlloProdotti.leggi('{rotto'), isNull);
  });

  test('Le domande contengono richiesta e descrizione e trattano il testo come dato', () {
    final d = ControlloProdotti.domandaImmagine('un faro mentre nevica', 'lighthouse at night');
    expect(d, contains('un faro mentre nevica'));
    expect(d, contains('neve'));
    expect(d, contains('dato'));
    expect(ControlloProdotti.domandaTesto('un preventivo', 'a | b', tipo: 'file Word'), contains('a | b'));
  });

  test('Correzione e dichiarazione', () {
    expect(ControlloProdotti.correzioneImmagine(['manca la neve']), contains('manca la neve'));
    expect(ControlloProdotti.dichiara(['manca la neve'], immagine: true), startsWith('Attenzione: nell\'immagine'));
  });

  test('Interruttore acceso di default', () {
    final archivio = ArchivioInMemoria();
    final modello = Modello(archivio);
    expect(modello.controllaProdotti, isTrue);
    archivio.scrivi(Modello.kControllaProdotti, '0');
    expect(modello.controllaProdotti, isFalse);
  });
}
