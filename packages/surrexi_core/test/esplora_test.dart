import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

String ris(List<(String, String)> v) => [
      for (final (url, titolo) in v)
        '<div class="result results_links"><a class="result__a" href="$url">$titolo</a><div class="result__snippet">Estratto di $titolo abbastanza lungo</div></div>'
    ].join('\n');

String pagina(String titolo, String frase, {String link = ''}) =>
    '<html><head><title>$titolo</title></head><body><nav><a href="/login">Accedi al sito</a></nav><main>${'<p>$frase Testo della pagina abbastanza lungo.</p>' * 10}$link</main></body></html>';

void main() {
  test('link della pagina: assoluti, niente menu, accessi, social, file e doppioni', () {
    const html = '<nav><a href="/menu">Voce di menu</a></nav><article>'
        '<a href="/dettaglio#a">Dettaglio del prezzo</a><a href="dettaglio">Dettaglio del prezzo</a>'
        '<a href="https://facebook.com/x">Condividi su Facebook</a><a href="/account/login">Il mio account</a>'
        '<a href="/listino.pdf">Listino in PDF</a><a href="javascript:void(0)">Apri il menu</a><a href="/x">ok</a>'
        '<a href="http://127.0.0.1/admin">Pannello interno</a><a href="https://altro.it/fonte?id=2">La fonte <b>originale</b></a></article>';
    final l = NavigatoreWeb.linkDaHtml(html, Uri.parse('https://sito.it/prodotti/pagina'));
    expect(l.map((x) => x.url), ['https://sito.it/dettaglio', 'https://sito.it/prodotti/dettaglio', 'https://altro.it/fonte?id=2']);
    expect(l.last.testo, 'La fonte originale');
  });

  test('esplora: Mira apre, segue un link, cerca ancora e si ferma', () async {
    final aperte = <String>[];
    final nav = NavigatoreWeb(MockClient((rq) async {
      if (rq.url.host == 'html.duckduckgo.com') {
        final q = Uri.splitQueryString(rq.body)['q'];
        return http.Response(
            q == 'prezzo pixel'
                ? ris([('https://a.it/1', 'Primo'), ('https://b.it/2', 'Secondo')])
                : ris([('https://c.it/3', 'Terzo')]),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'});
      }
      aperte.add(rq.url.toString());
      if (rq.url.host == 'b.it') return http.Response('', 403);
      return http.Response(
          pagina('Pagina ${rq.url.host}', 'Il prezzo è 899 euro.', link: rq.url.host == 'a.it' ? '<a href="/scheda">Scheda tecnica completa</a>' : ''),
          200,
          headers: {'content-type': 'text/html'});
    }))
      ..risolvi = (h) async => [InternetAddress('93.184.215.14')];
    final scelte = [
      {'azione': 'apri', 'id': ['R1', 'R2']},
      {'azione': 'apri', 'id': ['L1']},
      {'azione': 'cerca', 'query': 'pixel prezzo ufficiale'},
      {'azione': 'apri', 'id': ['R3']},
      {'azione': 'basta'},
    ];
    final diari = <List<Map<String, dynamic>>>[];
    final giri = <int>[];
    final stati = <String>[];
    final esito = await EsploraWeb(nav, (diario, rimasti) async {
      diari.add([...diario]);
      giri.add(rimasti);
      return scelte.removeAt(0);
    }).esplora('prezzo pixel', stato: stati.add);
    expect(esito.ricerche, ['prezzo pixel', 'pixel prezzo ufficiale']);
    expect(esito.pagine.where((p) => p.aperta).map((p) => p.url), ['https://a.it/1', 'https://a.it/scheda', 'https://c.it/3']);
    expect(esito.pagine.last.aperta, isFalse);  // l'estratto della pagina che non si è aperta
    expect(esito.giri, 5);
    expect(giri, [5, 4, 3, 2, 1]);
    // Il diario del secondo giro ha la pagina letta con il suo link e quella non aperta.
    final letta = diari[1].firstWhere((v) => v['tipo'] == 'letta');
    expect((letta['link'] as List).single, {'id': 'L1', 'testo': 'Scheda tecnica completa', 'url': 'https://a.it/scheda'});
    expect(diari[1].any((v) => v['tipo'] == 'non_aperta' && v['id'] == 'R2'), isTrue);
    expect(aperte, isNot(contains('https://a.it/login')));
    expect(stati.first, 'Mira cerca sul web: «prezzo pixel»…');
    expect(stati, contains('Mira cerca ancora: «pixel prezzo ufficiale»…'));
    expect(stati, contains('Mira legge: a.it, b.it…'));
  });

  test('esplora: se Mira non risponde apre i primi risultati, come prima', () async {
    final nav = NavigatoreWeb(MockClient((rq) async {
      if (rq.url.host == 'html.duckduckgo.com') {
        return http.Response(ris([('https://a.it/1', 'Uno'), ('https://b.it/2', 'Due'), ('https://c.it/3', 'Tre'), ('https://d.it/4', 'Quattro')]), 200,
            headers: {'content-type': 'text/html'});
      }
      return http.Response(pagina('P', 'Dati utili.'), 200, headers: {'content-type': 'text/html'});
    }))
      ..risolvi = (h) async => [InternetAddress('93.184.215.14')];
    final esito = await EsploraWeb(nav, (d, g) async => throw 'passo 503').esplora('qualcosa');
    expect(esito.pagine.where((p) => p.aperta).length, 3);
    expect(esito.pagine.last.url, 'https://d.it/4');
    expect(esito.giri, 1);
  });

  test('esplora: nessun risultato = nessuna pagina (ci prova il server); il tasto ferma blocca i giri', () async {
    final vuoto = NavigatoreWeb(MockClient((rq) async => http.Response('', 403)));
    expect((await EsploraWeb(vuoto, (d, g) async => fail('non doveva chiedere')).esplora('x')).pagine, isEmpty);
    final nav = NavigatoreWeb(MockClient((rq) async => rq.url.host == 'html.duckduckgo.com'
        ? http.Response(ris([('https://a.it/1', 'Uno')]), 200, headers: {'content-type': 'text/html'})
        : fail('fermata: non doveva aprire')));
    var ferma = false;
    final esito = await EsploraWeb(nav, (d, g) async {
      ferma = true;
      return {'azione': 'apri', 'id': ['R1']};
    }).esplora('x', fermata: () => ferma);
    expect(esito.pagine.single.aperta, isFalse);
  });
}
