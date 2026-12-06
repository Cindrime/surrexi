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
}
