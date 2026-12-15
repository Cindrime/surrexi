import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('modulo', () {
    const campi = [CampoModulo('Nome', 'testo'), CampoModulo('Privacy', 'casella'), CampoModulo('Sesso', 'scelta', ['M', 'F']), CampoModulo('IBAN', 'testo')];
    expect(ModuloPdf.richiesta('compilami questo modulo'), isTrue);
    expect(ModuloPdf.domanda(campi, ['Mi chiamo Andrei'], 'compila'), contains('- Sesso (scelta: M | F)'));
    final r = ModuloPdf.leggi('{"valori":{"Nome":"Andrei","Privacy":"sì","Sesso":"X","Inventato":"1"},"mancano":["IBAN"]}', campi);
    expect(r.valori, {'Nome': 'Andrei', 'Privacy': 'true'});
    expect(r.mancano, ['IBAN', 'Sesso']);
  });
}
