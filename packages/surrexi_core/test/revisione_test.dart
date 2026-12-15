import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

const documento = 'Relazione sul turismo in Italia\n\n'
    'Nel 2023 l\'Italia ha avuto 134 milioni di arrivi turistici, secondo i dati raccolti dalle regioni.\n\n'
    'La regione più visitata è stata il Veneto, seguita da Toscana e Lombardia.\n\n'
    'Il Colosseo è stato il monumento più visitato con 12,3 milioni di ingressi.\n\n'
    'Conclusioni: il settore cresce e servono più treni regionali.';

void main() {
  test('Riconosce le richieste di verifica', () {
    expect(RevisioneConFonti.richiesta('Verifica questo documento con le fonti'), isTrue);
    expect(RevisioneConFonti.richiesta('è tutto vero quello che c\'è scritto?'), isTrue);
    expect(RevisioneConFonti.richiesta('Fai un fact-check della foto'), isTrue);
    expect(RevisioneConFonti.richiesta('Riassumi il documento'), isFalse);
    expect(RevisioneConFonti.richiesta('Traducilo in inglese'), isFalse);
  });

  test('Legge i dati da verificare, anche con testo intorno, e ne tiene al massimo 4', () {
    final d = RevisioneConFonti.leggiDati('```json\n{"dati":[{"dato":"134 milioni di arrivi nel 2023","frase":"Nel 2023 l\'Italia ha avuto 134 milioni","cerca":"arrivi turistici Italia 2023 Istat"},'
        '{"dato":"x","cerca":""},{"dato":"a","cerca":"b c"},{"dato":"a","cerca":"b c"},{"dato":"a","cerca":"b c"},{"dato":"a","cerca":"b c"}]}\n```');
    expect(d.length, 4);
    expect(d.first.cerca, 'arrivi turistici Italia 2023 Istat');
    expect(RevisioneConFonti.leggiDati('non so'), isEmpty);
    expect(RevisioneConFonti.leggiDati('{"dati":[]}'), isEmpty);
  });

  test('Trova il passo del documento da cui viene il dato', () {
    final p = RevisioneConFonti.passo(documento, 'Il Colosseo è stato il monumento più visitato con 12,3 milioni')!;
    expect(p.testo, contains('Colosseo'));
    expect(p.parte, greaterThan(3));
    expect(RevisioneConFonti.passo(documento, 'pinguini antartide ghiaccio'), isNull);
    final pag = RevisioneConFonti.paginaDocumento('turismo.pdf', 1, p);
    expect(pag['titolo'], startsWith('📎 turismo.pdf'));
    expect(RevisioneConFonti.delDocumento(pag['url'] as String), isTrue);
    expect(RevisioneConFonti.delDocumento('https://www.istat.it/x'), isFalse);
  });

  test('La domanda finale chiede conferme e rimandi per ogni dato', () {
    final q = RevisioneConFonti.domandaFinale('turismo.pdf', 'Verifica i dati',
        [(dato: '134 milioni di arrivi', frase: '', cerca: 'x'), (dato: 'Colosseo 12,3 milioni', frase: '', cerca: 'y')]);
    expect(q, startsWith('Verifica i dati'));
    expect(q, contains('1) 134 milioni di arrivi; 2) Colosseo 12,3 milioni'));
    expect(q, contains('confermano'));
    expect(q, contains('📎'));
  });

  test('Interruttore acceso di default', () {
    final a = ArchivioInMemoria();
    final m = Modello(a);
    expect(m.revisioneFonti, isTrue);
    a.scrivi(RevisioneConFonti.chiave, '0');
    expect(m.revisioneFonti, isFalse);
  });
}
