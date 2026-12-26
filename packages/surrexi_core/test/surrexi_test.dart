import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response json(Object o, [int stato = 200]) => http.Response.bytes(utf8.encode(jsonEncode(o)), stato);

/// Finto server vLLM: ricorda l'ultima richiesta ricevuta.
class ServerFinto {
  Map<String, dynamic>? ultima;
  String? auth;
  String? sessioneRicevuta;
  bool acceso;
  bool podAcceso = true;
  String? percorso;
  int chiamateSalute = 0;
  final ricevuti = <Map<String, dynamic>>[];
  ServerFinto({this.acceso = true});

  http.Client get client => MockClient((req) async {
        if (!acceso) throw const SocketException('spento');
        auth = req.headers['authorization'];
        sessioneRicevuta = req.headers['x-surrexi-sessione'];
        if (req.url.path == '/api/fb/eventi') {
          ricevuti.addAll((jsonDecode(req.body) as List).cast<Map<String, dynamic>>());
          return json({'n': ricevuti.length});
        }
        if (req.url.path == '/salute') {
          chiamateSalute++;
          return json({'pronto': true});
        }
        if (req.url.path == '/api/surrexi/salute') {
          chiamateSalute++;
          return json(podAcceso ? {'pronto': true, 'acceso': true} : {'pronto': false, 'acceso': false});
        }
        if (req.url.path == '/api/surrexi/chat' && !podAcceso) {
          return json({'errore': 'Nessun modello collegato al momento (pod spento).'}, 503);
        }
        if (req.url.path == '/v1/chat/completions' || req.url.path == '/api/surrexi/chat') {
          percorso = req.url.path;
          ultima = jsonDecode(req.body) as Map<String, dynamic>;
          final msgs = ultima!['messages'] as List;
          return json({
            'choices': [
              {
                'message': {'content': '<think>ragiono</think>\nHai scritto: ${msgs.last['content']}'}
              }
            ]
          });
        }
        return json({}, 404);
      });
}

Future<Surrexi> nuova(ServerFinto s, {String url = 'https://pod-8000.proxy.runpod.net/v1/'}) async {
  final arc = ArchivioInMemoria();
  final a = Surrexi(
    memoria: Memoria(arc),
    modello: Modello(arc, client: s.client, serverBase: 'https://srv.test'),
    contenuti: Contenuti(Directory.systemTemp, arc, Server()),
    feedback: CodaFeedback(Directory.systemTemp.createTempSync('fb'), arc, Server(client: s.client)),
    archivio: arc,
  );
  if (url.isNotEmpty) await a.modello.imposta(url: url, chiave: 'segreta');
  return a;
}

void main() {
  test('migra sessione, memoria e lezione senza sovrascrivere modifiche successive', () async {
    final archivio = ArchivioInMemoria();
    await archivio.scrivi('aehtra-sessione', 'precedente');
    await archivio.scrivi('aehtra-qa', '[]');
    await archivio.scriviInt('aehtra-lez', 7);
    await migraArchivioSurrexi(archivio);
    expect(archivio.leggi('surrexi-sessione'), 'precedente');
    expect(archivio.leggi('surrexi-qa'), '[]');
    expect(archivio.leggiInt('surrexi-lez'), 7);
    await archivio.scrivi('surrexi-sessione', '');
    await migraArchivioSurrexi(archivio);
    expect(archivio.leggi('surrexi-sessione'), '');
  });

  test('la memoria ricorda domande simili e sopravvive al riavvio', () async {
    final arc = ArchivioInMemoria();
    final m = Memoria(arc);
    await m.impara('Come funziona internet?', 'Con reti collegate.');
    final dopo = Memoria(arc);
    expect(dopo.quante, 1);
    expect(dopo.ricorda('come funziona internet')?.a, 'Con reti collegate.');
    expect(dopo.ricorda('che ore sono'), isNull);
  });

  test('l\'indirizzo viene ripulito', () async {
    final a = await nuova(ServerFinto());
    expect(a.modello.url, 'https://pod-8000.proxy.runpod.net');
  });

  test('risponde il modello, senza il ragionamento, con la conversazione', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final r1 = await a.rispondi('Ciao');
    expect(r1.fonte, Fonte.modello);
    expect(r1.testo, 'Hai scritto: Ciao');
    await a.rispondi('Come ti chiami?');
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.first['role'], 'system');
    expect(msgs.first['content'], contains('Mira'));
    expect(msgs[1]['role'], 'system');
    expect(msgs.length, 5); // istruzioni + chi scrive + domanda + risposta + domanda
    expect(s.ultima!['model'], 'surrexi');
    expect(s.percorso, '/v1/chat/completions');
    expect(s.auth, 'Bearer segreta');
  });

  test('server spento: risponde con ciò che ricorda', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    await a.rispondi('Che cos\'è il deserto?');
    s.acceso = false;
    final r = await a.rispondi('che cos\'è il deserto');
    expect(r.fonte, Fonte.memoria);
    expect(r.testo, 'Hai scritto: Che cos\'è il deserto?');
    expect(a.storia.last.io, isFalse); // la domanda fallita non resta nella conversazione
  });

  test('senza indirizzo passa dal server, che sa dov\'è il pod', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    expect(await a.modello.prova(), 'collegamento automatico');
    final r = await a.rispondi('Ciao');
    expect(r.fonte, Fonte.modello);
    expect(s.percorso, '/api/surrexi/chat');
  });

  test('senza sessione non manda l\'header; con una sessione impostata, sì', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    await a.rispondi('Ciao');
    expect(s.sessioneRicevuta, isNull);
    await a.modello.impostaSessione('abc123');
    await a.rispondi('Ciao di nuovo');
    expect(s.sessioneRicevuta, 'abc123');
  });

  test('pod spento: lo dice e risponde senza modello', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    await expectLater(a.modello.prova(), throwsA(contains('spenta')));
    final r = await a.rispondi('Perché il cielo è blu?');
    expect(r.fonte, Fonte.nessuna);
    expect(r.testo, contains('pod spento'));
  });

  test('una rete con file della misura sbagliata viene rifiutata', () {
    final meta = utf8.encode(jsonEncode({'V': 4, 'C': 2, 'd': 2, 'H': 2, 'vocab': []}));
    expect(Nlm.daFile(meta, Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('correzioni in coda e poi inviate al server', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final r = await a.rispondi('Capitale della Francia?');
    await a.correggi('Capitale della Francia?', r.testo, 'Parigi.');
    // L'invio va avanti da solo: sui Mac lenti 50 ms fissi non bastavano, si aspetta che la coda si svuoti.
    for (var i = 0; i < 100 && (s.ricevuti.length < 2 || await a.feedback.inAttesa() > 0); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(s.ricevuti.map((e) => e['tipo']), containsAll(['chat', 'correzione']));
    expect(s.ricevuti.last['risposta_giusta'], 'Parigi.');
    expect(await a.feedback.inAttesa(), 0);
    expect(a.memoria.ricorda('capitale della francia')?.a, 'Parigi.');
  });

  test('pod già acceso: battuta vera, tono nel prompt, non tocca la chat, va nel feedback', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final testo = await a.battutaPersonaggio(personaggioPerId('nova')!, 'ha indovinato al primo tentativo', parola: 'sole');
    expect(testo, contains('ha indovinato al primo tentativo'));
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.first['content'], contains('NOVA'));
    expect(msgs.last['content'], contains('sole'));
    expect(a.storia, isEmpty); // non è una conversazione: non resta in cronologia
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.ricevuti.last['tipo'], 'battuta_personaggio');
    expect(s.ricevuti.last['personaggio'], 'nova');
  });

  test('personaggio sconosciuto', () {
    expect(personaggioPerId('nyx'), isNull);
  });

  test('pod spento: frase di default, mai una richiesta di chat (il personaggio non lo accende)', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    final p = personaggioPerId('atlas')!;
    final testo = await a.battutaPersonaggio(p, 'ha sbagliato tre volte');
    expect(p.frasiDefault, contains(testo));
    expect(s.ultima, isNull); // mai arrivata una richiesta di chat
  });

  test('il controllo del pod resta in cache: niente nuove /salute a ogni battuta', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'primo tentativo');
    final dopoUna = s.chiamateSalute;
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'secondo tentativo');
    expect(s.chiamateSalute, dopoUna); // la seconda battuta ha usato la cache
  });

  test('dopo un fallimento della chat (pod spentosi a metà), pausa di un minuto con frase di default', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'ha sbagliato'); // conferma il pod acceso (in cache)
    s.acceso = false; // ora la chat vera fallisce
    final p = personaggioPerId('loki')!;
    final testo = await a.battutaPersonaggio(p, 'riprova');
    expect(p.frasiDefault, contains(testo));
  });

  test('la foto si riattacca alle 3 domande dopo, poi non più (2/12/2026)', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    List contenuto() => ((s.ultima!['messages'] as List).last['content'] is List)
        ? (s.ultima!['messages'] as List).last['content'] as List
        : const [];
    bool istruzioneFoto() => (s.ultima!['messages'] as List).any((m) => m['content'] == Modello.istruzioniFoto);
    await a.rispondi('Cosa vedi?', foto: ['data:image/jpeg;base64,AAA', 'data:image/jpeg;base64,BBB']);
    expect(contenuto().where((p) => p['type'] == 'image_url').length, 2);
    expect(istruzioneFoto(), isTrue);
    for (final q in ['Altro?', 'E poi?', 'Cosa c\'è scritto?']) {
      await a.rispondi(q);
      expect(contenuto().where((p) => p['type'] == 'image_url').length, 2, reason: q);
    }
    await a.rispondi('Parliamo d\'altro');
    expect(contenuto(), isEmpty);
    expect(istruzioneFoto(), isFalse);
    // nella cronologia mandata le foto stanno solo sull'ultima domanda
    await a.rispondi('Ancora?', foto: ['data:image/jpeg;base64,CCC']);
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.where((m) => m['content'] is List).length, 1);
    a.nuovaChat();
    expect(a.storia, isEmpty);
    expect(a.haFotoRecenti, isFalse);
  });

  test('stile scelto nel menu: istruzione nel prompt e token giusti', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    await a.rispondi('Ciao');
    expect((s.ultima!['messages'] as List).length, 3); // istruzioni + chi scrive + domanda
    await a.stile.impostaLunghezza('breve');
    await a.stile.impostaTono('formale');
    await a.stile.impostaLingua('en');
    await a.rispondi('Ciao di nuovo');
    final sistema = (s.ultima!['messages'] as List).where((m) => m['role'] == 'system').map((m) => m['content']).join(' ');
    expect(sistema, contains('breve'));
    expect(sistema, contains('formale'));
    expect(sistema, contains('English'));
    expect(s.ultima!['max_tokens'], 250);
    await a.rispondi('Una sola', lunghezza: 'una_frase');
    expect(s.ultima!['max_tokens'], 120);
  });

  test('chiedi di nuovo: la vecchia risposta esce dalla cronologia', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    await a.rispondi('Ciao');
    await a.rigenera('Ciao');
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.where((m) => m['role'] == 'user').length, 1);
    expect(msgs.where((m) => m['role'] == 'assistant').length, 0);
    expect(a.storia.length, 2);
  });

  test('conversazioni salvate: elenco, ricerca, archivio, eliminazione', () async {
    final c = Conversazioni(ArchivioInMemoria());
    await c.salva(Conversazione('1', 'Ricetta pizza', 1, 10, [const MessaggioSalvato(true, 'come faccio la pizza?')]));
    await c.salva(Conversazione('2', 'Turni', 2, 20, [const MessaggioSalvato(false, 'Ecco i turni di lunedì')]));
    expect(c.elenco().map((x) => x.id), ['2', '1']);
    expect(c.cerca('lunedì').map((x) => x.id), ['2']);
    expect(c.cerca('PIZZA').map((x) => x.id), ['1']);
    final x = c.leggi('1')!..archiviata = true;
    await c.salva(x);
    expect(c.elenco().map((x) => x.id), ['2']);
    expect(c.elenco(archiviate: true).map((x) => x.id), ['1']);
    expect(c.leggi('2')!.comeTesto(), contains('Mira: Ecco i turni'));
    await c.elimina('2');
    expect(c.numero, 1);
    await c.eliminaTutte();
    expect(c.numero, 0);
  });

  test('riprendi una conversazione: torna nella cronologia', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    a.riprendi(Conversazione('9', 't', 0, 0, [const MessaggioSalvato(true, 'Ciao'), const MessaggioSalvato(false, 'Ciao a te')]));
    await a.rispondi('Come stai?');
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.where((m) => m['role'] != 'system').map((m) => m['content']), ['Ciao', 'Ciao a te', 'Come stai?']);
  });

  test('voti e segnalazioni vanno nella coda dei feedback; in prova no', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    await a.vota('d', 'r', false);
    await a.segnala('d', 'r', 'sbagliata', nota: 'fa 1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await a.feedback.invia();
    expect(s.ricevuti.map((e) => e['tipo']), containsAll(['voto', 'segnalazione']));
    final n = s.ricevuti.length;
    a.prova = true;
    await a.vota('d', 'r', true);
    await a.rispondi('Ciao');
    await a.feedback.invia();
    expect(s.ricevuti.length, n);
  });
}
