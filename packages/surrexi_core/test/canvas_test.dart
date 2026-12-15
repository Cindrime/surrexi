import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('pulisci', () {
    expect(Canvas.pulisci('Ecco il documento modificato:\n\n# Titolo\nTesto'), '# Titolo\nTesto');
    expect(Canvas.pulisci('```markdown\n# A\nb\n```'), '# A\nb');
    expect(Canvas.pulisci('«frase nuova»'), 'frase nuova');
    expect(Canvas.pulisci('Ecco come stanno le cose oggi.'), 'Ecco come stanno le cose oggi.');
  });

  test('pezzo', () {
    const d = 'Uno. Due tre. Quattro.';
    final p = Canvas.pezzo(d, 5, 13, 'più breve');
    expect(p, contains('PEZZO DA RISCRIVERE:\n«Due tre.»'));
    expect(p, contains('«…Uno. »'));
    expect(p, contains('« Quattro.…»'));
  });
}
