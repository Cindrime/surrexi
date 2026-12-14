import 'package:surrexi_core/surrexi_core.dart';
import 'package:surrexi_core/src/nota_contesto.dart';
import 'package:test/test.dart';

void main() {
  const giorno = 86400000;

  test('crea, aggiorna e chiude un lavoro; ignora azioni del quaderno e segreti', () async {
    var t = 1000000;
    final l = LavoriInCorso(ArchivioInMemoria(), adesso: () => t);
    var c = await l.applica([
      {'azione': 'lavoro', 'argomento': 'Tesi di laurea', 'richiesta': 'Rivedere il capitolo 2', 'stato': 'Sistemata l\'introduzione', 'prossimo_passo': 'Riscrivere le conclusioni'},
      {'azione': 'scrivi', 'argomento': 'x', 'titolo': 't', 'descrizione': 'd', 'testo': 'y'},
      {'azione': 'lavoro', 'argomento': 'banca', 'richiesta': 'Bonifico', 'stato': 'IBAN IT60X0542811101000000123456', 'prossimo_passo': 'inviare'},
      {'azione': 'lavoro', 'argomento': 'vuoto', 'richiesta': 'Niente', 'stato': '', 'prossimo_passo': ''},
    ], 'chat1');
    expect(c, ['Rivedere il capitolo 2']);
    expect(l.lavori.single.argomento, 'tesi-di-laurea');
    expect(l.lavori.single.chat, 'chat1');
    t += 1000;
    c = await l.applica([
      {'azione': 'lavoro', 'argomento': 'tesi-di-laurea', 'stato': 'Conclusioni scritte', 'prossimo_passo': 'Rilettura finale'},
    ], 'chat2');
    expect(l.lavori.single.richiesta, 'Rivedere il capitolo 2', reason: 'la richiesta resta se non cambia');
    expect(l.lavori.single.stato, 'Conclusioni scritte');
    expect(await l.applica([{'azione': 'lavoro_finito', 'argomento': 'tesi-di-laurea'}], 'chat2'), hasLength(1));
    expect(l.lavori, isEmpty);
  });

  test('si propone solo in altre chat, entro 30 giorni, e con l\'interruttore acceso', () async {
    var t = 0;
    final l = LavoriInCorso(ArchivioInMemoria(), adesso: () => t);
    await l.applica([{'azione': 'lavoro', 'argomento': 'a', 'richiesta': 'Piano viaggio', 'stato': 'Scelta la città', 'prossimo_passo': 'Prenotare'}], 'c1');
    expect(l.daProporre('c1'), isEmpty);
    expect(l.daProporre('c2').single.richiesta, 'Piano viaggio');
    t = 29 * giorno;
    expect(l.daProporre('c2'), hasLength(1));
    t = 31 * giorno;
    expect(l.daProporre('c2'), isEmpty);
    t = 0;
    await l.impostaAttivo(false);
    expect(l.attivo, isFalse);
    expect(l.daProporre('c2'), isEmpty);
    await l.impostaAttivo(true);
    await l.cancella('a');
    expect(l.lavori, isEmpty);
  });

  test('tetto di lavori, e acceso di default', () async {
    final l = LavoriInCorso(ArchivioInMemoria());
    expect(l.attivo, isTrue);
    for (var i = 0; i < LavoriInCorso.maxLavori + 3; i++) {
      await l.applica([{'azione': 'lavoro', 'argomento': 'l$i', 'richiesta': 'R$i', 'stato': 's', 'prossimo_passo': 'p'}], 'c');
    }
    expect(l.lavori, hasLength(LavoriInCorso.maxLavori));
    await l.cancellaTutto();
    expect(l.lavori, isEmpty);
  });

  test('i lavori entrano nel contesto di una chat nuova con la loro istruzione', () {
    final c = Conversazione('x', 'Oggi', 0, 0, [const MessaggioSalvato(true, 'Ciao')], personalita: 'surrexi2');
    final lav = LavoriInCorso.contesto(
        [const LavoroInCorso('a', 'Piano viaggio', 'Scelta la città', 'Prenotare', 0, 'c1')],
        adesso: () => 2 * 86400000);
    final dati = Quaderno.contesto(const [], const [], lavori: lav);
    expect(dati, isNotNull);
    final s = NotaContesto.prepara(c, [const Turno(true, 'Ciao Mira')], quaderno: dati);
    expect(s.first.testo, contains('lavori_in_corso'));
    expect(s.first.testo, contains('Piano viaggio'));
    expect(s.first.testo, contains('vuoi riprendere'));
    expect(Quaderno.contesto(const [], const [], lavori: const []), isNull);
  });
}
