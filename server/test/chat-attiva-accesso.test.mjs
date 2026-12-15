// Allusive segue Mira anche per la voce (dicembre 2026): chatAttiva passa il percorso segreto della macchina Thunder.
import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,ctx,next){if(specifier==='cloudflare:workers')
  return {shortCircuit:true,url:'data:text/javascript,export class DurableObject {constructor(ctx,env){this.ctx=ctx;this.env=env}}'};
  return next(specifier,ctx);}});
const {Dati}=await import('../dati.js');
const memoria=(iniziali)=>{const m=new Map(Object.entries(iniziali));return {get:k=>m.get(k),put:(k,v)=>m.set(k,v)};};

test('chatAttiva: Mira su Thunder porta anche il percorso d’ingresso; su RunPod niente campo in più', async () => {
  const thunder=new Dati({storage:memoria({istanzaMira:{provider:'thunder',id:'0b8f3a2c-1d2e-4f50-9a6b-7c8d9e0f1a2b',token:'t',accesso:'segreto'}})},{});
  assert.deepEqual(await thunder.chatAttiva(),{provider:'thunder',id:'0b8f3a2c-1d2e-4f50-9a6b-7c8d9e0f1a2b',token:'t',accesso:'segreto',ultimoUso:(await thunder.ctx.storage.get('ultimoUsoMira'))});
  const runpod=new Dati({storage:memoria({istanzaAttiva:{provider:'runpod',id:'abc',token:'r'}})},{});
  const r=await runpod.chatAttiva();
  assert.deepEqual({...r,ultimoUso:0},{provider:'runpod',id:'abc',token:'r',ultimoUso:0});
  // La domanda fatta alla macchina «attiva» (Mira senza macchina sua) conta per lo spegnimento automatico.
  assert.ok(r.ultimoUso>0 && await runpod.ctx.storage.get('ultimoUsoMira')>0);
  const fondo=new Dati({storage:memoria({istanzaAttiva:{provider:'runpod',id:'abc',token:'r'}})},{});
  await fondo.chatAttiva({sfondo:true});
  assert.equal(await fondo.ctx.storage.get('ultimoUsoMira'),undefined);
});

test('chatAttiva: un lavoro di fondo non conta come uso e non tiene accesa la macchina', async () => {
  const d=new Dati({storage:memoria({istanzaMira:{provider:'thunder',id:'0b8f3a2c-1d2e-4f50-9a6b-7c8d9e0f1a2b',token:'t'},ultimoUsoMira:1000,ultimoUsoChat:2000})},{});
  const r=await d.chatAttiva({sfondo:true});
  assert.equal(r.ultimoUso,2000);
  assert.equal(await d.ctx.storage.get('ultimoUsoMira'),1000);
  await d.chatAttiva();
  assert.ok(await d.ctx.storage.get('ultimoUsoMira')>2000);
  const spenta=new Dati({storage:memoria({istanzaMira:{provider:'thunder',id:'x',token:'t',spenta:true}})},{});
  assert.equal(await spenta.chatAttiva({sfondo:true}),null);
});
