// Revisione con fonti (15/12/2026): i passi del documento arrivano dal telefono come pagine «📎»
// con l'indirizzo finto documento.mira e diventano fonti numerate come le pagine web.
import test from 'node:test';
import assert from 'node:assert/strict';
import {fontiDalTelefono, fontiNumerate} from '../surrexi/naviga.js';

test('i passi del documento passano come fonti numerate insieme alle pagine web', () => {
  const t = fontiDalTelefono({query: 'arrivi turistici 2023', ricerche: ['arrivi turistici 2023'], pagine: [
    {titolo: '📎 turismo.pdf · inizio del testo', url: 'https://documento.mira/turismo.pdf#passo1',
      testo: 'Nel 2023 l’Italia ha avuto 134 milioni di arrivi turistici.', aperta: true},
    {titolo: 'Istat', url: 'https://www.istat.it/turismo-2023', testo: 'Nel 2023 gli arrivi negli esercizi ricettivi sono stati 134 milioni.', aperta: true},
  ]});
  assert.equal(t.pagine.length, 2);
  assert.equal(t.pagine[0].url, 'https://documento.mira/turismo.pdf#passo1');
  const testo = fontiNumerate(t.pagine, t.query);
  assert.match(testo, /^\[1\] 📎 turismo\.pdf/);
  assert.match(testo, /\[2\] Istat/);
});
