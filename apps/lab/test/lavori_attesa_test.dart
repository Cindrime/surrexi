import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:surrexi/servizi/lavori_attesa.dart';

void main() {
  test('i lavori in coda restano salvati, si tolgono e i vecchi scadono', () async {
    final archivio = ArchivioInMemoria();
    final ora = DateTime.now().millisecondsSinceEpoch;
    await LavoriInAttesa.aggiungi(archivio, LavoroInAttesa('video', '0123456789ab', 'un faro', 'c1', ora));
    await LavoriInAttesa.aggiungi(archivio, LavoroInAttesa('immagine', 'ba9876543210', 'un gatto', 'c2', ora));
    await LavoriInAttesa.aggiungi(archivio,
        LavoroInAttesa('video', 'aaaaaaaaaaaa', 'vecchio', 'c3', ora - const Duration(hours: 7).inMilliseconds));
    expect(LavoriInAttesa.elenco(archivio).map((l) => l.lavoro), ['0123456789ab', 'ba9876543210']);
    await LavoriInAttesa.togli(archivio, '0123456789ab');
    final rimasti = LavoriInAttesa.elenco(archivio);
    expect(rimasti.single.tipo, 'immagine');
    expect(rimasti.single.conversazione, 'c2');
  });

  test('un numero di lavoro non valido non entra', () {
    expect(LavoroInAttesa.daJson({'tipo': 'video', 'lavoro': '../x', 'domanda': 'a', 'conversazione': 'c', 'creato': 1}), isNull);
  });
}
