import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('traduci', () {
    expect(TraduciDocumento.richiesta('traduci tutto in inglese'), 'inglese');
    expect(TraduciDocumento.richiesta('Traducimi il documento in Spagnolo per favore'), 'spagnolo');
    expect(TraduciDocumento.richiesta('traducilo in tedesco'), 'tedesco');
    expect(TraduciDocumento.richiesta('traduci in klingon'), isNull);
    final b = TraduciDocumento.blocchi(List.generate(10, (i) => 'Paragrafo $i ${'x' * 900}').join('\n\n'));
    expect(b.length, 4);
    expect(b.every((x) => x.length <= TraduciDocumento.caratteriBlocco + 10), isTrue);
    expect(TraduciDocumento.blocchi('${'Frase lunga. ' * 600}').length, greaterThan(1));
    expect(TraduciDocumento.nomeFile('contratto.pdf', 'inglese'), 'contratto (inglese)');
  });

  test('ascolta', () {
    expect(AscoltaDocumento.richiesta('leggimelo'), isTrue);
    expect(AscoltaDocumento.richiesta('leggi ad alta voce il capitolo'), isTrue);
    expect(AscoltaDocumento.richiesta('voglio ascoltare il pdf'), isTrue);
    expect(AscoltaDocumento.richiesta('leggi e riassumi'), isFalse);
    expect(AscoltaDocumento.perVoce('Una pa-\nrola\n12\nfine'), 'Una parola\n\nfine');
    expect(AscoltaDocumento.minuti('a ' * 300), 2);
  });
}
