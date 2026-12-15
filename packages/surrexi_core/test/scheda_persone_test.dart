import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('scheda persone', () {
    final l = SchedaPersone.leggi(
        'Ecco: {"persone":[{"nome":"Sara","relazione":"figlia","storia":"Ha 8 anni.","ids":["a","zzz"]},{"nome":"X","ids":["nope"]}]}',
        {'a', 'b'});
    expect(l.single.nome, 'Sara');
    expect(l.single.ids, ['a']);
    expect(SchedaPersone.daCache(SchedaPersone.inCache(l)).single.storia, 'Ha 8 anni.');
    expect(SchedaPersone.leggi('boh', {'a'}), isEmpty);
  });

  test('contraddizione gentile', () {
    const prima = VocePersonale('1', 'citta', 'Roma', 1);
    const dopo = VocePersonale('1', 'citta', 'Milano', 2);
    expect(MemoriaPersonale.notaContraddizione(const ModificaPersonale(prima, dopo, 2)),
        contains('prima mi avevi detto «Vivo a Roma», adesso ricordo «Vivo a Milano»'));
    expect(MemoriaPersonale.notaContraddizione(const ModificaPersonale(null, dopo, 2)), isNull);
    expect(MemoriaPersonale.notaContraddizione(const ModificaPersonale(null, dopo, 2, [], true)), contains('l’ho tolto'));
  });
}
