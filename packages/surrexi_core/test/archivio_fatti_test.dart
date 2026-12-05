import 'dart:async';
import 'dart:io';
import 'package:surrexi_core/src/archivio_fatti.dart';
import 'package:surrexi_core/src/conversazioni.dart';
import 'package:surrexi_core/src/modello.dart';
import 'package:surrexi_core/src/nota_contesto.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late ArchivioFatti db;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mira-fatti');
    db = ArchivioFatti(File('${dir.path}/locale.sqlite'), quota: 262144);
  });
  tearDown(() {
    db.chiudi();
    dir.deleteSync(recursive: true);
  });

  test('Selezione da citazioni, riapertura, isolamento e cancellazione in volo',
      () async {
    const fatto = 'Per le consegne resta aperto soltanto il cancello verde.';
    final c = Conversazione('A', '', 0, 0, [], personalita: 'surrexi2');
    void coppia(String d) => c.messaggi.addAll([
          MessaggioSalvato(true, d),
          const MessaggioSalvato(false, 'Risposta inventata: cancello blu')
        ]);
    coppia(fatto);
    for (var i = 1; i < 100; i++) {
      coppia('Parliamo del film $i?');
    }
    const domanda = [
      Turno(true, 'Quale cancello resta aperto per le consegne?')
    ];
    NotaContesto.prepara(c, domanda, archivio: db);
    await NotaContesto.valutaNuovi(c, db, (nuove, vecchie) async {
      expect(nuove, contains(fatto));
      expect(nuove.join(), isNot(contains('blu')));
      return [
        {'n': nuove.indexOf(fatto), 'conserva': true, 'sostituisce': []}
      ];
    });
    db.chiudi();
    final riaperta = Conversazione.daJson(c.toJson());
    expect(NotaContesto.prepara(riaperta, domanda, archivio: db).first.testo,
        contains(fatto));
    expect(
        NotaContesto.prepara(
            Conversazione('B', '', 0, 0, [], personalita: 'surrexi2'), domanda,
            archivio: db),
        hasLength(1));
    expect(db.valutato('A'), 16);
    c.messaggi[16] = const MessaggioSalvato(
        true, 'Per le consegne dovremo invece usare la porta viola.');
    final attesa = Completer<List<dynamic>>();
    final inVolo = NotaContesto.valutaNuovi(c, db, (_, __) => attesa.future);
    db.elimina('A');
    attesa.complete([
      {'n': 0, 'conserva': true, 'sostituisce': []}
    ]);
    await inVolo;
    expect(db.cursore('A'), isNull);
    expect(db.cerca('A', {'consegne'}), isEmpty);
  });

  test('Alla quota libera spazio per nuovi fatti e conserva il cursore', () {
    db.aggiorna('A', 2000, () {
      for (var i = 0; i < 2000; i++) {
        db.salva(
            'A', 'k$i', 'Fatto numero $i: ${'x' * 170}', false, {'parola$i'});
      }
    });
    expect(db.file.lengthSync(), lessThanOrEqualTo(db.quota));
    expect(db.cerca('A', {'parola0'}).any((r) => r['chiave'] == 'k0'), isFalse);
    expect(db.cerca('A', {'parola1999'}).any((r) => r['chiave'] == 'k1999'),
        isTrue);
    expect(db.cursore('A'), 2000);
  });

  test('Profilo semantico, nome nuovo, fonte letterale, riapertura e Annulla',
      () async {
    final a = ArchivioInMemoria(), m = MemoriaPersonale(a);
    await m.attivaMemoria(true);
    const frase =
        'In laboratorio mi chiamano Elvira, preferisco risposte per punti.';
    expect(await m.osserva(frase), isNull);
    final modifica = await m.osservaConMira(
        frase,
        (_) async => [
              {'tipo': 'nome', 'valore': 'Elvira'},
              {'tipo': 'stile', 'valore': 'per punti'},
              {'tipo': 'professione', 'valore': 'barista'}
            ],
        () => true,
        contesto: []);
    final riaperta = MemoriaPersonale(a);
    expect(riaperta.pertinenti('Come mi chiamo?').single.valore, 'Elvira');
    expect(riaperta.voci, hasLength(2));
    await riaperta.annulla(modifica!);
    expect(riaperta.voci, isEmpty);
    await m.attivaMemoria(false);
    expect(
        await m.osservaConMira(
            frase, (_) async => fail('profilo spento'), () => true,
            contesto: []),
        isNull);
  });
}
