import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('salva, rilegge e prepara la domanda', () async {
    final a = ArchivioInMemoria();
    final p = Progetto('Casa');
    p.istruzioni = 'Rispondi sempre con una lista di cose da fare.';
    expect(p.aggiungi('preventivo.txt', 'Preventivo cucina: 4.500 euro, consegna a marzo.\nMontaggio incluso.'), isNull);
    await p.salva(a);
    final r = Progetto.leggi(a, 'casa');
    expect(r.istruzioni, p.istruzioni);
    expect(r.documenti.single.nome, 'preventivo.txt');
    final d = r.perDomanda('quanto costa la cucina?');
    expect(d, startsWith('[Progetto «casa». Istruzioni fisse'));
    expect(d, contains('4.500 euro'));
    expect(r.perDomanda('ciao', conDocumenti: false), isNot(contains('4.500')));
  });

  test('vuoto e limiti', () async {
    final p = Progetto('X');
    expect(p.perDomanda('q'), '');
    for (var i = 0; i < 5; i++) {
      expect(p.aggiungi('f$i.txt', 'testo $i'), isNull);
    }
    expect(p.aggiungi('altro.txt', 'testo'), isNotNull);
    expect(p.aggiungi('f1.txt', 'nuovo'), isNull, reason: 'stesso nome: sostituisce');
    expect(p.aggiungi('vuoto.txt', '  '), isNotNull);
  });
}
