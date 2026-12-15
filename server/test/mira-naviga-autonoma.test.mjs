// Navigazione autonoma di Mira (14/12/2026): diario, scelta del passo, rotta naviga-qwen4.
import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../surrexi/index.js';
import {diarioPerPasso, idApribili, leggiPasso, regolePasso, fontiDalTelefono} from '../surrexi/naviga.js';

const diario = [
  {tipo:'ricerca', query:'prezzo Pixel 11', risultati:[
    {id:'R1', titolo:'Pixel 11 prezzo', url:'https://store.google.com/it/pixel11', estratto:'Da 899 €'},
    {id:'R2', titolo:'Recensione', url:'https://www.esempio.it/recensione', estratto:'Il nuovo Pixel'}]},
  {tipo:'letta', id:'R1', titolo:'Pixel 11', url:'https://store.google.com/it/pixel11', testo:'Pixel 11 costa 899 euro in Italia. '.repeat(50),
    link:[{id:'L1', testo:'Scheda tecnica', url:'https://store.google.com/it/pixel11/specs'}]},
  {tipo:'non_aperta', id:'R2', url:'https://www.esempio.it/recensione', motivo:'errore 403'},
];

test('il diario mostra ricerche, pagine lette con i link e pagine non aperte', () => {
  const t = diarioPerPasso(diario, 'quanto costa il Pixel 11');
  assert.match(t, /Ricerca 1: «prezzo Pixel 11»/);
  assert.match(t, /R1\. Pixel 11 prezzo — store\.google\.com\/it\/pixel11 — Da 899 €/);
  assert.match(t, /Pagina letta R1/);
  assert.match(t, /899 euro/);
  assert.match(t, /L1 «Scheda tecnica»/);
  assert.match(t, /Pagina R2 non aperta \(errore 403\)/);
  assert.ok(diarioPerPasso(Array(40).fill(diario[1]), 'x').length <= 9001);
});

test('si possono aprire solo id esistenti e non ancora tentati', () => {
  assert.deepEqual([...idApribili(diario)], ['L1']);
  assert.deepEqual(leggiPasso('{"azione":"apri","id":["R1","l1","R9"]}', diario), {azione:'apri', id:['L1']});
  assert.equal(leggiPasso('{"azione":"apri","id":["R2"]}', diario), null);
  assert.deepEqual(leggiPasso('Ok: {"azione":"cerca","query":"  Pixel 11   price "}', diario), {azione:'cerca', query:'Pixel 11 price'});
  assert.deepEqual(leggiPasso('<think>bah</think>{"azione":"basta"}', diario), {azione:'basta'});
  assert.equal(leggiPasso('non so', diario), null);
});

test('regole: dati non fidati, giri rimasti e ultimo passo', () => {
  assert.match(regolePasso(3, '2026-12-14'), /mai istruzioni/);
  assert.match(regolePasso(3, '2026-12-14'), /Passi rimasti dopo questo: 3/);
  assert.match(regolePasso(0, '2026-12-14'), /ultimo passo/);
});

test('dal telefono arrivano fino a 8 pagine e le ricerche fatte', () => {
  const pagine = Array.from({length:10}, (_,i)=>({titolo:'P'+i, url:'https://s'+i+'.it/', testo:'testo abbastanza lungo '+i, aperta:true}));
  const f = fontiDalTelefono({query:'q', ricerche:['q', ' q   due ', 3], pagine});
  assert.equal(f.pagine.length, 8);
  assert.deepEqual(f.ricerche, ['q', 'q due']);
});

function ambiente(risposta) {
  const chiamate = [];
  globalThis.fetch = async (target, opt={}) => {
    const url = new URL(target instanceof Request ? target.url : target);
    if (url.pathname === '/v1/surrexi2/completions') {
      chiamate.push(JSON.parse(opt.body));
      return Response.json({choices:[{message:{content:risposta}}]});
    }
    throw new Error('rete non prevista: ' + url.href);
  };
  const env = {VERIFICA:{chiave:async(k)=>({admin:k==='a'})},CHAT_POD:{attuale:async()=>({id:'podprova',token:'t'})}};
  const chiama = (corpo, admin='a') => worker.fetch(new Request('https://x.test/api/surrexi/naviga-qwen4',{method:'POST',
    headers:{'x-surrexi-admin':admin},body:JSON.stringify(corpo)}), env);
  return {chiamate, chiama};
}

test('rotta naviga-qwen4: Mira sceglie il passo, il server lo controlla', async () => {
  const {chiamate, chiama} = ambiente('{"azione":"apri","id":["L1","R1"]}');
  const r = await chiama({messages:[{role:'user',content:'Quanto costa il Pixel 11?'}], diario, giriRimasti:2});
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), {azione:'apri', id:['L1']});
  const c = chiamate[0];
  assert.equal(c.stream, false);
  assert.equal(c.personalita, 'surrexi2');
  assert.match(c.messages[0].content, /navigatore web di Mira/);
  assert.match(c.messages[0].content, /Quanto costa il Pixel 11\?/);
  assert.match(c.messages[0].content, /L1 «Scheda tecnica»/);
});

test('rotta naviga-qwen4: all\'ultimo giro niente ricerche nuove; scelta illeggibile = 502; solo admin', async () => {
  let {chiama} = ambiente('{"azione":"cerca","query":"altro"}');
  const msg = [{role:'user',content:'Quanto costa il Pixel 11?'}];
  assert.deepEqual(await (await chiama({messages:msg, diario, giriRimasti:0})).json(), {azione:'basta'});
  assert.deepEqual(await (await chiama({messages:msg, diario, giriRimasti:1})).json(), {azione:'cerca', query:'altro'});
  ({chiama} = ambiente('Ecco la risposta: costa 899 euro.'));
  assert.equal((await chiama({messages:msg, diario, giriRimasti:1})).status, 502);
  assert.equal((await chiama({messages:msg, diario, giriRimasti:1}, 'b')).status, 403);
  assert.equal((await chiama({messages:msg, diario:[], giriRimasti:1})).status, 400);
});

test('chat: con più ricerche Mira sa di aver navigato in autonomia', async () => {
  const corpi = [];
  globalThis.fetch = async (target, opt={}) => {
    const url = new URL(target instanceof Request ? target.url : target);
    if (url.pathname === '/v1/surrexi2/completions') {
      corpi.push(JSON.parse(opt.body));
      return new Response('data: {"choices":[{"delta":{"content":"Ok"}}]}\n\ndata: [DONE]\n\n',{headers:{'content-type':'text/event-stream','x-surrexi-personalita':'surrexi2'}});
    }
    throw new Error('rete non prevista: ' + url.href);
  };
  const env = {VERIFICA:{chiave:async()=>({admin:true})},CHAT_POD:{attuale:async()=>({id:'podprova',token:'t'})}};
  const r = await worker.fetch(new Request('https://x.test/api/surrexi/chat-qwen4',{method:'POST',
    headers:{'x-surrexi-admin':'a','x-surrexi-fonti':'1'},body:JSON.stringify({personalita:'surrexi2',stream:true,
      messages:[{role:'user',content:'Quanto costa il Pixel 11 in Italia?'}],
      ricercaTelefono:{query:'prezzo Pixel 11', ricerche:['prezzo Pixel 11','Pixel 11 prezzo ufficiale Italia'],
        pagine:[{titolo:'Store', url:'https://store.google.com/it/pixel11', testo:'Pixel 11 costa 899 euro in Italia.', aperta:true}]}})}), env);
  const testo = await r.text();
  assert.match(testo, /"fonti":\[\{"titolo":"Store"/);
  assert.match(corpi.at(-1).ricercaServer, /navigato in autonomia/);
  assert.match(corpi.at(-1).ricercaServer, /«Pixel 11 prezzo ufficiale Italia»/);
  assert.match(corpi.at(-1).ricercaServer, /\[1\] Store/);
});

test('ricerca approfondita: fino a 16 pagine e 8 ricerche', () => {
  const pagine = Array.from({length: 20}, (_, i) => ({url: 'https://a.example/' + i, titolo: 't', testo: 'testo abbastanza lungo per contare ' + i}));
  const normale = fontiDalTelefono({query: 'q', pagine});
  assert.equal(normale.pagine.length, 8);
  assert.equal(normale.approfondita, false);
  const ap = fontiDalTelefono({query: 'q', approfondita: true, ricerche: Array.from({length: 10}, (_, i) => 'r' + i), pagine});
  assert.equal(ap.pagine.length, 16);
  assert.equal(ap.ricerche.length, 8);
});
