import 'dart:io';
import 'dart:typed_data';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:surrexi_core/src/nota_contesto.dart';
import 'package:test/test.dart';

/// Vettori finti: ogni "argomento" è una direzione. Le parole dello stesso gruppo
/// (sinonimi) cadono sulla stessa direzione, come farebbe bge-m3 sul pod.
const _gruppi = {
  'viaggio': ['viaggio', 'vacanze', 'tokyo', 'giappone'],
  'cane': ['cane', 'cucciolo', 'labrador'],
  'tesi': ['tesi', 'laurea', 'relatore'],
};

Int8List _vettore(String t) {
  final v = List<double>.filled(8, 0);
  final s = t.toLowerCase();
  var i = 0;
  for (final g in _gruppi.values) {
    for (final p in g) {
      if (s.contains(p)) v[i] += 1;
    }
    i++;
  }
  v[7] = 0.2; // un po' di rumore comune
  final n = v.fold<double>(0, (a, x) => a + x * x);
  return Int8List.fromList([for (final x in v) (x / (n == 0 ? 1 : sqrtD(n)) * 127).round()]);
}

double sqrtD(double x) {
  var r = x;
  for (var i = 0; i < 30; i++) {
    r = (r + x / r) / 2;
  }
  return r;
}

Conversazione _chat(String id, String titolo, List<String> testi) => Conversazione(
    id, titolo, 1764000000000, 1764000000000,
    [for (var i = 0; i < testi.length; i++) MessaggioSalvato(i.isEven, testi[i])],
    personalita: 'surrexi2');

void main() {
  late Directory dir;
  late MemoriaSignificato m;
  var chiamate = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('significato');
    chiamate = 0;
    m = MemoriaSignificato(File('${dir.path}/s.sqlite'), ArchivioInMemoria(), (testi) async {
      chiamate++;
      return [for (final t in testi) _vettore(t)];
    });
  });
  tearDown(() {
    m.chiudi();
    dir.deleteSync(recursive: true);
  });

  test('ritrova una chat passata con parole diverse e non quella aperta', () async {
    await m.indicizza(_chat('a', 'Ferie', ['Organizzo le vacanze a Tokyo ad aprile', 'Ottima idea, ecco un itinerario.']));
    await m.indicizza(_chat('b', 'Cane', ['Ho preso un labrador', 'Che bello!']));
    final r = await m.cerca('Ti ricordi del mio viaggio in Giappone?', chatAperta: 'b');
    expect(r.chat, hasLength(1));
    expect(r.chat.single.testo, contains('Tokyo'));
    expect(r.chat.single.testo, contains('«Ferie»'));
    final aperta = await m.cerca('Come sta il mio cucciolo?', chatAperta: 'b');
    expect(aperta.chat, isEmpty);
  });

  test('indicizza solo le coppie nuove e rifà l’indice se la chat cambia', () async {
    final c = _chat('a', 'Tesi', ['La mia tesi è sul relatore Rossi', 'Bene.']);
    await m.indicizza(c);
    await m.indicizza(c);
    expect(chiamate, 1);
    c.messaggi.addAll([const MessaggioSalvato(true, 'Laurea a marzo'), const MessaggioSalvato(false, 'Ok.')]);
    await m.indicizza(c);
    expect(m.numero, 2);
    c.messaggi[1] = const MessaggioSalvato(false, 'Risposta rigenerata.');
    await m.indicizza(c);
    expect(m.numero, 2);
    expect((await m.cerca('relatore della tesi')).chat.first.testo, contains('rigenerata'));
  });

  test('le chat cancellate e la memoria spenta non lasciano ricordi', () async {
    await m.indicizza(_chat('a', 'Ferie', ['Vacanze a Tokyo', 'Bene.']));
    m.eliminaChat('a');
    expect((await m.cerca('viaggio in Giappone')).chat, isEmpty);
    await m.indicizza(_chat('a', 'Ferie', ['Vacanze a Tokyo', 'Bene.']));
    expect(m.numero, 0, reason: 'un id cancellato non torna');
    await m.impostaAttiva(false);
    await m.indicizza(_chat('c', 'Ferie', ['Vacanze a Tokyo', 'Bene.']));
    expect(m.numero, 0);
  });

  test('voci personali: entrano, escono e si ritrovano per significato', () async {
    await m.sincronizzaVoci(['Ha un labrador di nome Rex', 'Studia per la laurea']);
    var r = await m.cerca('come si chiama il mio cucciolo?');
    expect(r.voci.map((v) => v.testo), ['Ha un labrador di nome Rex']);
    await m.sincronizzaVoci(['Studia per la laurea']);
    r = await m.cerca('come si chiama il mio cucciolo?');
    expect(r.voci, isEmpty);
    r = await m.cerca('come si chiama il mio cucciolo?', conVoci: false);
    expect(r.voci, isEmpty);
  });

  test('i ricordi vanno nel contesto come dati, dopo gli scambi recenti', () {
    final c = _chat('x', 'Oggi', ['Ciao', 'Ciao!']);
    final storia = NotaContesto.prepara(c, [const Turno(true, 'E il viaggio?')],
        ricordi: ['[1 dic 2026, chat «Ferie»] Tu: vacanze a Tokyo — Mira: ok']);
    expect(storia.first.testo, contains('ricordi_chat_passate'));
    expect(storia.first.testo, contains('Tokyo'));
    expect(storia.last.testo, 'E il viaggio?', reason: 'la domanda per la ricerca web resta pulita');
    final lungo = 'x' * 11000;
    final stretta = NotaContesto.prepara(_chat('y', 'Lunga', ['Domanda', 'Risposta']), [Turno(true, lungo)],
        ricordi: ['[1 dic 2026] ${'y' * 3000}']);
    expect(stretta.any((t) => t.testo.contains('ricordi_chat_passate')), isFalse);
    expect(stretta.any((t) => t.testo == 'Domanda'), isTrue);
  });
}
