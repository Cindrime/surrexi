// Fonte a portata di click (14/12/2026): per ogni fonte il server manda il passo usato.
import assert from 'node:assert/strict';
import test from 'node:test';
import {passoUsato} from '../surrexi/naviga.js';

const PAGINA = 'Il Colosseo è un anfiteatro di Roma. Fu inaugurato nell\'anno 80 dopo Cristo sotto Tito. ' +
  'Il biglietto intero costa 18 euro e comprende anche il Foro Romano. Gli orari cambiano con le stagioni.';

test('il passo è la frase che risponde alla domanda, con le parole trovate', () => {
  const r = passoUsato(PAGINA, 'quanto costa il biglietto del Colosseo');
  assert.equal(r.esatto, true);
  assert.match(r.passo, /biglietto intero costa 18 euro/);
  assert.ok(r.parole.includes('biglietto'));
  assert.ok(r.passo.length <= 420);
});

test('senza frase pertinente non si finge un passo esatto', () => {
  const r = passoUsato(PAGINA, 'ricetta della carbonara');
  assert.equal(r.esatto, false);
});

test('testo troppo corto: nessun passo', () => {
  assert.equal(passoUsato('ok', 'ciao'), null);
});

test('passo lungo tagliato entro il limite', () => {
  const r = passoUsato('Prezzo '.repeat(200) + 'fine.', 'prezzo', 100);
  assert.ok(r.passo.length <= 100);
});
