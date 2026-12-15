import test from 'node:test';
import assert from 'node:assert/strict';
import {numero, prezzi, valuta, voceValida, sorvegliaDO, MAX_VOCI} from '../surrexi/sorveglia.js';

test('numeri e prezzi in euro', () => {
  assert.equal(numero('1.299,00'), 1299);
  assert.equal(numero('59.90'), 59.9);
  assert.equal(numero('2.500'), 2500);
  assert.deepEqual(prezzi('Prima 79,90 € ora € 59,90 e spedizione 4.99 EUR; 1.299,00 euro'), [79.9, 59.9, 4.99, 1299]);
  assert.deepEqual(prezzi('nessun prezzo qui, solo 42 pezzi'), []);
});

test('prezzo: avvisa una volta sola sotto la soglia', async () => {
  const v = {url: 'https://negozio.example/p', modo: 'prezzo', soglia: 60};
  let r = await valuta(v, 'Prezzo 79,90 €');
  assert.equal(r.avviso, null); assert.equal(r.stato.valore, 79.9);
  r = await valuta({...v, stato: r.stato}, 'Offerta 55,00 €');
  assert.match(r.avviso.titolo, /Prezzo sceso/); assert.match(r.avviso.corpo, /55/);
  r = await valuta({...v, stato: r.stato}, 'Offerta 54,00 €');
  assert.equal(r.avviso, null, 'niente doppioni finché resta sotto');
  r = await valuta({...v, stato: r.stato}, 'Prezzo 70 €');
  r = await valuta({...v, stato: r.stato}, 'Prezzo 50 €');
  assert.ok(r.avviso, 'riscende: nuovo avviso');
});

test('parola: avvisa quando compare', async () => {
  const v = {url: 'https://x.example', modo: 'parola', parola: 'Disponibile'};
  let r = await valuta(v, 'Esaurito');
  assert.equal(r.avviso, null);
  r = await valuta({...v, stato: r.stato}, 'Ora DISPONIBILE in negozio');
  assert.match(r.avviso.corpo, /Disponibile/);
});

test('cambia: ignora le cifre, avvisa al massimo ogni 6 ore', async () => {
  const v = {url: 'https://x.example', modo: 'cambia'};
  let r = await valuta(v, 'Notizie alle 10:30', 0);
  assert.equal(r.avviso, null);
  r = await valuta({...v, stato: r.stato}, 'Notizie alle 11:45', 1000);
  assert.equal(r.avviso, null, 'solo cifre diverse');
  r = await valuta({...v, stato: r.stato}, 'Notizie nuove alle 11:45', 7 * 3600e3);
  assert.ok(r.avviso);
  r = await valuta({...v, stato: r.stato}, 'Altre notizie', 8 * 3600e3);
  assert.equal(r.avviso, null);
});

test('voce valida', () => {
  assert.equal(voceValida({url: 'ftp://x'}), null);
  assert.equal(voceValida({url: 'https://x.example', modo: 'prezzo'}), null);
  assert.equal(voceValida({url: 'https://x.example', modo: 'parola', parola: 'a'}), null);
  assert.deepEqual(voceValida({url: 'https://x.example/a', modo: 'prezzo', soglia: '50'}), {url: 'https://x.example/a', modo: 'prezzo', nome: 'x.example', soglia: 50});
  assert.equal(voceValida({url: 'https://x.example', modo: 'strano'}).modo, 'cambia');
});

test('archivio: aggiungi, limite, togli', async () => {
  const m = new Map();
  const st = {get: async k => m.get(k), put: async (k, v) => { m.set(k, v); }};
  const {id} = await sorvegliaDO.aggiungi(st, {url: 'https://a.example', modo: 'cambia'});
  await sorvegliaDO.aggiungi(st, {url: 'https://a.example', modo: 'cambia'});
  assert.equal((await sorvegliaDO.elenco(st)).length, 1, 'stessa pagina e modo: sostituita');
  for (let i = 0; i < MAX_VOCI - 1; i++) await sorvegliaDO.aggiungi(st, {url: 'https://b.example/' + i, modo: 'cambia'});
  assert.ok((await sorvegliaDO.aggiungi(st, {url: 'https://c.example', modo: 'cambia'})).errore);
  const l = await sorvegliaDO.elenco(st);
  await sorvegliaDO.aggiorna(st, l[1].id, {ultimo: 5});
  assert.equal((await sorvegliaDO.elenco(st))[1].stato.ultimo, 5);
  await sorvegliaDO.togli(st, l[1].id);
  assert.equal((await sorvegliaDO.elenco(st)).length, MAX_VOCI - 1);
  void id;
});
