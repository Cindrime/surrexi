// Navigazione web di Mira (14/12/2026): risultati di DuckDuckGo, notizie RSS,
// passaggi utili delle pagine, pagine lette dal telefono. Rete simulata.
import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../surrexi/index.js';
import {risultatiDuck, notizieDaRss, passaggiRilevanti, fontiDalTelefono, fontiNumerate} from '../surrexi/naviga.js';

const env = () => ({VERIFICA:{chiave:async()=>({admin:true})},CHAT_POD:{attuale:async()=>({id:'podprova',token:'t'})}});
const chiama = (rotta, corpo) => worker.fetch(new Request('https://x.test'+rotta,{method:'POST',
  headers:{'x-surrexi-admin':'a','x-surrexi-fonti':'1'},body:JSON.stringify(corpo)}), env());
function rete({decisione='{"cerca":false}', pagine={}}={}) {
  const log = {pod:[], decisioni:[], altro:[]};
  return [log, async (target, opt={}) => {
    const url = new URL(target instanceof Request ? target.url : target);
    if (url.pathname === '/v1/surrexi2/completions') {
      const corpo = JSON.parse(opt.body);
      if (corpo.decisioneRicerca) { log.decisioni.push(corpo); return Response.json({choices:[{message:{content:decisione}}]}); }
      log.pod.push(corpo);
      return new Response('data: {"choices":[{"delta":{"content":"Ok"}}]}\n\ndata: [DONE]\n\n',{headers:{'content-type':'text/event-stream','x-surrexi-personalita':'surrexi2'}});
    }
    if (url.host === 'cloudflare-dns.com') return Response.json({Answer:[{type:1,data:'93.184.215.14'}]});
    log.altro.push(url.href);
    const p = pagine[url.host] ?? pagine[url.href];
    if (!p) return new Response('no', {status:404});
    return typeof p === 'function' ? p() : p.clone();
  }];
}

const DUCK = `<div class="result results_links result--ad"><a class="result__a" href="https://duckduckgo.com/y.js?ad=1">Pubblicità</a></div>
<div class="result results_links"><h2><a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fesempio.it%2Fprezzo&amp;rut=x">Prezzo &amp; novità</a></h2>
<a class="result__snippet" href="x">Il prezzo è <b>1.299 €</b>.</a></div>
<div class="result results_links"><a class="result__a" href="https://altro.it/pagina">Altro</a><div class="result__snippet">Estratto</div></div>`;

test('DuckDuckGo: salta le pubblicità e decodifica i link', () => {
  assert.deepEqual(risultatiDuck(DUCK), [
    {titolo:'Prezzo & novità', url:'https://esempio.it/prezzo', testo:'Il prezzo è 1.299 €.'},
    {titolo:'Altro', url:'https://altro.it/pagina', testo:'Estratto'}]);
});

test('notizie RSS con fonte e data', () => {
  const xml = '<rss><channel><item><title>Borsa in rialzo - ANSA</title><link>https://news.google.com/rss/articles/abc</link>' +
    '<pubDate>Sun, 14 Dec 2026 08:00:00 GMT</pubDate><source url="https://www.ansa.it">ANSA</source></item></channel></rss>';
  const [n] = notizieDaRss(xml);
  assert.equal(n.titolo, 'ANSA: Borsa in rialzo');
  assert.equal(n.url, 'https://news.google.com/rss/articles/abc');
  assert.match(n.testo, /di ANSA del 2026-12-14 08:00 UTC/);
});

test('dai testi lunghi tiene inizio e passaggi con le parole della domanda', () => {
  const riempitivo = Array.from({length:80}, (_,i)=>'Frase di riempimento numero qualsiasi che non c\'entra nulla, riga '+i+'.').join('\n');
  const t = 'Titolo della pagina sul telefono\n' + riempitivo + '\nIl prezzo del Pixel 11 in Italia è di 899 euro.\n' + riempitivo;
  const out = passaggiRilevanti(t, 'prezzo Pixel 11', 1200);
  assert.ok(out.length <= 1400);
  assert.match(out, /^Titolo della pagina/);
  assert.match(out, /899 euro/);
  assert.match(out, /\[…\]/);
});

test('pagine dal telefono: solo http(s), niente credenziali, limiti', () => {
  const f = fontiDalTelefono({query:' meteo  ', pagine:[
    {titolo:'A', url:'https://a.it/', testo:'x'.repeat(9000), aperta:true},
    {titolo:'B', url:'javascript:alert(1)', testo:'testo abbastanza lungo qui'},
    {titolo:'C', url:'https://u:p@c.it/', testo:'testo abbastanza lungo qui'},
    {titolo:'D', url:'https://d.it/', testo:'corto'}]});
  assert.equal(f.query, 'meteo');
  assert.equal(f.pagine.length, 1);
  assert.equal(f.pagine[0].testo.length, 6000);
  assert.equal(fontiDalTelefono({query:null}).nessuna, true);
  assert.equal(fontiDalTelefono('x'), null);
});

test('fonti numerate per Mira entro il limite', () => {
  const testo = fontiNumerate([{titolo:'A',url:'https://a.it/',testo:'a '.repeat(5000),aperta:true},{titolo:'B',url:'https://b.it/',testo:'b'}], 'a', 3000);
  assert.match(testo, /^\[1\] A — https:\/\/a\.it\/ \(pagina letta\)/);
  assert.match(testo, /\[2\] B — https:\/\/b\.it\/ \(solo estratto\)\nb$/);
  assert.ok(testo.length < 3400);
});

test('la chat usa le pagine lette dal telefono senza cercare dal server', async t => {
  const [log, f] = rete();
  t.mock.method(globalThis,'fetch',f);
  const r = await chiama('/api/surrexi/chat-qwen4', {personalita:'surrexi2',stream:true,
    messages:[{role:'user',content:'quanto costa il Pixel 11 oggi?'}],
    ricercaTelefono:{query:'prezzo Pixel 11', pagine:[{titolo:'Negozio',url:'https://negozio.it/pixel',testo:'Il Pixel 11 costa 899 euro da oggi.',aperta:true}]}});
  assert.equal(log.decisioni.length, 0);
  assert.deepEqual(log.altro, []);
  assert.equal(log.pod[0].ricercaTelefono, undefined);
  assert.match(log.pod[0].ricercaServer, /\[1\] Negozio — https:\/\/negozio\.it\/pixel \(pagina letta\)\nIl Pixel 11 costa 899 euro/);
  assert.match(log.pod[0].ricercaServer, /cita la fonte con il suo numero/);
  assert.match(await r.text(), /^data: \{"fonti":\[\{"titolo":"Negozio","url":"https:\/\/negozio\.it\/pixel","passo":"Il Pixel 11 costa 899 euro da oggi\.","parole":\["pixel"\]\}\]\}/);
});

test('se il telefono ha deciso di non cercare, il server non cerca', async t => {
  const [log, f] = rete({decisione:'{"cerca":true,"query":"x"}'});
  t.mock.method(globalThis,'fetch',f);
  await chiama('/api/surrexi/chat-qwen4', {personalita:'surrexi2',stream:true,
    messages:[{role:'user',content:'qual è la differenza tra un ape e una vespa?'}], ricercaTelefono:{query:null}});
  assert.equal(log.decisioni.length, 0);
  assert.equal(log.pod[0].ricercaServer, undefined);
});

test('dal server: cerca, apre le prime pagine e ne passa il testo', async t => {
  const html = '<html><head><title>Pagina vera</title></head><body><main>' +
    '<p>Questo è il paragrafo principale della pagina, con il prezzo aggiornato del prodotto: 1.299 euro dal 14 dicembre.</p>'.repeat(6) + '</main></body></html>';
  const [log, f] = rete({decisione:'{"cerca":true,"query":"prezzo prodotto"}', pagine:{
    'html.duckduckgo.com': new Response(DUCK),
    'esempio.it': new Response(html,{headers:{'content-type':'text/html; charset=utf-8'}}),
  }});
  t.mock.method(globalThis,'fetch',f);
  await chiama('/api/surrexi/chat-qwen4', {personalita:'surrexi2',stream:true, messages:[{role:'user',content:'quanto costa il prodotto oggi?'}]});
  assert.ok(log.altro.includes('https://esempio.it/prezzo'));
  assert.match(log.pod[0].ricercaServer, /\[1\] Pagina vera — https:\/\/esempio\.it\/prezzo \(pagina letta\)\nQuesto è il paragrafo principale/);
  assert.match(log.pod[0].ricercaServer, /\[2\] Altro — https:\/\/altro\.it\/pagina \(solo estratto\)\nEstratto/);
});

test('decisione per il telefono: query, link, dati pratici', async t => {
  const [, f] = rete({decisione:'{"cerca":true,"query":"prezzo Pixel 11 Italia"}'});
  t.mock.method(globalThis,'fetch',f);
  const q = await (await chiama('/api/surrexi/cerca-qwen4', {messages:[{role:'user',content:'quanto costa il Pixel 11 in Italia?'}]})).json();
  assert.deepEqual(q, {query:'prezzo Pixel 11 Italia'});
  const l = await (await chiama('/api/surrexi/cerca-qwen4', {messages:[{role:'user',content:'riassumi https://esempio.it/a.'}]})).json();
  assert.deepEqual(l, {query:null, link:'https://esempio.it/a'});
  const c = await (await chiama('/api/surrexi/cerca-qwen4', {messages:[{role:'user',content:'ciao come stai'}]})).json();
  assert.equal(c.query, null);
});

test('le voci di Wikipedia fuori tema non diventano fonti', async t => {
  const [log, f] = rete({decisione:'{"cerca":true,"query":"meteo Milano domani"}', pagine:{
    'it.wikipedia.org': () => Response.json({query:{pages:[{title:'TG2',fullurl:'https://it.wikipedia.org/wiki/TG2',extract:'Testata giornalistica della Rai'}]}}),
  }});
  t.mock.method(globalThis,'fetch',f);
  await chiama('/api/surrexi/chat-qwen4', {personalita:'surrexi2',stream:true, messages:[{role:'user',content:'cosa dicono le notizie sul traffico a Milano?'}]});
  assert.doesNotMatch(log.pod[0].ricercaServer || '', /TG2/);
  assert.ok(!log.altro.includes('https://it.wikipedia.org/wiki/TG2'));
});

test('le notizie si cercano senza date e nella lingua di chi scrive', async t => {
  const {queryNotizie} = await import('../surrexi/naviga.js');
  assert.equal(queryNotizie('ultime notizie governo italiano oggi 14 dicembre 2026'), 'notizie governo italiano');
  const [log, f] = rete({decisione:'{"cerca":true,"query":"Artemis NASA announcement December 2026"}'});
  t.mock.method(globalThis,'fetch',f);
  await chiama('/api/surrexi/chat-qwen4', {personalita:'surrexi2',stream:true, messages:[{role:'user',content:'What did NASA announce this week about Artemis?'}]});
  const news = log.altro.find(u => u.includes('news.google.com'));
  assert.match(news, /q=Artemis\+NASA\+announcement\+December&hl=en-US/);
});

test('se chi scrive chiede di cercare, si cerca anche se il filtro dice no', async t => {
  const [, f] = rete({decisione:'{"cerca":false}'});
  t.mock.method(globalThis,'fetch',f);
  const q = await (await chiama('/api/surrexi/cerca-qwen4', {messages:[{role:'user',content:'Come si usa AbortSignal.timeout in JavaScript? Cerca la documentazione'}]})).json();
  assert.equal(q.query, 'Come si usa AbortSignal.timeout in JavaScript?');
});
