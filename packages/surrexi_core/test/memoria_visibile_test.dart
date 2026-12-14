import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Cancella tutta la memoria personale in un colpo', () async {
    final archivio = ArchivioInMemoria();
    final m = MemoriaPersonale(archivio);
    await m.attivaMemoria(true);
    await m.osserva('Ciao sono luca e faccio il cuoco');
    expect(m.voci, isNotEmpty);
    await m.cancellaTutte();
    expect(MemoriaPersonale(archivio).voci, isEmpty);
  });

  test('I ricordi usati restano salvati con il messaggio', () {
    const m = MessaggioSalvato(false, 'Ciao', ricordi: ['Ricordo: gatti', 'Nota: viaggio']);
    final letto = MessaggioSalvato.daJson(m.toJson());
    expect(letto.ricordi, ['Ricordo: gatti', 'Nota: viaggio']);
    expect(const MessaggioSalvato(false, 'x').toJson().containsKey('ru'), isFalse);
  });

  test('Dichiarare i ricordi è acceso di default e si spegne', () {
    final archivio = ArchivioInMemoria();
    final modello = Modello(archivio);
    expect(modello.dichiaraRicordi, isTrue);
    archivio.scrivi(Modello.kDichiaraRicordi, '0');
    expect(modello.dichiaraRicordi, isFalse);
  });
}
