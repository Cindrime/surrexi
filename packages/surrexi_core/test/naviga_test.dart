import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

const duck = '''<div class="result results_links result--ad"><a class="result__a" href="https://duckduckgo.com/y.js?ad=1">Pubblicità</a></div>
<div class="result results_links"><h2><a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fesempio.it%2Fprezzo&amp;rut=x">Prezzo &amp; novità</a></h2>
<a class="result__snippet" href="x">Il prezzo è <b>1.299 €</b>.</a></div>
<div class="result results_links"><a class="result__a" href="https://altro.it/pagina">Altro</a><div class="result__snippet">Estratto di prova abbastanza lungo</div></div>''';

void main() {
  test('DuckDuckGo: niente pubblicità, link decodificati', () {
    final r = NavigatoreWeb.risultatiDuck(duck);
    expect(r.map((p) => p.url), ['https://esempio.it/prezzo', 'https://altro.it/pagina']);
    expect(r.first.titolo, 'Prezzo & novità');
    expect(r.first.testo, 'Il prezzo è 1.299 €.');
  });

  test('Bing: link /ck/a decodificati', () {
    final cod = base64Url.encode(utf8.encode('https://sito.it/a?b=1')).replaceAll('=', '');
    final html = '<li class="b_algo"><h2><a href="https://www.bing.com/ck/a?!&amp;&amp;p=x&amp;u=a1$cod&amp;ntb=1">Titolo</a></h2><p class="b_lineclamp2">Testo breve</p></li>';
    final r = NavigatoreWeb.risultatiBing(html);
    expect(r.single.url, 'https://sito.it/a?b=1');
    expect(r.single.testo, 'Testo breve');
  });

  test('indirizzi vietati', () {
    for (final u in ['http://127.0.0.1/', 'http://[::1]/', 'http://192.168.1.1/', 'http://localhost/', 'http://pod.local/',
        'ftp://a.it/', 'https://a.it:8443/', 'http://u:p@a.it/', 'https://abc-8000.proxy.runpod.net/', 'http://2130706433/']) {
      expect(NavigatoreWeb.motivoVietato(Uri.parse(u)), isNotNull, reason: u);
    }
    expect(NavigatoreWeb.motivoVietato(Uri.parse('https://www.ansa.it/notizie')), isNull);
    expect(NavigatoreWeb.indirizzoPrivato(InternetAddress('::ffff:10.0.0.1')), isTrue);
    expect(NavigatoreWeb.indirizzoPrivato(InternetAddress('93.184.215.14')), isFalse);
  });

  test('apre la pagina, segue il redirect pubblico e blocca quello privato', () async {
    final html = '<html><head><title>Pagina</title></head><body><main>${'<p>Paragrafo principale della pagina con il prezzo: 1.299 euro dal 14 dicembre.</p>' * 8}</main></body></html>';
    final chiesti = <String>[];
    final nav = NavigatoreWeb(MockClient((rq) async {
      chiesti.add(rq.url.toString());
      expect(rq.headers.keys.map((k) => k.toLowerCase()), isNot(contains('cookie')));
      return switch (rq.url.path) {
        '/vai' => http.Response('', 302, headers: {'location': '/pagina'}),
        '/privato' => http.Response('', 302, headers: {'location': 'http://127.0.0.1/'}),
        _ => http.Response(html, 200, headers: {'content-type': 'text/html; charset=utf-8'}),
      };
    }))..risolvi = (h) async => [InternetAddress('93.184.215.14')];
    final p = await nav.apri('https://esempio.it/vai');
    expect(p.aperta, isTrue);
    expect(p.titolo, 'Pagina');
    expect(p.url, 'https://esempio.it/pagina');
    expect(p.testo, contains('1.299 euro'));
    await expectLater(nav.apri('https://esempio.it/privato'), throwsA('indirizzo privato'));
    expect(chiesti, isNot(contains('http://127.0.0.1/')));
  });

  test('un nome che risolve a un indirizzo privato non si apre', () async {
    final nav = NavigatoreWeb(MockClient((rq) async => fail('non doveva scaricare')))
      ..risolvi = (h) async => [InternetAddress('10.1.2.3')];
    await expectLater(nav.apri('https://ribalta.esempio.it/'), throwsA('indirizzo privato'));
  });

  test('naviga: cerca, apre le prime pagine, tiene gli estratti delle altre', () async {
    final html = '<html><head><title>Letta</title></head><body>${'<p>Testo lungo della pagina letta davvero dal telefono, con dati utili.</p>' * 10}</body></html>';
    final nav = NavigatoreWeb(MockClient((rq) async {
      if (rq.url.host == 'html.duckduckgo.com') return http.Response(duck, 200, headers: {'content-type': 'text/html; charset=utf-8'});
      if (rq.url.host == 'altro.it') return http.Response('', 403);
      return http.Response(html, 200, headers: {'content-type': 'text/html'});
    }))..risolvi = (h) async => [InternetAddress('93.184.215.14')];
    final stati = <String>[];
    final p = await nav.naviga('prezzo', stato: stati.add);
    expect(p.first.aperta, isTrue);
    expect(p.first.url, 'https://esempio.it/prezzo');
    expect(p.last.aperta, isFalse);
    expect(p.last.testo, 'Estratto di prova abbastanza lungo');
    expect(stati.single, 'Mira legge 2 pagine…');
  });
}
