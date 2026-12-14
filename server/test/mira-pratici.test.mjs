// Meteo (Open-Meteo) e cambi (BCE) per Mira, 6/12/2026.
import assert from 'node:assert/strict';
import test from 'node:test';
import {domandaMeteo, domandaCambio, leggiBce, datiPratici} from '../surrexi/pratici.js';
import worker from '../surrexi/index.js';

const BCE = `<Cube time='2026-12-04'><Cube currency='USD' rate='1.1650'/><Cube currency='RON' rate='5.0900'/><Cube currency='GBP' rate='0.8800'/></Cube>`;
const GEO = {results: [{name: 'Torino', admin1: 'Piemonte', country: 'Italia', latitude: 45.07, longitude: 7.69}]};
const PREV = {timezone: 'Europe/Rome', current: {time: '2026-12-06T15:00', temperature_2m: 6.1, apparent_temperature: 3.9, relative_humidity_2m: 70, weather_code: 3, wind_speed_10m: 8, precipitation: 0},
  daily: {time: ['2026-12-06', '2026-12-07'], weather_code: [3, 61], temperature_2m_min: [1, 2], temperature_2m_max: [7, 8], precipitation_probability_max: [10, 80], precipitation_sum: [0, 6.2], wind_speed_10m_max: [12, 20]}};

function finto(t) {
  const chiamate = [];
  t.mock.method(globalThis, 'fetch', async (url, opz) => {
    const u = String(url?.url ?? url);
    chiamate.push({u, opz});
    if (u.includes('geocoding-api')) return Response.json(GEO);
    if (u.includes('api.open-meteo.com')) return Response.json(PREV);
    if (u.includes('eurofxref')) return new Response(BCE);
    if (u.includes('/v1/surrexi2/completions')) return new Response(JSON.stringify({choices: [{message: {content: 'ok'}}]}), {headers: {'content-type': 'application/json', 'x-surrexi-personalita': 'surrexi2'}});
    throw new Error('rete non prevista: ' + u);
  });
  return chiamate;
}

test('riconosce le domande sul meteo', () => {
  assert.equal(domandaMeteo('Che tempo fa domani a Torino?'), 'Torino');
  assert.equal(domandaMeteo('meteo a reggio emilia'), 'reggio emilia');
  assert.equal(domandaMeteo('che tempo fa?'), '');
  assert.equal(domandaMeteo('temperatura di ebollizione dell\'acqua'), null);
  assert.equal(domandaMeteo('Spiegami la rivoluzione francese'), null);
});

test('riconosce le domande sui cambi', () => {
  assert.deepEqual(domandaCambio('quanto valgono 100 dollari in euro?'), {importo: 100, da: 'USD', a: 'EUR'});
  assert.deepEqual(domandaCambio('converti 2.500 euro in lei romeni'), {importo: 2500, da: 'EUR', a: 'RON'});
  assert.deepEqual(domandaCambio('quanti euro sono 10 mila corone ceche'), {importo: 10000, da: 'CZK', a: 'EUR'});
  assert.equal(domandaCambio('quanto costa un iPhone in dollari'), null);
  assert.equal(leggiBce(BCE).tassi.RON, 5.09);
});

test('il cambio arriva già calcolato', async t => {
  finto(t);
  const r = await datiPratici('converti 300 euro in lei romeni');
  assert.match(r.dati, /300 EUR = 1\.?527,00 RON/);
  assert.match(r.dati, /del 2026-12-04/);
});

test('meteo: il Worker passa i dati a Mira e mostra la fonte', async t => {
  const chiamate = finto(t);
  const res = await worker.fetch(new Request('https://mira.cindrime.eu/api/surrexi/chat-qwen4', {
    method: 'POST', headers: {'x-surrexi-admin': 'chiave'},
    body: JSON.stringify({personalita: 'surrexi2', messages: [{role: 'user', content: 'Che tempo fa domani a Torino?'}]}),
  }), {VERIFICA: {chiave: async () => ({admin: true})}, CHAT_POD: {attuale: async () => ({id: 'abc123', token: 't'})}});
  const corpo = JSON.parse(await res.text());
  assert.match(corpo.choices[0].message.content, /^Fonti trovate sul web:\n• https:\/\/open-meteo\.com\//);
  const alPod = JSON.parse(chiamate.find(c => c.u.includes('completions')).opz.body);
  assert.match(alPod.ricercaServer, /Domani \(2026-12-07\): pioggia debole/);
  assert.match(alPod.ricercaServer, /domani/);
  assert.ok(new URL(chiamate[0].u).searchParams.get('name') === 'Torino');
});

test('ripasso e interprete non avviano ricerche', async t => {
  const chiamate = finto(t);
  for (const extra of [{ripasso: {nome: 'a.pdf', testo: 'x'}}, {interprete: {lingua: 'en'}}]) {
    await worker.fetch(new Request('https://mira.cindrime.eu/api/surrexi/chat-qwen4', {
      method: 'POST', headers: {'x-surrexi-admin': 'chiave'},
      body: JSON.stringify({personalita: 'surrexi2', messages: [{role: 'user', content: 'Che tempo fa domani a Torino?'}], ...extra}),
    }), {VERIFICA: {chiave: async () => ({admin: true})}, CHAT_POD: {attuale: async () => ({id: 'abc123', token: 't'})}});
  }
  assert.deepEqual(chiamate.map(c => new URL(c.u).hostname), ['abc123-8000.proxy.runpod.net', 'abc123-8000.proxy.runpod.net']);
});

test('senza città chiede quale', async t => {
  finto(t);
  assert.match((await datiPratici('che tempo fa?')).risposta, /Per quale città/);
});

test('meteo: «farà» e «pioverà» (lettere accentate a fine parola)', async () => {
  const {domandaMeteo} = await import('../surrexi/pratici.js');
  assert.equal(domandaMeteo('Che tempo farà domani a Milano?'), 'Milano');
  assert.equal(domandaMeteo('pioverà domani a Roma?'), 'Roma');
});
