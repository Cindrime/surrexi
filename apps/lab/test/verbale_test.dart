import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/verbale.dart';

void main() {
  test('La trascrizione si divide in parti che entrano nel limite del gateway', () {
    final riga = 'allora per la facciata il preventivo è di quarantottomila euro e lo approviamo tutti\n';
    final testo = List.filled(400, riga).join();
    final parti = Verbale.parti(testo);
    expect(parti.length, greaterThan(1));
    for (final p in parti) {
      expect(utf8.encode(p).length, lessThanOrEqualTo(Verbale.bytePerParte));
      expect(utf8.encode(Verbale.richiestaParte(p, 0, parti.length)).length, lessThan(12000));
    }
    expect(parti.join('\n').replaceAll(RegExp(r'\s+'), ' '), testo.trim().replaceAll(RegExp(r'\s+'), ' '));
    // una riga lunghissima senza a capo si taglia tra le parole
    expect(Verbale.parti(List.filled(3000, 'parola').join(' ')).every((p) => utf8.encode(p).length <= Verbale.bytePerParte), isTrue);
    expect(Verbale.parti('  '), isEmpty);
  });

  test('Riunione breve: una sola richiesta con le sezioni del verbale', () {
    final r = Verbale.richiestaParte('decidiamo di rinviare l\'ascensore', 0, 1);
    expect(r, contains('## Decisioni'));
    expect(r, contains('## Cose da fare'));
  });

  test('Gli appunti uniti restano nel limite', () {
    final appunti = Verbale.accorcia(List.filled(5, 'è ' * 4000));
    expect(utf8.encode(Verbale.richiestaUnione(appunti)).length, lessThan(12000));
    expect(Verbale.durata(const Duration(minutes: 23, seconds: 5)), '23 min');
  });
}
