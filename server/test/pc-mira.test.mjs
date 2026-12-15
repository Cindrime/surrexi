// Mira sul PC (15/12/2026): abbinamento con codice, coda dei comandi, esiti.
import test from 'node:test';
import assert from 'node:assert/strict';
import {pcMira, comandoValido} from '../pc-mira.js';

function memoria() {
  const m = new Map();
  return {m, get: async k => m.get(k), put: async (k, v) => { m.set(k, v); }, delete: async k => { [].concat(k).forEach(x => m.delete(x)); }};
}

test('abbinamento: codice giusto dà un token, sbagliato 5 volte annulla il codice', async () => {
  const st = memoria();
  const {codice} = await pcMira.abbina(st);
  assert.match(codice, /^\d{6}$/);
  const sbagliato = codice === '111111' ? '222222' : '111111';
  for (let i = 0; i < 4; i++) assert.ok((await pcMira.collega(st, sbagliato, 'PC')).errore);
  const r = await pcMira.collega(st, codice, 'PC di Andrei');
  assert.equal(r.token.length, 64);
  assert.ok((await pcMira.collega(st, codice, 'altro')).errore, 'il codice vale una volta sola');
  assert.equal((await pcMira.pcDaToken(st, r.token)).nome, 'PC di Andrei');
  assert.equal(await pcMira.pcDaToken(st, 'x'.repeat(64)), null);
  const {codice: c2} = await pcMira.abbina(st);
  const no = c2 === '111111' ? '222222' : '111111';
  for (let i = 0; i < 5; i++) await pcMira.collega(st, no, 'PC');
  assert.ok((await pcMira.collega(st, c2, 'PC')).errore, 'dopo 5 tentativi sbagliati il codice non vale più');
});

test('comandi: validi, presi dal PC in ordine, esito leggibile dall’app senza il contenuto', async () => {
  const st = memoria();
  assert.ok((await pcMira.comando(st, {azione: 'apri', percorso: 'notepad'})).errore, 'senza PC collegato');
  const {codice} = await pcMira.abbina(st);
  const {token} = await pcMira.collega(st, codice, 'PC');
  const pc = await pcMira.pcDaToken(st, token);
  assert.ok((await pcMira.comando(st, {azione: 'cancella', percorso: 'C:\\'})).errore, 'azioni non previste rifiutate');
  const a = await pcMira.comando(st, {azione: 'crea_cartella', percorso: '%USERPROFILE%\\Desktop\\Progetti'});
  const b = await pcMira.comando(st, {azione: 'scrivi_file', percorso: 'Desktop\\Progetti\\note.txt', contenuto: 'ciao'});
  const p1 = await pcMira.prossimo(st, pc);
  assert.equal(p1.id, a.id);
  const p2 = await pcMira.prossimo(st, pc);
  assert.equal(p2.contenuto, 'ciao');
  assert.equal(await pcMira.prossimo(st, pc), null);
  assert.equal(await pcMira.esito(st, b.id, {stato: 'fatto', output: 'scritto'}), true);
  assert.equal(await pcMira.esito(st, b.id, {stato: 'fatto'}), false, 'un esito solo');
  const letto = await pcMira.leggiComando(st, b.id);
  assert.equal(letto.stato, 'fatto');
  assert.equal(letto.contenuto, undefined);
  const s = await pcMira.stato(st);
  assert.equal(s.collegati.length, 1);
  assert.equal(s.registro[0].id, b.id);
  await pcMira.scollega(st);
  assert.equal(await pcMira.pcDaToken(st, token), null);
});

test('validazione dei comandi', () => {
  assert.equal(comandoValido({azione: 'esegui', script: 'Get-Date'}).tipo, 'powershell');
  assert.equal(comandoValido({azione: 'esegui', script: ' '}), null);
  assert.equal(comandoValido({azione: 'scrivi_file', percorso: 'a.txt', contenuto: 'x'.repeat(300 * 1024)}), null);
  assert.equal(comandoValido({azione: 'elenca', percorso: 'Desktop'}).azione, 'elenca');
});
