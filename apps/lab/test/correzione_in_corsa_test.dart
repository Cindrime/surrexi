import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/strumenti_mira.dart';
import 'package:surrexi_core/surrexi_core.dart';

void main() {
  test('correzione in corsa: accesa di default, si spegne', () async {
    final a = ArchivioInMemoria();
    expect(CorrezioneInCorsa.attiva(a), isTrue);
    await a.scrivi(CorrezioneInCorsa.kAttiva, '0');
    expect(CorrezioneInCorsa.attiva(a), isFalse);
    await a.scrivi(CorrezioneInCorsa.kAttiva, '1');
    expect(CorrezioneInCorsa.attiva(a), isTrue);
  });

  test('il testo per Mira ha correzione, domanda e inizio della risposta fermata', () {
    final t = CorrezioneInCorsa.perModello('Che tempo fa a Roma?', 'A Roma oggi', 'intendevo Milano, non Roma');
    expect(t, startsWith('Ti ho interrotta mentre rispondevi per correggerti: intendevo Milano, non Roma'));
    expect(t, contains('La domanda era: «Che tempo fa a Roma?»'));
    expect(t, contains('Avevi iniziato così (risposta fermata): «A Roma oggi»'));
    expect(t, contains('Rifai la risposta da capo'));
  });

  test('senza risposta iniziata e con risposta lunghissima', () {
    final vuota = CorrezioneInCorsa.perModello('Domanda', '   ', 'più breve');
    expect(vuota, isNot(contains('Avevi iniziato')));
    final lunga = CorrezioneInCorsa.perModello('Domanda', 'x' * 5000 + 'FINE', 'più breve');
    expect(lunga, contains('…'));
    expect(lunga, contains('FINE'));
    expect(lunga.length, lessThan(2200));
  });
}
