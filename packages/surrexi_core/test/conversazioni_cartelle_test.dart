import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  Conversazione conv(String id, int quando, {bool fissata = false, String cartella = ''}) =>
      Conversazione(id, 'Chat $id', quando, quando, [const MessaggioSalvato(true, 'ciao')], fissata: fissata, cartella: cartella);

  test('Le chat fissate restano in cima e le cartelle filtrano l\'elenco', () async {
    final c = Conversazioni(ArchivioInMemoria());
    await c.salva(conv('a', 1, cartella: 'Lavoro'));
    await c.salva(conv('b', 3));
    await c.salva(conv('c', 2, fissata: true, cartella: 'Viaggi'));
    expect(c.elenco().map((x) => x.id), ['c', 'b', 'a']);
    expect(c.cartelle, ['Lavoro', 'Viaggi']);
    expect(c.elenco(cartella: 'Lavoro').map((x) => x.id), ['a']);
    // si conservano salvando e rileggendo
    final letta = c.leggi('c')!;
    expect(letta.fissata, isTrue);
    expect(letta.cartella, 'Viaggi');
    letta
      ..fissata = false
      ..cartella = '';
    await c.salva(letta);
    expect(c.elenco().map((x) => x.id), ['b', 'c', 'a']);
    expect(c.cartelle, ['Lavoro']);
  });

  test('Oltre il massimo si cancellano le più vecchie, mai le fissate', () async {
    final c = Conversazioni(ArchivioInMemoria());
    await c.salva(conv('fissa', 0, fissata: true));
    for (var i = 1; i <= Conversazioni.massimo; i++) {
      await c.salva(conv('n$i', i));
    }
    expect(c.numero, Conversazioni.massimo);
    expect(c.leggi('fissa'), isNotNull);
    expect(c.leggi('n1'), isNull);
  });

  test('Nome della cartella: una riga, al massimo 30 caratteri', () {
    expect(Conversazioni.nomeCartella('  Lavoro\n  e studio '), 'Lavoro e studio');
    expect(Conversazioni.nomeCartella('x' * 50).length, 30);
    expect(Conversazioni.nomeCartella(42), '');
  });
}
