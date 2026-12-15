import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('numeri', () {
    expect(TabellaDati.numero('1.234,56 €'), 1234.56);
    expect(TabellaDati.numero('1,234.56'), 1234.56);
    expect(TabellaDati.numero('12,5'), 12.5);
    expect(TabellaDati.numero('1,234'), 1234);
    expect(TabellaDati.numero('12%'), 12);
    expect(TabellaDati.numero('abc'), isNull);
    expect(TabellaDati.numero('2026-01-05'), isNull);
    expect(TabellaDati.n(1234.5), '1.234,5');
    expect(TabellaDati.n(-1000000), '-1.000.000');
  });

  test('csv con intestazione, categorie e mesi', () {
    const csv = 'Data;Categoria;Importo\n'
        '05/01/2026;Spesa;"12,50"\n'
        '20/01/2026;Benzina;60\n'
        '03/02/2026;Spesa;30\n'
        '10/02/2026;Spesa;7,50\n';
    final t = TabellaDati.leggi(csv);
    expect(t, hasLength(1));
    expect(t.first.tipi, ['data', 'testo', 'numero']);
    final r = t.first.riepilogo();
    expect(r, contains('Righe di dati: 4'));
    expect(r, contains('Importo: somma 110, media 27,5'));
    expect(r, contains('2026-01 72,5; 2026-02 37,5'));
    expect(r, contains('Importo per Categoria (somma, media): Benzina 60 (60); Spesa 50 (16,667)'));
  });

  test('foglio excel a tabulazioni e testo che non è una tabella', () {
    final t = TabellaDati.leggi('Nome\tVoto\nAnna\t8\nLuca\t6\nSara\t9\n\nNote finali');
    expect(t.single.intestazioni, ['Nome', 'Voto']);
    expect(t.single.riepilogo(), contains('Voto: somma 23'));
    expect(TabellaDati.leggi('Caro Marco,\nti scrivo per dirti\nche domani\nnon vengo.'), isEmpty);
  });

  test('richiesta', () {
    expect(TabellaDati.richiesta('analizza questo file'), isTrue);
    expect(TabellaDati.richiesta('qual è la media delle spese?'), isTrue);
    expect(TabellaDati.richiesta('traducilo in inglese'), isFalse);
  });
}
