import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/condividi.dart';

void main() {
  test('widget e Siri: surrexi://mira/<azione>', () async {
    expect(ComandiMira.leggi(Uri.parse('surrexi://mira/voce'))?.azione, 'voce');
    expect(ComandiMira.leggi(Uri.parse('surrexi://mira/foto'))?.azione, 'foto');
    expect(ComandiMira.leggi(Uri.parse('surrexi://mira'))?.azione, 'nuova');
    final c = ComandiMira.leggi(Uri.parse('surrexi://mira/chiedi?d=${Uri.encodeQueryComponent('Che tempo fa a Roma?')}'));
    expect(c?.azione, 'chiedi');
    expect(c?.testo, 'Che tempo fa a Roma?');
    expect(c?.vuota, isFalse);
    expect(ComandiMira.leggi(Uri.parse('surrexi://mira/chiedi'))?.azione, 'nuova');
    expect(ComandiMira.leggi(Uri.parse('surrexi://mira/cancella')), isNull);
    expect(ComandiMira.leggi(Uri.parse('surrexi://condividi?testo=ciao')), isNull);
    expect((await RicevitoreCondivisioni.leggi(Uri.parse('surrexi://mira/voce')))?.azione, 'voce');
  });
}
