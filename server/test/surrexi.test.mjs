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
