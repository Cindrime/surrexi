import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

/// Aiuti della chat di Mira: titolo, domande di approfondimento, riassunto.
void main() {
  test('titolo: tiene 3-5 parole pulite', () {
    expect(AiutiChat.leggiTitolo('Titolo: "Ricetta della carbonara".'), 'Ricetta della carbonara');
    expect(AiutiChat.leggiTitolo('**viaggio a lisbona in tre giorni**\nAltro testo'), 'Viaggio a lisbona in tre giorni');
    expect(AiutiChat.leggiTitolo('«Budget mensile»'), 'Budget mensile');
    expect(AiutiChat.leggiTitolo(''), isNull);
    expect(AiutiChat.leggiTitolo('["a","b"]'), isNull);
    final lungo = AiutiChat.leggiTitolo('uno due tre quattro cinque sei sette otto nove')!;
    expect(lungo.split(' '), hasLength(6));
  });

  test('domande di approfondimento: JSON, elenco o spazzatura', () {
    expect(AiutiChat.leggiSeguito('["Come la conservo?", "Quanto costa?", "Posso congelarla?", "Quarta?"]'),
        ['Come la conservo?', 'Quanto costa?', 'Posso congelarla?']);
    expect(AiutiChat.leggiSeguito('```json\n["Ed in inverno?"]\n```'), ['Ed in inverno?']);
    expect(AiutiChat.leggiSeguito('Ecco:\n1. Come funziona?\n2) Esempi pratici?\n- **Costi?**'),
        ['Come funziona?', 'Esempi pratici?', 'Costi?']);
    expect(AiutiChat.leggiSeguito('["Che cos\'è?", "che cos\'è?", "Che cos\'è una rete?"]', domanda: "Che cos'è una rete?"),
        ["Che cos'è?"]);
    expect(AiutiChat.leggiSeguito('Non saprei.'), isEmpty);
  });

  test('trascrizione: tiene i messaggi recenti entro il limite', () {
    final turni = [for (var i = 0; i < 40; i++) Turno(i.isEven, 'messaggio $i ${'x' * 400}')];
    final t = AiutiChat.trascrizione(turni);
    expect(utf8.encode(t).length, lessThan(AiutiChat.byteTesto + 100));
    expect(t, startsWith('(L\'inizio della conversazione è stato omesso.)'));
    expect(t, contains('messaggio 39'));
    expect(t, isNot(contains('messaggio 0 ')));
    final corta = AiutiChat.trascrizione(const [Turno(true, 'ciao'), Turno(false, 'ciao a te')]);
    expect(corta, 'Utente: ciao\nMira: ciao a te');
    // Il prompt completo entra nei 12 kB accettati dal pod.
    expect(utf8.encode(AiutiChat.promptRiassunto(t)).length, lessThan(12000));
    expect(utf8.encode(AiutiChat.promptSeguito('d' * 5000, 'r' * 20000)).length, lessThan(12000));
  });

  test('chiediMira: rotta di Mira, senza ricerca web e senza cronologia', () async {
    Map<String, dynamic>? corpo;
    Map<String, String>? intestazioni;
    final client = MockClient((r) async {
      corpo = jsonDecode(r.body) as Map<String, dynamic>;
      intestazioni = r.headers;
      expect(r.url.path, '/api/surrexi/chat-qwen4');
      return http.Response.bytes(utf8.encode(jsonEncode({'choices': [{'message': {'content': '<think>x</think>["Come si usa?","Quanto dura?"]'}}]})), 200,
          headers: {'x-surrexi-personalita': 'surrexi2', 'content-type': 'application/json'});
    });
    final m = Modello(ArchivioInMemoria(), client: client);
    final testo = await m.chiediMira(AiutiChat.promptSeguito('Domanda', 'Risposta'), maxToken: 160);
    expect(AiutiChat.leggiSeguito(testo), ['Come si usa?', 'Quanto dura?']);
    expect(intestazioni!['x-surrexi-ricerca'], '0');
    expect(corpo!['personalita'], 'surrexi2');
    expect(corpo!['stream'], false);
    expect(corpo!['max_tokens'], 160);
    expect((corpo!['messages'] as List), hasLength(1));
  });

  test('chiediMira: senza rete lancia l\'errore (la chat lo ignora)', () async {
    final m = Modello(ArchivioInMemoria(), client: MockClient((_) async => throw const SocketException('offline')));
    expect(m.chiediMira('x'), throwsA(isA<SocketException>()));
  });
}
