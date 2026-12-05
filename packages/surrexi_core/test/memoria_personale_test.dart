import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

class _Archivio extends ArchivioInMemoria {
  bool vietaVoci = false;
  @override
  String? leggi(String chiave) {
    if (vietaVoci && chiave.contains('voci-personali')) {
      fail('Lettura a memoria spenta');
    }
    return super.leggi(chiave);
  }

  @override
  Future<void> scrivi(String chiave, String valore) {
    if (vietaVoci && chiave.contains('voci-personali')) {
      fail('Scrittura a memoria spenta');
    }
    return super.scrivi(chiave, valore);
  }
}

void main() {
  test('Le domande sul registro aprono i dati locali anche se è vuoto', () {
    for (final q in ['Cosa ti ricordi?', 'Cosa ricordi di me?',
      'Ma nella memoria personale cosa ti entra?', 'Cosa ti ricordi di me?!']) {
      expect(MemoriaPersonale.richiedeElenco(q), isTrue);
    }
    expect(MemoriaPersonale.richiedeElenco('Cosa ti ricordi del progetto?'), isFalse);
  });
  test('Presentazione composta e professione espressa con «faccio»', () async {
    final archivio = ArchivioInMemoria();
    final m = MemoriaPersonale(archivio);
    await m.attivaMemoria(true);
    await m.osserva('Ciao sono luca mi piacciono i gatti e faccio il cuoco e sono il responsabile del bistro la luna');
    expect(MemoriaPersonale(archivio).voci.map((v) => v.valore),
      unorderedEquals(['luca', 'i gatti', 'cuoco', 'bistro la luna']));
    await m.osserva('Faccio il barista');
    expect(MemoriaPersonale(archivio).voci.singleWhere((v) => v.tipo == 'professione').valore, 'barista');
  });
  test('Presentazione composta: salvataggio, pertinenza, riapertura e annulla',
      () async {
    final archivio = _Archivio();
    var memoria = MemoriaPersonale(archivio);
    await memoria.attivaMemoria(true);
    const frase =
        'Ciao sono giulia mi piacciono i cane e lavoro come barman e sono il responsabile del bistro la quercia';
    final modifica = (await memoria.osserva(frase))!;
    expect(modifica.tutte.length, 4);
    memoria = MemoriaPersonale(archivio);
    expect(memoria.pertinenti('Come mi chiamo?').single.valore, 'giulia');
    expect(memoria.pertinenti('Quali animali mi piacciono?').single.valore,
        'i cani');
    expect(memoria.pertinenti('Qual è il mio lavoro?').map((v) => v.valore),
        unorderedEquals(['barman', 'bistro la quercia']));
    expect(memoria.pertinenti('Progetto Quercia?'), isEmpty);
    expect(await memoria.osserva(frase), isNull);
    await memoria.osserva('No mi chiamo Paolo');
    await memoria.annulla(modifica);
    expect(memoria.voci.single.valore, 'Paolo');
    for (final testo in [
      'Per esempio: $frase',
      'Ciao sono depresso',
      'Se lavoro come cuoco mi piacciono i gatti',
      'Mi chiamo Ada e lavoro come barista per oggi'
    ]) {
      expect(await memoria.osserva(testo), isNull);
    }
    expect(memoria.voci.single.valore, 'Paolo');
  });
  test('dichiarazioni, ambiguità, modifica esplicita, annulla e cancellazione',
      () async {
    final archivio = _Archivio()..vietaVoci = true;
    var m = MemoriaPersonale(archivio);
    expect(m.attiva, isFalse);
    expect(await m.osserva('Mi chiamo Andrei'), isNull);
    archivio.vietaVoci = false;
    await m.attivaMemoria(true);
    for (final q in [
      'Sono andato in pensione aspettando Mira',
      'Ad esempio: mi chiamo Andrei',
      'Forse sono in pensione',
      'Mio zio si chiama Flavio, non Forest',
      'Oggi sono a casa',
      'Il mio IBAN è IT001',
      'La mia password è 123',
      'Ho il diabete',
      'Progetto Quercia, codice ZQ-2',
      'Domanda: chi scrive?\nConsidera questo estratto del file\nMi chiamo Alina'
    ]) {
      expect(await m.osserva(q), isNull, reason: q);
    }
    expect(
        await m.osserva('Mi chiamo Mira',
            contesto: ['Facciamo un esempio inventato']),
        isNull);
    final nome = (await m.osserva('Mi chiamo Andrei'))!;
    await m.osserva('Sono in pensione da anni');
    await m.osserva('Ho uno zio di nome Forest');
    await m.osserva('Ho uno zio di nome Ugo');
    expect(await m.osserva('Mio zio si chiama Flavio'), isNull);
    final rettifica =
        (await m.osserva('Mio zio si chiama Flavio, non Forest'))!;
    expect(m.pertinenti('Come si chiamano i miei zii?').map((v) => v.valore),
        unorderedEquals(['Flavio', 'Ugo']));
    await m.annulla(rettifica);
    expect(m.pertinenti('Chi è Forest?').single.valore, 'Forest');
    final altro = (await m.correggi(nome.dopo.id, 'Andrea'))!;
    await m.annulla(altro);
    expect(m.pertinenti('Qual è il mio nome?').single.valore, 'Andrei');
    await m.cancella(nome.dopo.id);
    await m.annulla(nome);
    m = MemoriaPersonale(archivio);
    expect(m.pertinenti('Qual è il mio nome?'), isEmpty);
    expect(m.pertinenti('Sono in pensione?').single.testo, contains('da anni'));
    expect(m.pertinenti('Dimmi un film'), isEmpty);
    await m.attivaMemoria(false);
    archivio.vietaVoci = true;
    expect(m.voci, isEmpty);
    expect(m.pertinenti('Mio zio?'), isEmpty);
    await m.osserva('Mi chiamo Andrei');
    await m.cancella(rettifica.dopo.id);
    await m.correggi(rettifica.dopo.id, 'Franco');
    await m.annulla(rettifica);
  });
}
