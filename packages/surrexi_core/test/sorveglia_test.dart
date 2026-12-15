import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('prezzo', () {
    final p = SorvegliaPagina.leggi('Avvisami quando il prezzo di https://negozio.it/tv scende sotto 1.299,00 €')!;
    expect(p.modo, 'prezzo');
    expect(p.url, 'https://negozio.it/tv');
    expect(p.soglia, 1299);
    expect(SorvegliaPagina.leggi('dimmi quando https://a.it/x costa meno di 59,90 euro.')!.soglia, 59.9);
  });

  test('parola e cambiamenti', () {
    final w = SorvegliaPagina.leggi('Avvisami quando su https://a.it/biglietti compare "disponibile"')!;
    expect(w.modo, 'parola');
    expect(w.parola, 'disponibile');
    final c = SorvegliaPagina.leggi('tienimi d’occhio https://comune.it/bandi, avvisami se cambia')!;
    expect(c.modo, 'cambia');
    expect(c.url, 'https://comune.it/bandi');
  });

  test('non è una richiesta di sorveglianza', () {
    expect(SorvegliaPagina.leggi('riassumi https://a.it/articolo'), isNull);
    expect(SorvegliaPagina.leggi('avvisami quando cambia il tempo'), isNull);
    expect(SorvegliaPagina.leggi('dimmi cosa c’è su https://a.it'), isNull);
  });

  test('conferma', () {
    final p = SorvegliaPagina('https://a.it', 'prezzo', soglia: 50);
    expect(p.conferma('TV', {'valore': 79.9}), contains('79,90 €'));
    expect(SorvegliaPagina.descrivi({'modo': 'parola', 'parola': 'x'}), contains('«x»'));
  });
}
