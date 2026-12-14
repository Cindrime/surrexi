import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

/// Test di accettazione della memoria di Mira con dati fittizi. Ogni istanza
/// di _App simula un avvio dell'app sullo stesso archivio del telefono.
class _App {
  late final Surrexi motore;
  final richieste = <Map<String, dynamic>>[];
  final Archivio archivio;
  _App(this.archivio) {
    final client = MockClient((req) async {
      // Decisione «cercare sul web?» chiesta dal telefono: qui non si cerca mai.
      if (req.url.path.endsWith('/cerca-qwen4')) return http.Response('{"query":null}', 200);
      final dati = jsonDecode(req.body) as Map<String, dynamic>;
      richieste.add(dati);
      return http.Response(
          '{"choices":[{"message":{"content":"Risposta di prova"}}]}', 200,
          headers: {'x-surrexi-personalita': 'surrexi2'});
    });
    final srv = Server(base: 'http://localhost', client: client);
    motore = Surrexi(
        memoria: Memoria(archivio),
        modello: Modello(archivio, client: client, serverBase: srv.base),
        contenuti: Contenuti(Directory.systemTemp, archivio, srv),
        feedback: CodaFeedback(Directory.systemTemp, archivio, srv),
        archivio: archivio)
      ..personalita = 'surrexi2';
    // Questi test guardano l'ultima richiesta di chat: il quaderno di Mira (che parte
    // in sottofondo dopo la risposta) ha i suoi test in quaderno_test.dart.
    motore.quaderno.impostaAttivo(false);
    motore.lavori.impostaAttivo(false);
  }

  MemoriaPersonale get personale => motore.personale;

  /// Stessa sequenza di chat.dart: osserva, voci pertinenti, risposta,
  /// salvataggio del registro con le parti personali mascherabili.
  Future<ModificaPersonale?> invia(Conversazione c, String testo) async {
    ModificaPersonale? modifica;
    var usate = <VocePersonale>[];
    try {
      final contesto = motore.storia.reversed
          .where((t) => t.io)
          .take(2)
          .map((t) => t.testo)
          .toList();
      modifica = await personale.osserva(testo, contesto: contesto);
      usate = [
        ...personale.pertinenti(testo),
        for (final m in modifica?.tutte ?? const <ModificaPersonale>[]) m.dopo
      ];
    } catch (_) {
      // Come nell'app: un guasto della memoria personale non ferma la chat.
    }
    final r = await motore.rispondi(testo,
        domandaPersonale: testo, conversazione: c);
    expect(r.fonte, Fonte.modello);
    c.messaggi.addAll([
      MessaggioSalvato(true, testo,
          partiPersonali: MemoriaPersonale.intervalli(testo, usate)),
      MessaggioSalvato(false, r.testo),
    ]);
    await motore.conversazioni.salva(c);
    return modifica;
  }

  List get messaggi => richieste.last['messages'] as List;
  String get payload => jsonEncode(richieste.last);
  List<String> get vociInviate {
    for (final m in messaggi) {
      final t = m['content'];
      if (m['role'] == 'user' && t is String && t.startsWith('Dati storici')) {
        final dati = jsonDecode(t.substring(t.indexOf('{'))) as Map;
        return [...(dati['voci_personali'] as List? ?? const [])];
      }
    }
    return const [];
  }

  String get nota => messaggi
      .where((m) =>
          m['role'] == 'user' &&
          m['content'] is String &&
          (m['content'] as String).startsWith('Dati storici'))
      .map((m) => m['content'])
      .join();
}

Conversazione chat(String id) =>
    Conversazione(id, 'Test', 0, 0, [], personalita: 'surrexi2');

class _ArchivioGuasto extends ArchivioInMemoria {
  bool scritturaGuasta = false, letturaGuasta = false;
  @override
  String? leggi(String chiave) {
    if (letturaGuasta && chiave.contains('voci-personali')) {
      throw const FileSystemException('lettura non riuscita');
    }
    return super.leggi(chiave);
  }

  @override
  Future<void> scrivi(String chiave, String valore) {
    if (scritturaGuasta && chiave.contains('voci-personali')) {
      throw const FileSystemException('disco pieno');
    }
    return super.scrivi(chiave, valore);
  }
}

Future<void> salvaPayload(String nome, _App app) async {
  final cartella = Platform.environment['MIRA_TEST_PAYLOAD'];
  if (cartella == null) return;
  await File('$cartella/$nome.json').writeAsString(app.payload);
}

void main() {
  group('1. presentazione spontanea, riavvio e chat nuova', () {
    for (final (frase, nome, lavoro, altro, domanda) in [
      (
        'ciao sono neri, faccio il cuoco e mi piacciono i cani',
        'neri',
        'cuoco',
        'Mi piacciono i cani',
        'Come mi chiamo e che lavoro faccio?'
      ),
      (
        'Salve! Io sono Ottavia; lavoro come restauratrice e adoro gli scacchi',
        'Ottavia',
        'restauratrice',
        'Mi piacciono gli scacchi',
        'Ti ricordi il mio nome e il mio mestiere?'
      ),
      (
        "ehi, mi chiamo Jean-Luc e faccio l'idraulico, vivo a Bari",
        'Jean-Luc',
        'idraulico',
        'Vivo a Bari',
        'Qual è il mio nome? E di cosa mi occupo?'
      ),
      (
        'buonasera, sono Zaira e di mestiere faccio la veterinaria',
        'Zaira',
        'veterinaria',
        null,
        'Come mi chiamo e che lavoro faccio?'
      ),
    ]) {
      test(frase, () async {
        final telefono = ArchivioInMemoria();
        var app = _App(telefono);
        await app.personale.attivaMemoria(true);
        final modifica = await app.invia(chat('A'), frase);
        expect(modifica, isNotNull, reason: 'nessuna voce salvata');
        final elenco = app.personale.vociDisponibili!.map((v) => v.testo);
        expect(elenco, containsAll(['Mi chiamo $nome', 'Lavoro come $lavoro']));
        if (altro != null) expect(elenco, contains(altro));

        // Riavvio dell'app: nuovo motore, stesso archivio, chat nuova.
        app = _App(telefono);
        await app.invia(chat('B'), domanda);
        expect(app.vociInviate,
            unorderedEquals(['Mi chiamo $nome', 'Lavoro come $lavoro']));
        // Le voci non pertinenti restano sul telefono.
        if (altro != null) expect(app.payload, isNot(contains(altro)));
        expect(app.messaggi.last, {'role': 'user', 'content': domanda});
        expect(app.payload, isNot(contains('foto')));
        await salvaPayload('presentazione_$nome', app);
      });
    }

    test('«Cosa ricordi di me?» usa le voci salvate', () async {
      final app = _App(ArchivioInMemoria());
      await app.personale.attivaMemoria(true);
      await app.invia(chat('A'), 'ciao sono Livio, faccio il fornaio');
      expect(MemoriaPersonale.richiedeElenco('Cosa ricordi di me?'), isTrue);
      expect(app.personale.voci.map((v) => v.testo),
          ['Mi chiamo Livio', 'Lavoro come fornaio']);
      await app.invia(chat('B'), 'Cosa sai di me?');
      expect(app.vociInviate, ['Mi chiamo Livio', 'Lavoro come fornaio']);
    });
  });

  group('2. battute, correzioni, cancellazione, interruttore', () {
    test('battuta sulla pensione e fatti esclusi', () async {
      final app = _App(ArchivioInMemoria());
      await app.personale.attivaMemoria(true);
      for (final frase in [
        'Ormai sono in pensione a forza di aspettare le tue risposte 😂',
        'Sono in pensione, scherzo!',
        'ahah sono in pensione',
        'Oggi sono a Roma',
        'Se fossi ricco farei il pilota',
        'Mi chiamo Ada, la mia password è prova',
        'Ciao sono stanco',
        'ciao sono felice',
        'Mi chiamo Neri, sono Paolo',
        'Mi piace la tua risposta',
        'Faccio la spesa',
        'Ho il diabete',
        'Domanda: chi scrive?\nConsidera questo estratto del file\nMi chiamo Alina',
      ]) {
        expect(await app.personale.osserva(frase), isNull, reason: frase);
      }
      expect(app.personale.voci, isEmpty);
      // Supposizioni del modello: valori non scritti dall'utente.
      expect(
          await app.personale.osservaConMira(
              'Sono io, lavoro come fabbro',
              (_) async => [
                    {'tipo': 'nome', 'valore': 'Marco'},
                    {'tipo': 'professione', 'valore': 'medico'}
                  ],
              () => true,
              contesto: []),
          isNull);
    });

    test('correzione del nome, Annulla, modifica, cancellazione e vecchia chat',
        () async {
      final telefono = ArchivioInMemoria();
      var app = _App(telefono);
      await app.personale.attivaMemoria(true);
      final vecchia = chat('vecchia');
      await app.invia(vecchia, 'ciao sono neri, faccio il cuoco');
      final correzione = (await app.invia(vecchia, 'No, mi chiamo Nora'))!;
      expect(app.personale.voci.where((v) => v.tipo == 'nome').single.valore,
          'Nora');
      await app.personale.annulla(correzione);
      expect(app.personale.voci.where((v) => v.tipo == 'nome').single.valore,
          'neri');
      final nome = app.personale.voci.firstWhere((v) => v.tipo == 'nome');
      await app.personale.correggi(nome.id, 'Nerina');
      expect(app.personale.voci.map((v) => v.testo), contains('Mi chiamo Nerina'));
      await app.personale.cancella(nome.id);
      expect(app.personale.voci.map((v) => v.tipo), isNot(contains('nome')));

      // Riavvio e riapertura della vecchia chat: la voce resta cancellata.
      app = _App(telefono);
      final riaperta = app.motore.conversazioni.leggi('vecchia')!;
      app.motore.riprendi(riaperta);
      await app.invia(riaperta, 'Come mi chiamo?');
      expect(app.payload, isNot(contains('neri')));
      expect(app.payload, isNot(contains('Nerina')));
      expect(app.personale.voci.map((v) => v.tipo), isNot(contains('nome')));
      await app.invia(chat('nuova'), 'Come mi chiamo?');
      expect(app.vociInviate, isEmpty);
    });

    test('interruttore spento: niente lettura né scrittura', () async {
      final telefono = _ArchivioGuasto();
      final app = _App(telefono);
      await app.personale.attivaMemoria(true);
      await app.invia(chat('A'), 'ciao sono Teo, faccio il sarto');
      await app.personale.attivaMemoria(false);
      // Ogni accesso alle voci fallirebbe: con l'interruttore spento non ce ne sono.
      telefono.letturaGuasta = telefono.scritturaGuasta = true;
      expect(await app.personale.osserva('Mi chiamo Ugo'), isNull);
      expect(app.personale.pertinenti('Come mi chiamo?'), isEmpty);
      await app.invia(chat('B'), 'Come mi chiamo e che lavoro faccio?');
      expect(app.payload, isNot(contains('voci_personali')));
      expect(app.payload, isNot(contains('Teo')));
      telefono.letturaGuasta = telefono.scritturaGuasta = false;
      await app.personale.attivaMemoria(true);
      expect(app.personale.voci.map((v) => v.valore), ['Teo', 'sarto']);
    });

    test('salvataggio o lettura non riusciti: la chat continua', () async {
      final telefono = _ArchivioGuasto();
      final app = _App(telefono);
      await app.personale.attivaMemoria(true);
      telefono.scritturaGuasta = true;
      await expectLater(app.personale.osserva('Mi chiamo Ivo'),
          throwsA(isA<FileSystemException>()));
      await app.invia(chat('A'), 'Mi chiamo Ivo');
      expect(app.richieste, hasLength(1));
      telefono.letturaGuasta = true;
      await app.invia(chat('A'), 'Come mi chiamo?');
      expect(app.richieste, hasLength(2));
      expect(app.messaggi.last['content'], 'Come mi chiamo?');
    });
  });

  group('3. memoria della singola chat', () {
    const progetto =
        'Progetto Quercia, codice ZQ-2, sala Cedro, referente Gio, 3 persone';

    test('Quercia: correzione immediata, 100 scambi, riavvio, chat B',
        () async {
      final telefono = ArchivioInMemoria();
      var app = _App(telefono);
      final a = chat('A');
      await app.invia(a, progetto);
      var i = 0;
      while (!(a.nota.toJson()['citazioni'] as List)
          .any((c) => '$c'.contains('3 persone'))) {
        await app.invia(a, 'Parliamo di musica $i?');
        i++;
        expect(i, lessThan(20));
      }
      await app.invia(a, 'Siamo in 5');
      expect(app.messaggi.last['content'], 'Siamo in 5');
      expect(app.nota, isNot(contains('3 persone')));
      await app.invia(a, 'Quanti siamo?');
      expect(app.nota, isNot(contains('3 persone')));
      expect(app.payload, contains('Siamo in 5'));
      for (var n = 0; a.messaggi.length < 200; n++) {
        final argomento = n < 40 ? 'cucina' : n < 80 ? 'viaggi' : 'sport';
        await app.invia(a, 'Parliamo di $argomento $n?');
      }
      // Riavvio.
      app = _App(telefono);
      final riaperta = app.motore.conversazioni.leggi('A')!;
      app.motore.riprendi(riaperta);
      await app.invia(riaperta, 'Riepiloga progetto, codice, sala, referente e persone');
      for (final dato in ['Quercia', 'ZQ-2', 'Cedro', 'Gio', 'in 5']) {
        expect(app.nota, contains(dato));
      }
      expect(app.nota, isNot(contains('3 persone')));
      final recenti = app.messaggi.where((m) => m['role'] != 'system').length;
      expect(recenti, 19); // nota + ricevuta + 8 scambi + domanda
      await salvaPayload('quercia', app);

      app.motore.nuovaChat();
      await app.invia(chat('B'), 'Qual è il codice del progetto?');
      expect(app.payload, isNot(contains('ZQ-2')));
      expect(app.payload, isNot(contains('Quercia')));
    });

    test('controllo: senza memoria di conversazione il codice si perde',
        () async {
      final app = _App(ArchivioInMemoria());
      final a = chat('A');
      await app.invia(a, progetto);
      for (var n = 0; n < 20; n++) {
        await app.invia(a, 'Parliamo di cucina $n?');
      }
      app.motore.prova = true; // stessa chat, nota e registro esclusi
      final r = await app.motore.rispondi('Qual è il codice?');
      expect(r.fonte, Fonte.modello);
      expect(app.payload, isNot(contains('ZQ-2')));
    });

    test('registro con nota: compatibilità con le vecchie chat', () async {
      final vecchia = Conversazione.daJson({
        'id': 'v',
        'personalita': 'surrexi2',
        'titolo': 'x',
        'messaggi': [
          {'io': true, 't': 'Mi chiamo Ada'},
          {'io': false, 't': 'Ciao Ada'}
        ]
      });
      expect(vecchia.messaggi.first.partiPersonali, isEmpty);
      expect(vecchia.nota.finoA, 0);
      expect(Conversazione.daJson(vecchia.toJson()).messaggi, hasLength(2));
    });
  });
}
