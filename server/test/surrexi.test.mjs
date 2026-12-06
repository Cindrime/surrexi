import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../surrexi/index.js';

test('il dominio Surrexi inoltra metodo, sessione, query e corpo allo stesso servizio', async t => {
  t.mock.method(globalThis, 'fetch', async request => {
    assert.equal(request.url, 'https://aehtra.giveme1m.it/api/aehtra/test?q=1');
    assert.equal(request.method, 'POST');
    assert.equal(request.headers.get('x-aehtra-sessione'), 'simulata');
    assert.equal(request.headers.has('x-surrexi-sessione'), false);
    assert.equal(request.redirect, 'manual');
    assert.equal(await request.text(), 'esempio');
    return new Response('ok');
  });
  const result = await worker.fetch(new Request('https://surrexi.giveme1m.it/api/surrexi/test?q=1', {
    method: 'POST', headers: {'x-surrexi-sessione': 'simulata'}, body: 'esempio',
  }));
  assert.equal(await result.text(), 'ok');
});

const envVideo = pod => ({
  VERIFICA: {chiave: async k => (k === 'admin-ok' ? {admin: true} : null)},
  CHAT_POD: {attuale: async () => pod},
});
const chiediVideo = (env, corpo, admin = 'admin-ok') => worker.fetch(new Request('https://surrexi.giveme1m.it/api/surrexi/video-qwen4', {
  method: 'POST', headers: {'x-surrexi-admin': admin}, body: JSON.stringify(corpo),
}), env);

test('i video di Mira su RunPod non contattano il pod e dicono che non sono disponibili', async t => {
  t.mock.method(globalThis, 'fetch', async () => { throw Error('non deve chiamare il pod'); });
  const r = await chiediVideo(envVideo({provider: 'runpod', id: 'abc123', token: 't'}), {prompt: 'un gatto che corre'});
  assert.equal(r.status, 503);
  assert.match((await r.json()).errore, /Thunder/);
  const negato = await chiediVideo(envVideo({provider: 'thunder', id: 'macchina-1', token: 't'}), {prompt: 'un gatto'}, 'altro');
  assert.equal(negato.status, 403);
});

test('i video di Mira su Thunder vanno al gateway e il lavoro in coda torna con 202', async t => {
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    assert.equal(url, 'https://macchina-1-8000.thundercompute.net/v1/surrexi2/video');
    assert.equal(init.headers['x-surrexi2-token'], 'segreto');
    assert.deepEqual(JSON.parse(init.body), {prompt: 'un faro', larghezza: 704, altezza: 1280, secondi: 5});
    return Response.json({lavoro: '0123456789ab', davanti: 0}, {status: 202});
  });
  const r = await chiediVideo(envVideo({provider: 'thunder', id: 'macchina-1', token: 'segreto'}),
    {prompt: 'un faro', larghezza: 704, altezza: 1280, secondi: 5, extra: 'no'});
  assert.equal(r.status, 202);
  assert.equal((await r.json()).lavoro, '0123456789ab');
});

test('un intoppo della macchina mentre si aspetta un video o un’immagine non fa rinunciare l’app', async t => {
  const env = envVideo({provider: 'thunder', id: 'macchina-1', token: 'segreto'});
  let risposta = () => new Response('Bad Gateway', {status: 502});
  t.mock.method(globalThis, 'fetch', async () => risposta());
  const r = await chiediVideo(env, {lavoro: '0123456789ab'});
  assert.equal(r.status, 202);
  assert.deepEqual(await r.json(), {lavoro: '0123456789ab', stato: 'in_coda'});
  risposta = () => { throw Error('rete'); };
  assert.equal((await chiediVideo(env, {lavoro: '0123456789ab'})).status, 202);
  const img = await worker.fetch(new Request('https://surrexi.giveme1m.it/api/surrexi/immagine-qwen4', {
    method: 'POST', headers: {'x-surrexi-admin': 'admin-ok'}, body: JSON.stringify({lavoro: '0123456789ab'}),
  }), env);
  assert.equal(img.status, 202);
  // Senza lavoro in coda l'errore resta un errore.
  assert.equal((await chiediVideo(env, {prompt: 'un faro'})).status, 503);
});
