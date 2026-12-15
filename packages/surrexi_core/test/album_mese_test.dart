import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  final oggi = DateTime(2026, 12, 15);
  test('album', () {
    expect(AlbumMese.richiesta('fammi l\'album del mese', oggi), DateTime(2026, 12));
    expect(AlbumMese.richiesta('riassunto di novembre', oggi), DateTime(2026, 11));
    expect(AlbumMese.richiesta('album del mese scorso', oggi), DateTime(2026, 11));
    expect(AlbumMese.richiesta('che mese è?', oggi), isNull);
    final c = Conversazione('1', 'Viaggio', DateTime(2026, 12, 3).millisecondsSinceEpoch, DateTime(2026, 12, 3).millisecondsSinceEpoch, [
      MessaggioSalvato(true, 'Voglio andare a Lisbona'),
      MessaggioSalvato(false, 'Ecco', fonti: [FonteWeb('Visit Lisboa', 'https://visitlisboa.com')]),
    ]);
    final d = AlbumMese.domanda('album', DateTime(2026, 12), [c]);
    expect(d, contains('- 3/12 «Viaggio» (2 messaggi): Voglio andare a Lisbona'));
    expect(d, contains('[Visit Lisboa](https://visitlisboa.com)'));
    expect(AlbumMese.domanda('album', DateTime(2026, 11), [c]), contains('non ci sono chat'));
  });
}
