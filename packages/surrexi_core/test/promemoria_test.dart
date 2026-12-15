import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  // domenica 6 dicembre 2026, ore 15:42
  final adesso = DateTime(2026, 12, 6, 15, 42);
  RichiestaPromemoria? p(String f) => RichiestaPromemoria.leggi(f, adesso);

  test('ricordami alle 18 di…', () {
    final r = p('Ricordami alle 18 di chiamare Marco')!;
    expect(r.quando, DateTime(2026, 12, 6, 18));
    expect(r.testo, 'Chiamare Marco');
  });

  test('orari con minuti, mezza e parti del giorno', () {
    expect(p('ricordami alle 18:30 di uscire')!.quando, DateTime(2026, 12, 6, 18, 30));
    expect(p('ricordami alle 18.30 di uscire')!.quando, DateTime(2026, 12, 6, 18, 30));
    expect(p('ricordami alle 7 e mezza di cena')!.quando, DateTime(2026, 12, 6, 19, 30));
    expect(p('ricordami alle 9 di sera di chiudere il gas')!.quando, DateTime(2026, 12, 6, 21));
    expect(p('ricordami alle 9 di sera di chiudere il gas')!.testo, 'Chiudere il gas');
    expect(p('ricordami a mezzogiorno di pranzare')!.quando, DateTime(2026, 12, 7, 12));
    expect(p('ricordami alle 8 meno un quarto di partire')!.quando, DateTime(2026, 12, 6, 19, 45));
  });

  test('ora già passata', () {
    expect(p('ricordami alle 6 di correre')!.quando, DateTime(2026, 12, 6, 18));
    expect(p('ricordami alle 14 di correre')!.quando, DateTime(2026, 12, 7, 14));
    expect(p('ricordami alle 9 di mattina di correre')!.quando, DateTime(2026, 12, 7, 9));
  });

  test('giorni', () {
    expect(p('ricordami domani alle 9 di portare il pane')!.quando, DateTime(2026, 12, 7, 9));
    expect(p('ricordami domani di portare il pane')!.quando, DateTime(2026, 12, 7, 9));
    expect(p('ricordami domani di portare il pane')!.testo, 'Portare il pane');
    expect(p('ricordami dopodomani alle 10 della dentista')!.quando, DateTime(2026, 12, 8, 10));
    expect(p('ricordami lunedì alle 10 di pagare l\'affitto')!.quando, DateTime(2026, 12, 7, 10));
    expect(p('ricordami domenica prossima alle 10 di x')!.quando, DateTime(2026, 12, 13, 10));
    expect(p('ricordami il prossimo sabato alle 10 di x')!.quando, DateTime(2026, 12, 12, 10));
    expect(p('ricordami stasera di chiamare la nonna')!.quando, DateTime(2026, 12, 6, 20));
    expect(p('ricordami il 12 dicembre alle 9 di fare gli auguri')!.quando, DateTime(2026, 12, 12, 9));
    expect(p('ricordami il 3 gennaio di rinnovare')!.quando, DateTime(2027, 1, 3, 9));
    expect(p('ricordami il 24/12 alle 20 di x')!.quando, DateTime(2026, 12, 24, 20));
  });

  test('tra quanto', () {
    expect(p('ricordami tra 20 minuti di spegnere il forno')!.quando, DateTime(2026, 12, 6, 16, 2));
    expect(p('ricordami tra 20 minuti di spegnere il forno')!.testo, 'Spegnere il forno');
    expect(p("ricordami fra un'ora di bere")!.quando, DateTime(2026, 12, 6, 16, 42));
    expect(p("ricordami tra mezz'ora di bere")!.quando, DateTime(2026, 12, 6, 16, 12));
    expect(p('ricordami tra 2 ore e mezza di bere')!.quando, DateTime(2026, 12, 6, 18, 12));
    expect(p('ricordami tra 3 giorni di bere')!.quando, DateTime(2026, 12, 9, 15, 42));
  });

  test('testo prima dell\'orario e altre forme', () {
    final r = p('Mira, ricordami di chiamare Marco alle 18, grazie')!;
    expect(r.quando, DateTime(2026, 12, 6, 18));
    expect(r.testo, 'Chiamare Marco');
    expect(p('puoi ricordarmi alle 18 che devo uscire?')!.testo, 'Devo uscire');
    expect(p('mettimi un promemoria per domani alle 8: dentista')!.testo, 'Dentista');
    expect(p('ricordami alle 18')!.testo, 'Promemoria');
  });

  test('non sono promemoria', () {
    expect(p('ricordami cosa ti ho detto ieri'), isNull);
    expect(p('ricordami chi ha vinto il 12 dicembre'), isNull);
    expect(p('ricordami di comprare il latte'), isNull); // manca quando
    expect(p('che ore sono alle 18?'), isNull);
    expect(p('mi ricordo che alle 18 ho chiamato'), isNull);
    expect(p('ricordami il 31 febbraio di x'), isNull);
  });

  test('conferma leggibile', () {
    final r = p('ricordami domani alle 9 di portare il pane')!;
    expect(r.conferma(adesso), contains('«Portare il pane» domani alle 09:00'));
    expect(RichiestaPromemoria.descriviQuando(DateTime(2026, 12, 20, 8), adesso), 'domenica 20 dicembre alle 08:00');
  });

  test('promemoria che si ripetono (15/12/2026)', () {
    // adesso = domenica 6 dicembre 2026, 15:42
    final g = p('ricordami ogni giorno alle 8 di prendere la pillola')!;
    expect(g.ripeti, 'giorno');
    expect(g.quando, DateTime(2026, 12, 7, 8));
    expect(g.testo, 'Prendere la pillola');
    expect(g.conferma(adesso), contains('ogni giorno alle 08:00'));
    final s = p('ricordami ogni lunedì alle 9 di portare fuori la spazzatura')!;
    expect(s.ripeti, 'settimana');
    expect(s.quando, DateTime(2026, 12, 7, 9));
    expect(s.testo, 'Portare fuori la spazzatura');
    expect(s.conferma(adesso), contains('ogni lunedì alle 09:00'));
    // Oggi è domenica ma l'ora è passata: la prossima domenica.
    final d = p('ricordami tutte le domeniche alle 10 di chiamare la nonna')!;
    expect(d.quando, DateTime(2026, 12, 13, 10));
    final sera = p('ricordami ogni sera di innaffiare le piante')!;
    expect(sera.quando, DateTime(2026, 12, 6, 20));
    expect(sera.testo, 'Innaffiare le piante');
    final m = p('ricordami il 5 di ogni mese alle 10 di pagare l\'affitto')!;
    expect(m.ripeti, 'mese');
    expect(m.quando, DateTime(2027, 1, 5, 10));
    expect(m.testo, 'Pagare l\'affitto');
    expect(m.conferma(adesso), contains('il 5 di ogni mese alle 10:00'));
    expect(p('ricordami ogni mese il 20 alle 9 di fare il backup')!.quando, DateTime(2026, 12, 20, 9));
    expect(p('ricordami il 31 di ogni mese di pagare'), isNull);
    expect(p('Ricordami alle 18 di chiamare Marco')!.ripeti, isNull);
  });

  test('prossima volta di un promemoria che si ripete', () {
    expect(RichiestaPromemoria.prossimaDopo(DateTime(2026, 12, 1, 8), 'giorno', adesso), DateTime(2026, 12, 7, 8));
    expect(RichiestaPromemoria.prossimaDopo(DateTime(2026, 11, 30, 9), 'settimana', adesso), DateTime(2026, 12, 7, 9));
    expect(RichiestaPromemoria.prossimaDopo(DateTime(2026, 10, 5, 10), 'mese', adesso), DateTime(2027, 1, 5, 10));
    expect(RichiestaPromemoria.prossimaDopo(DateTime(2026, 12, 1, 8), null, adesso), DateTime(2026, 12, 1, 8));
  });

  test('promemoria per riprendere il lavoro di questa chat', () {
    final r = p('ricordami domani alle 10 di riprendere questo lavoro')!;
    expect(RichiestaPromemoria.riguardaQuestaChat(r.testo), isTrue);
    expect(RichiestaPromemoria.riguardaQuestaChat('Chiamare Marco'), isFalse);
    expect(RichiestaPromemoria.riguardaQuestaChat('continuare da dove eravamo'), isTrue);
    final c = r.perChat('c1', 'Preventivo cucina');
    expect(c.testo, 'Riprendere «Preventivo cucina»');
    expect(c.payload, '2026-12-07T10:00:00.000||c1');
    expect(c.confermaConChat(adesso), contains('si riapre questa chat'));
    expect(r.payload, '2026-12-07T10:00:00.000');
    expect(p('ricordami ogni giorno alle 8 di bere')!.payload, '2026-12-07T08:00:00.000|giorno');
  });

  test('compiti programmati per Mira', () {
    final c = RichiestaPromemoria.leggiCompito('ogni mattina alle 7 dimmi le notizie sull\'Italia', adesso)!;
    expect(c.compito, isTrue);
    expect(c.ripeti, 'giorno');
    expect(c.quando, DateTime(2026, 12, 7, 7));
    expect(c.testo, 'Dimmi le notizie sull\'Italia');
    expect(c.payload, '2026-12-07T07:00:00.000|giorno||c|Dimmi le notizie sull\'Italia');
    expect(c.confermaCompito(adesso), contains('ogni giorno alle 07:00'));
    expect(RichiestaPromemoria.leggiCompito('Mira, domani alle 9 cercami un volo per Londra', adesso)!.testo, 'Cercami un volo per Londra');
    expect(RichiestaPromemoria.leggiCompito('ogni lunedì alle 9 la riunione', adesso), isNull, reason: 'non è un compito');
    expect(RichiestaPromemoria.leggiCompito('dimmi le notizie', adesso), isNull, reason: 'senza quando');
  });
}
