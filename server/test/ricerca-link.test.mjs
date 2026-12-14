// Fonti cliccabili, lettura dei link incollati (con blocco SSRF) e decisione
// rapida del modello su quando cercare. Tutta la rete è simulata.
import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../surrexi/index.js';

const env = (extra={}) => ({VERIFICA:{chiave:async()=>({admin:true})},CHAT_POD:{attuale:async()=>({id:'podprova',token:'t'})},...extra});
const chiedi = (testo, {fonti=true, ricerca=true, stream=true, storia=[]}={}) => worker.fetch(new Request('https://x.test/api/surrexi/chat-qwen4',{
  method:'POST', headers:{'x-surrexi-admin':'a', ...(fonti?{'x-surrexi-fonti':'1'}:{}), ...(ricerca?{}:{'x-surrexi-ricerca':'0'})},
  body:JSON.stringify({personalita:'surrexi2',stream,messages:[...storia,{role:'user',content:testo}]}),
}), env());

function rete({decisione='{"cerca":false}', dns={}, pagine={}}={}) {
  const log = {pod:[], decisioni:[], pagine:[], wiki:[]};
  return [log, async (target, opt={}) => {
    const url = new URL(target instanceof Request ? target.url : target);
    if (url.pathname === '/v1/surrexi2/completions') {
      const corpo = JSON.parse(opt.body);
      if (corpo.decisioneRicerca) { log.decisioni.push(corpo); return Response.json({choices:[{message:{content:decisione}}]},{headers:{'x-surrexi-personalita':'surrexi2'}}); }
      log.pod.push(corpo);
      if (corpo.stream) return new Response('data: {"choices":[{"delta":{"content":"Ciao"}}]}\n\ndata: [DONE]\n\n',{headers:{'content-type':'text/event-stream','x-surrexi-personalita':'surrexi2'}});
      return Response.json({choices:[{message:{content:'Ciao'}}]},{headers:{'x-surrexi-personalita':'surrexi2'}});
    }
    if (url.host === 'cloudflare-dns.com') {
      const nome = url.searchParams.get('name'), tipo = url.searchParams.get('type');
      const ip = (dns[nome]||['93.184.215.14']).filter(x => tipo==='A' ? !x.includes(':') : x.includes(':'));
      return Response.json({Answer: ip.map(data=>({type:tipo==='A'?1:28,data}))});
    }
    if (url.host === 'it.wikipedia.org') {
      log.wiki.push(url.searchParams.get('gsrsearch'));
      // La voce ha nel titolo le parole cercate: quelle fuori tema vengono scartate.
      return Response.json({query:{pages:[{title:'Voce '+url.searchParams.get('gsrsearch'),fullurl:'https://it.wikipedia.org/wiki/Voce',extract:'Testo della voce di prova'}]}});
    }
    new Headers(opt.headers);  // come la fetch vera: intestazioni solo ASCII
    log.pagine.push(url.href);
    const p = pagine[url.href];
    if (!p) throw new Error('rete reale non consentita: '+url.href);
    return typeof p === 'function' ? p() : p;
  }];
}

test('i link verso indirizzi interni o privati non vengono mai scaricati', async t => {
  const vietati = ['http://127.0.0.1/','http://2130706433/','http://0x7f.1/','http://[::1]/','http://[::ffff:127.0.0.1]/',
    'http://169.254.169.254/latest/meta-data/','http://10.0.0.5/','http://192.168.1.1/','http://localhost:8000/','http://pod.local/',
    'https://abc-8000.proxy.runpod.net/','https://esempio.it:8443/','http://utente:pw@esempio.it/','http://metadata.google.internal/',
    'http://ribalta.esempio.it/'];
  const [log, f] = rete({dns:{'ribalta.esempio.it':['10.1.2.3']}});
  t.mock.method(globalThis,'fetch',f);
  for (const u of vietati) {
    const r = await chiedi('Riassumi questa pagina '+u);
    assert.equal(r.status,200,u);
    assert.match(log.pod.at(-1).ricercaServer,/non è riuscito a leggere il link/,u);
  }
  assert.deepEqual(log.pagine,[]);
});

test('un redirect verso un indirizzo privato viene bloccato', async t => {
  const [log, f] = rete({pagine:{'https://esempio.it/vai':new Response(null,{status:302,headers:{location:'http://127.0.0.1:8086/v1/models'}})}});
  t.mock.method(globalThis,'fetch',f);
  await chiedi('cosa dice https://esempio.it/vai?');
  assert.deepEqual(log.pagine,['https://esempio.it/vai']);
  assert.match(log.pod[0].ricercaServer,/porta non consentita|indirizzo privato/);
});

test('un link pubblico viene letto e diventa una fonte cliccabile', async t => {
  const html = '<html><head><title>Titolo &amp; prova</title><script>rubami()</script></head><body><nav>menu</nav><article><h1>Notizia</h1><p>'+
    'Il comune ha approvato il nuovo piano dei trasporti con 12 linee. '.repeat(20)+'</p></article><footer>piede</footer></body></html>';
  const [log, f] = rete({pagine:{'https://giornale.esempio.it/articolo':new Response(html,{headers:{'content-type':'text/html; charset=utf-8'}})}});
  t.mock.method(globalThis,'fetch',f);
  const r = await chiedi('Riassumimi https://giornale.esempio.it/articolo.');
  const corpo = await r.text();
  const primo = JSON.parse(corpo.split('\n\n')[0].slice(6));
  assert.deepEqual(primo,{fonti:[{titolo:'Titolo & prova',url:'https://giornale.esempio.it/articolo'}]});
  const ricerca = log.pod[0].ricercaServer;
  assert.match(ricerca,/12 linee/);
  assert.doesNotMatch(ricerca,/rubami|menu|piede/);
  assert.equal(log.decisioni.length,0);
});

test('con la ricerca spenta il link non viene scaricato', async t => {
  const [log, f] = rete();
  t.mock.method(globalThis,'fetch',f);
  await chiedi('leggi https://esempio.it/x',{ricerca:false});
  assert.deepEqual(log.pagine,[]);
  assert.match(log.pod[0].ricercaServer,/spenta/);
});

test('il modello decide di cercare e la query passa al motore di ricerca', async t => {
  const [log, f] = rete({decisione:'{"cerca":true,"query":"prezzo iPhone 18 Pro Italia"}'});
  t.mock.method(globalThis,'fetch',f);
  const r = await chiedi('e quanto costa in Italia?',{storia:[
    {role:'user',content:'Dati storici. voci_personali: Mi chiamo Quercia'},{role:'assistant',content:'Contesto ricevuto.'},
    {role:'user',content:'parlami del nuovo iPhone 18 Pro'},{role:'assistant',content:'È il nuovo telefono di Apple.'}]});
  assert.equal(log.decisioni.length,1);
  const domanda = log.decisioni[0].messages[0].content;
  assert.match(domanda,/iPhone 18 Pro/);
  assert.doesNotMatch(domanda,/Quercia/);
  assert.equal(log.decisioni[0].max_tokens,48);
  assert.deepEqual(log.wiki.filter(Boolean),['prezzo iPhone 18 Pro Italia']);
  assert.match(log.pod[0].ricercaServer,/Testo della voce/);
  assert.match(await r.text(),/^data: \{"fonti":\[\{"titolo":"Voce prezzo iPhone 18 Pro Italia","url":"https:\/\/it.wikipedia.org\/wiki\/Voce"\}\]\}/);
});

test('se il modello dice di non cercare, nessuna ricerca', async t => {
  const [log, f] = rete({decisione:'{"cerca":false}'});
  t.mock.method(globalThis,'fetch',f);
  await chiedi('qual è la differenza tra un\'ape e una vespa?');
  assert.equal(log.decisioni.length,1);
  assert.deepEqual(log.wiki.filter(Boolean),[]);
  assert.equal(log.pod[0].ricercaServer,undefined);
});

test('messaggi ovvi non costano il passaggio del modello', async t => {
  const [log, f] = rete();
  t.mock.method(globalThis,'fetch',f);
  for (const m of ['ciao!','grazie mille','traduci in inglese: buongiorno a tutti','scrivi una poesia sul mare','scrivimi una breve poesia sul mare'])
    await chiedi(m);
  assert.equal(log.decisioni.length,0);
  assert.deepEqual(log.wiki.filter(Boolean),[]);
});

test('se la decisione fallisce si torna alle regole a parole chiave', async t => {
  const [log, f] = rete({decisione:'non so'});
  t.mock.method(globalThis,'fetch',f);
  await chiedi('qual è la classifica della serie A oggi?');
  assert.equal(log.decisioni.length,1);
  assert.deepEqual(log.wiki.filter(Boolean),['qual è la classifica della serie A oggi?']);
});

test('le app vecchie ricevono ancora le fonti come testo', async t => {
  const [, f] = rete({decisione:'{"cerca":true,"query":"campionato vincitore"}'});
  t.mock.method(globalThis,'fetch',f);
  const r = await chiedi('qual è la classifica della serie A oggi?',{fonti:false,stream:false});
  const j = await r.json();
  assert.match(j.choices[0].message.content,/^Fonti trovate sul web:\n• https:\/\/it.wikipedia.org\/wiki\/Voce/);
  assert.equal(j.fonti,undefined);
  const [, g] = rete({decisione:'{"cerca":true,"query":"campionato vincitore"}'});
  t.mock.method(globalThis,'fetch',g);
  const n = await (await chiedi('qual è la classifica della serie A oggi?',{stream:false})).json();
  assert.equal(n.choices[0].message.content,'Ciao');
  assert.deepEqual(n.fonti,[{titolo:'Voce campionato vincitore',url:'https://it.wikipedia.org/wiki/Voce'}]);
});
