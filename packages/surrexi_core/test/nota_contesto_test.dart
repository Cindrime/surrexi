import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

import 'foto/foto_di_prova.dart';

class _Chat {
  late final Surrexi motore;
  final richieste = <Map<String, dynamic>>[];
  final Archivio archivio;
  Future<void> Function()? attendiRisposta;
  _Chat(this.archivio) {
    final client = MockClient((req) async {
      expect(req.url.path, '/api/surrexi/chat-qwen4');
      expect(req.headers, isNot(contains('x-surrexi-nome')));
      final dati = jsonDecode(req.body) as Map<String, dynamic>;
      richieste.add(dati);
      await attendiRisposta?.call();
      const intestazioni = {'x-surrexi-personalita': 'surrexi2'};
      if (dati['stream'] == true) {
        return http.Response(
            'data: {"choices":[{"delta":{"content":"Forse siamo in 99"}}]}\n\ndata: [DONE]\n\n',
            200,
            headers: {...intestazioni, 'content-type': 'text/event-stream'});
      }
      return http.Response(
          '{"choices":[{"message":{"content":"Forse siamo in 99"}}]}', 200,
          headers: intestazioni);
    });
    final srv = Server(base: 'http://localhost', client: client);
    motore = Surrexi(
        memoria: Memoria(archivio),
        modello: Modello(archivio, client: client, serverBase: srv.base),
        contenuti: Contenuti(Directory.systemTemp, archivio, srv),
        feedback: CodaFeedback(Directory.systemTemp, archivio, srv),
        archivio: archivio)
      ..personalita = 'surrexi2';
  }
  Future<void> turno(Conversazione c, String testo,
      {bool stream = false}) async {
    final pezzi = <String>[];
    final r = await motore.rispondi(testo,
        conversazione: c, onPezzo: stream ? pezzi.add : null);
    expect(r.fonte, Fonte.modello);
    if (stream) expect(pezzi.last, r.testo);
    c.messaggi.addAll(
        [MessaggioSalvato(true, testo), MessaggioSalvato(false, r.testo)]);
    await motore.conversazioni.salva(c);
  }

  String get nota => (richieste.last['messages'] as List)
      .where((m) =>
          m['role'] == 'user' &&
          m['content'] is String &&
          m['content'].startsWith('Dati storici'))
      .map((m) => m['content'])
      .join();
}

Conversazione chat(String id) =>
    Conversazione(id, 'Test', 0, 0, [], personalita: 'surrexi2');

class _NotaIlleggibile extends Conversazione {
  _NotaIlleggibile()
      : super('guasta', 'Test', 0, 0, [], personalita: 'surrexi2');
  @override
  Never get nota => throw const FormatException('Nota illeggibile');
}

void main() {
  test(
      '300 scambi: richiamo selettivo locale, rettifica e revoca dopo riapertura',
      () async {
    final archivio = ArchivioInMemoria();
    var app = _Chat(archivio);
    var c = chat('lunga');
    for (var i = 0; i < 300; i++) {
      final domanda = switch (i) {
        0 => 'Scadenza venerdì',
        1 => 'Codice AMBRA-111',
        10 => 'Correzione: codice AMBRA-222',
        _ when i < 94 =>
          "Il comparto $i è destinato alle operazioni di manutenzione del reparto numero $i",
        _ => 'Parliamo del viaggio numero $i?',
      };
      await app.turno(c, domanda);
    }
    app = _Chat(archivio);
    c = app.motore.conversazioni.leggi('lunga')!;
    expect((c.nota.toJson()['citazioni'] as List).length, greaterThan(32));
    await app.turno(c, 'Qual era la scadenza e quale codice avevamo scelto?');
    expect(app.nota, contains('Scadenza venerdì'));
    expect(app.nota, contains('AMBRA-222'));
    expect(app.nota, isNot(contains('AMBRA-111')));
    expect(utf8.encode(app.nota).length, lessThanOrEqualTo(2048));
    await app.turno(c, 'Dimentica il codice');
    expect(app.nota, isNot(contains('AMBRA')));
    for (var i = 0; i < 10; i++) {
      await app.turno(c, 'Cambiamo discorso $i?');
    }
    app = _Chat(archivio);
    c = app.motore.conversazioni.leggi('lunga')!;
    await app.turno(c, 'Qual era il codice?');
    expect(app.nota, isNot(contains('AMBRA')));
    expect(c.nota.toJson()['citazioni'].toString(), isNot(contains('AMBRA')));
  });

  test('cancellazione mentre una richiesta con aggiornamento è in volo',
      () async {
    final app = _Chat(ArchivioInMemoria());
    final c = chat('elimina');
    for (var i = 0; i < 9; i++) {
      await app.turno(c, i == 0 ? 'Codice ZQ-2' : 'Ciao $i');
    }
    final pronta = Completer<void>(), continua = Completer<void>();
    app.attendiRisposta = () {
      pronta.complete();
      return continua.future;
    };
    final richiesta = app.turno(c, 'Dimmi il codice');
    await pronta.future;
    expect(c.nota.finoA, 2);
    await app.motore.conversazioni.elimina(c.id);
    continua.complete();
    await richiesta;
    expect(app.motore.conversazioni.leggi(c.id), isNull);
    expect(app.motore.conversazioni.elenco(), isEmpty);
  });
  test(
      '100 scambi, correzione immediata, riapertura, controllo negativo e foto',
      () async {
    final archivio = ArchivioInMemoria();
    var app = _Chat(archivio);
    var c = chat('quercia');
    final profilo = app.motore.personale;
    await profilo.attivaMemoria(true);
    await profilo.osserva('Ho uno zio di nome Forest');
    await profilo.osserva('Mi chiamo Andrei');
    const prima =
        'Progetto Quercia, codice ZQ-2, sala Cedro, referente Gio, 3 persone';
    for (var i = 0; i < 100; i++) {
      final q = switch (i) {
        0 => prima,
        17 => 'Mi correggo, siamo in 5',
        33 => 'Il budget è 123 euro.',
        55 => 'Annulla il codice',
        70 => 'Codice ZQ-2',
        < 50 => 'Parliamo di cinema $i?',
        _ => 'E per il viaggio $i?',
      };
      if (i == 17) expect(c.nota.toJson()['citazioni'], contains('3 persone'));
      await app.turno(c, q);
      if (i == 17) {
        expect(c.nota.toJson()['citazioni'], contains('3 persone'));
        expect(app.nota, isNot(contains('3 persone')));
        expect(
            app.richieste.last['messages'].last['content'], contains('in 5'));
      }
      if (i >= 55 && i < 70) expect(app.nota, isNot(contains('ZQ-2')));
    }
    app = _Chat(archivio);
    c = app.motore.conversazioni.leggi('quercia')!;
    final giaFatto = c.nota.finoA;
    app.motore.riprendi(c);
    expect(app.richieste, isEmpty);
    expect(c.nota.finoA, giaFatto);
    expect(app.motore.storia.length, lessThanOrEqualTo(17));
    await app.turno(c, 'Cerca online attività per mio zio', stream: true);
    for (final dato in ['Quercia', 'ZQ-2', 'Cedro', 'Gio', 'in 5', 'Forest']) {
      expect(app.nota, contains(dato));
    }
    expect(app.nota, isNot(contains('Andrei')));
    final nonSystem = (app.richieste.last['messages'] as List)
        .where((m) => m['role'] != 'system');
    expect(nonSystem.length, 19); // nota + ricevuta + 8 coppie + domanda.
    final file = Platform.environment['SURREXI_TEST_PAYLOAD'];
    if (file != null) {
      await File('$file.quercia').writeAsString(jsonEncode(app.richieste.last));
    }

    final immagini = [
      for (final nome in ['mappa', 'sfondo'])
        'data:image/jpeg;base64,${base64Encode(fotoDiProva(nome))}'
    ];
    final lungo = 'Come si chiama mio zio? ${'x' * 5500}';
    await app.motore
        .rispondi(lungo, conversazione: c, foto: immagini, onPezzo: (_) {});
    final foto = app.richieste.last['messages'].last['content'];
    expect(foto.length, 3);
    expect(foto[0]['text'], lungo);
    expect(app.nota, contains('ZQ-2'));
    expect(app.nota, contains('Forest'));
    if (file != null) {
      await File('$file.foto').writeAsString(jsonEncode(app.richieste.last));
    }

    app.motore.riprendi(c);
    final lungoTesto = 'x' * 9600;
    await app.motore.rispondi(lungoTesto, conversazione: c, onPezzo: (_) {});
    expect(app.nota, contains('ZQ-2'));
    if (file != null) {
      await File('$file.lungo').writeAsString(jsonEncode(app.richieste.last));
    }

    app.motore.nuovaChat();
    await app.turno(chat('nuova'), 'Come si chiama mio zio?');
    expect(app.nota, contains('Forest'));
    expect(jsonEncode(app.richieste.last), isNot(contains('ZQ-2')));
    expect(app.nota, isNot(contains('Andrei')));

    app.motore.riprendi(c);
    app.motore.prova = true;
    await app.motore.rispondi('Qual era il codice?', conversazione: c);
    expect(jsonEncode(app.richieste.last), isNot(contains('ZQ-2')));
    expect(app.nota, isEmpty);
  });

  test(
      'correzione, due cambi di argomento, salvataggio, ripristino, isolamento e cancellazione',
      () async {
    final archivio = ArchivioInMemoria();
    await archivio.scrivi('nome-utente', 'NomeDiAltraChat');
    var app = _Chat(archivio);
    var a = chat('a');
    var aggiornamenti = 0;
    for (var i = 0; i < 42; i++) {
      final testo = switch (i) {
        0 => 'siamo in 3',
        1 => 'Il budget è 450 euro. Niente latticini.',
        8 => 'Mi correggo, siamo in 5',
        9 => 'Abbiamo scelto il treno.',
        10 => 'Se siamo in 12 cosa cambia?',
        11 => 'Forse il budget è 12 euro.',
        < 17 => 'Quale sentiero consigli per la tappa $i?',
        _ => 'Quale film storico consigli per la sera $i?',
      };
      final cursore = a.nota.finoA;
      await app.turno(a, testo);
      if (a.nota.finoA != cursore) aggiornamenti++;
      if (i == 8) expect(app.nota, isNot(contains('in 3')));
    }
    expect(aggiornamenti, 33); // Dal decimo invio esce una coppia per volta.
    // Riavvia motore e archivio partendo esclusivamente dai dati serializzati.
    final cartella = await Directory.systemTemp.createTemp('surrexi-contesto-');
    addTearDown(() => cartella.deleteSync(recursive: true));
    final snapshot = File('${cartella.path}/preferenze.json');
    await snapshot.writeAsString(jsonEncode({
      for (final k in ['conv-indice', 'conv-a']) k: archivio.leggi(k)
    }));
    final ripristinato = ArchivioInMemoria();
    for (final e
        in (jsonDecode(await snapshot.readAsString()) as Map).entries) {
      await ripristinato.scrivi(e.key as String, e.value as String);
    }
    app = _Chat(ripristinato);
    a = app.motore.conversazioni.leggi('a')!;
    app.motore.riprendi(a);
    await app.turno(a, 'Cerca online i treni per Firenze', stream: true);
    expect(app.nota, contains('siamo in 5'));
    for (final s in ['450 euro', 'Niente latticini', 'scelto il treno']) {
      expect(app.nota, contains(s));
    }
    for (final s in ['in 3', '99', 'in 12', '12 euro']) {
      expect(app.nota, isNot(contains(s)));
    }
    expect(app.richieste.last['messages'].last['content'],
        'Cerca online i treni per Firenze');
    // Facoltativo: riprodurre questo identico corpo HTTP sul Worker e gateway isolati.
    final destinazione = Platform.environment['SURREXI_TEST_PAYLOAD'];
    if (destinazione != null) {
      await File(destinazione).writeAsString(jsonEncode(app.richieste.last));
    }

    app.motore.nuovaChat();
    final b = chat('b');
    await app.turno(b, 'siamo in 8');
    expect(app.nota, isEmpty);
    expect(jsonEncode(app.richieste.last), isNot(contains('450 euro')));
    app.motore.riprendi(a);
    await app.turno(a, 'Quanti siamo?');
    expect(app.nota, contains('in 5'));
    expect(jsonEncode(app.richieste.last), isNot(contains('in 8')));
    await app.motore.conversazioni.elimina('a');
    expect(ripristinato.leggi('conv-a'), isEmpty);
    expect(app.motore.conversazioni.leggi('a'), isNull);
    expect(app.motore.conversazioni.leggi('b')!.messaggi, isNotEmpty);
    await app.motore.conversazioni.eliminaTutte();
    expect(ripristinato.leggi('conv-b'), isEmpty);
  });

  test(
      'nota lunga, UTF-8, taglio anticipato del gateway e ultimo messaggio integro',
      () async {
    final app = _Chat(ArchivioInMemoria());
    final c = chat('budget');
    c.messaggi.addAll([
      const MessaggioSalvato(true, 'siamo in 3'),
      const MessaggioSalvato(false, 'Ok'),
      const MessaggioSalvato(true, 'siamo in 5'),
      const MessaggioSalvato(false, 'Ok')
    ]);
    for (var i = 0; i < 35; i++) {
      c.messaggi.addAll([
        MessaggioSalvato(true, 'Vincolo $i: ${'è' * 40} €'),
        const MessaggioSalvato(false, 'Ok')
      ]);
    }
    c.messaggi.addAll([
      const MessaggioSalvato(true,
          'Domanda: leggi\nConsidera questo estratto del file\nIl codice è SEGRETO'),
      const MessaggioSalvato(false, 'Il viaggio è inventato')
    ]);
    app.motore.riprendi(c);
    await app.turno(c, 'Quanto costa?');
    expect(utf8.encode(app.nota).length, inInclusiveRange(1, 2048));
    expect(app.nota, contains('in 5'));
    expect(app.nota, isNot(contains('in 3')));
    expect(app.nota, isNot(contains('SEGRETO')));
    expect(app.nota, isNot(contains('inventato')));
    for (final foto in [
      <String>[],
      ['foto1', 'foto2']
    ]) {
      final budget = foto.isEmpty ? 12000 : 6000;
      final testo = 'è' * (budget ~/ 2);
      await app.motore.rispondi(testo, conversazione: c, foto: foto);
      final ultimo = app.richieste.last['messages'].last['content'];
      expect(foto.isEmpty ? ultimo : ultimo[0]['text'], testo);
      expect(app.nota, isEmpty);
    }
    final breve = chat('precoce')
      ..messaggi.addAll([
        const MessaggioSalvato(true, 'siamo in 5'),
        MessaggioSalvato(false, 'a' * 11900)
      ]);
    app.motore.riprendi(breve);
    await app.turno(breve, 'b' * 300);
    expect(app.nota, contains('in 5'));
  });

  test('riepilogo guasto o assente: normale risposta anche in streaming',
      () async {
    final app = _Chat(ArchivioInMemoria());
    for (final c in [_NotaIlleggibile(), null]) {
      final risposta =
          await app.motore.rispondi('Ciao!', conversazione: c, onPezzo: (_) {});
      expect(risposta.fonte, Fonte.modello);
      expect(app.richieste.last['messages'].last['content'], 'Ciao!');
      expect(app.nota, isEmpty);
    }
    final c = chat('vecchia')
      ..messaggi.add(const MessaggioSalvato(true, 'ciao'));
    final record = c.toJson()
      ..['notaContesto'] = {'finoA': 'illeggibile', 'citazioni': false};
    expect(Conversazione.daJson(record).messaggi.single.testo, 'ciao');
    expect(Conversazione.daJson(record).nota.finoA, 0);
  });
}
