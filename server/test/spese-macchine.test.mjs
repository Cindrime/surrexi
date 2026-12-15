import test from 'node:test';
import assert from 'node:assert/strict';
import {soglieValide, valutaSpese, PREDEFINITE} from '../spese-macchine.js';

test('soglie', () => {
  assert.deepEqual(soglieValide({saldoMin: '15', oraMax: 4.567}), {saldoMin: 15, oraMax: 4.57, attivo: true});
  assert.equal(soglieValide({saldoMin: -1, oraMax: 2}), null);
  assert.equal(soglieValide(null), null);
});

test('avvisi una volta ogni 6 ore', () => {
  const s = {saldo: 8, spesaOra: 9.29, oreRimaste: 0.86};
  let r = valutaSpese(s, {...PREDEFINITE, attivo: true}, {}, 1000);
  assert.match(r.avviso.corpo, /saldo RunPod è 8\.00 \$ \(soglia 10 \$\)/);
  assert.match(r.avviso.corpo, /9\.29 \$\/h/);
  r = valutaSpese(s, {...PREDEFINITE, attivo: true}, r.avvisi, 2000);
  assert.equal(r.avviso, null);
  r = valutaSpese(s, {...PREDEFINITE, attivo: true}, r.avvisi, 7 * 3600e3);
  assert.ok(r.avviso);
  assert.equal(valutaSpese(s, {...PREDEFINITE, attivo: false}).avviso, null);
  assert.equal(valutaSpese({saldo: 50, spesaOra: 1}, {...PREDEFINITE, attivo: true}).avviso, null);
});
