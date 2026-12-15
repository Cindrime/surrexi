import 'dart:typed_data';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('Legge un esito positivo e uno con difetti', () {
    final ok = ControlloProdotti.leggi('{"ok":true,"mancano":[]}')!;
    expect(ok.ok, isTrue);
    final no = ControlloProdotti.leggi('```json\n{"ok":false,"mancano":["manca la neve","cane assente"]}\n```')!;
    expect(no.ok, isFalse);
    expect(no.problemi, ['manca la neve', 'cane assente']);
  });

  test('ok:true con difetti elencati non è un via libera', () {
    final e = ControlloProdotti.leggi('Ecco: {"ok":true,"mancano":["tabella storta"]}')!;
    expect(e.ok, isFalse);
  });

  test('Risposte illeggibili non contano come controllo riuscito', () {
    expect(ControlloProdotti.leggi('Sì, va tutto bene'), isNull);
    expect(ControlloProdotti.leggi('{"ok":"forse"}'), isNull);
    expect(ControlloProdotti.leggi('{rotto'), isNull);
  });

  test('Le domande contengono richiesta e descrizione e trattano il testo come dato', () {
    final d = ControlloProdotti.domandaImmagine('un faro mentre nevica', 'lighthouse at night');
    expect(d, contains('un faro mentre nevica'));
    expect(d, contains('neve'));
    expect(d, contains('dato'));
    expect(ControlloProdotti.domandaTesto('un preventivo', 'a | b', tipo: 'file Word'), contains('a | b'));
  });

  test('Correzione e dichiarazione', () {
    expect(ControlloProdotti.correzioneImmagine(['manca la neve']), contains('manca la neve'));
    expect(ControlloProdotti.dichiara(['manca la neve'], immagine: true), startsWith('Attenzione: nell\'immagine'));
  });

  test('Interruttore acceso di default', () {
    final archivio = ArchivioInMemoria();
    final modello = Modello(archivio);
    expect(modello.controllaProdotti, isTrue);
    archivio.scrivi(Modello.kControllaProdotti, '0');
    expect(modello.controllaProdotti, isFalse);
  });

  test('Legge cosa ha guardato il modello e lo dice', () {
    final e = ControlloProdotti.leggi('{"ok":true,"mancano":[],"visti":["tre gatti","neve sullo sfondo"]}')!;
    expect(e.visti, ['tre gatti', 'neve sullo sfondo']);
    expect(ControlloProdotti.notaImmagineOk(e), contains('tre gatti, neve sullo sfondo'));
    expect(ControlloProdotti.notaImmagineOk(ControlloProdotti.leggi('{"ok":true,"mancano":[]}')!), contains('soggetti'));
  });

  test('Fonti: toglie i rimandi a pagine non aperte e controlla i numeri nel passo', () {
    final e = ControlloFonti.controlla(
        'Roma ha 2.755.309 abitanti [1]. La superficie è 1.287 km² [2]. Il sindaco è stato eletto nel 2021 [7].',
        ['Al 2023 la popolazione era di 2755309 residenti', 'Superficie: 1 285 km²']);
    expect(e.citate, [1, 2]);
    expect(e.tolte, [7]);
    expect(e.testo, isNot(contains('[7]')));
    expect(e.testo, endsWith('nel 2021.'));
    expect(e.daVerificare, ['1.287 [2]']);
    expect(e.nota, contains('ho tolto un rimando'));
    expect(e.nota, contains('1.287 [2]'));
  });

  test('Fonti: senza rimandi nessuna nota, con numeri giusti lo dice', () {
    expect(ControlloFonti.controlla('Ciao, nessuna fonte.', ['x']).nota, isNull);
    final ok = ControlloFonti.controlla('Costa 12,50 euro [1].', ['Prezzo: 12,50 €']);
    expect(ok.daVerificare, isEmpty);
    expect(ok.nota, contains('compaiono nei passi'));
  });

  test('Video: legge durata e dimensioni di un MP4, rifiuta un file rotto', () {
    Uint8List scatola(String tipo, List<int> corpo) {
      final b = BytesBuilder()
        ..add((ByteData(4)..setUint32(0, corpo.length + 8)).buffer.asUint8List())
        ..add(tipo.codeUnits)
        ..add(corpo);
      return b.toBytes();
    }

    final mvhd = Uint8List(100);
    ByteData.sublistView(mvhd)
      ..setUint32(12, 1000)
      ..setUint32(16, 5040);
    final tkhd = Uint8List(84);
    ByteData.sublistView(tkhd)
      ..setUint32(76, 832 << 16)
      ..setUint32(80, 480 << 16);
    final mp4 = Uint8List.fromList([
      ...scatola('ftyp', 'isom'.codeUnits),
      ...scatola('moov', [...scatola('mvhd', mvhd), ...scatola('trak', scatola('tkhd', tkhd))]),
    ]);
    final v = ControlloVideo.leggi(mp4)!;
    expect(v.secondi, closeTo(5.04, 0.001));
    expect(v.larghezza, 832);
    expect(v.altezza, 480);
    expect(ControlloVideo.nota(mp4), contains('dura 5,0 s, 832×480'));
    expect(ControlloVideo.leggi(Uint8List.fromList(List.filled(40, 7))), isNull);
    expect(ControlloVideo.nota(Uint8List(3)), startsWith('Attenzione'));
  });
}
