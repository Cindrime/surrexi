import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 15);
  test('richieste', () {
    expect(FoglioSpese.richiesta('aggiungi questo scontrino alle spese'), isTrue);
    expect(FoglioSpese.richiesta('cosa c\'è scritto in questo scontrino?'), isFalse);
    expect(FoglioSpese.esporta('mandami il foglio spese in excel'), isTrue);
    expect(FoglioSpese.esporta('quanto ho speso?'), isFalse);
  });

  test('legge, salva, esporta', () async {
    final s = FoglioSpese.leggi(
        '```json\n{"negozio":"Esselunga","data":"2026-12-14","totale":"23,40","categoria":"Spesa","voci":[{"nome":"Pane","prezzo":2.1},{"nome":"x"}]}\n```',
        oggi)!;
    expect(s.totale, 23.4);
    expect(s.categoria, 'spesa');
    expect(s.voci.length, 1);
    expect(FoglioSpese.leggi('{"errore":"non è uno scontrino"}', oggi), isNull);
    final f = FoglioSpese(ArchivioInMemoria());
    await f.aggiungi(s);
    await f.aggiungi(Spesa('Eni', DateTime(2026, 12, 1), 50, 'benzina', const []));
    expect(f.totaleMese(oggi), 73.4);
    expect(f.conferma([s], oggi), contains('totale di dicembre 73,40 €'));
    final x = f.perExcel();
    expect((x['fogli'] as List).length, 3);
    expect(((x['fogli'] as List)[0]['righe'] as List).length, 3);
    await f.togliUltima();
    expect(f.spese.length, 1);
  });
}
