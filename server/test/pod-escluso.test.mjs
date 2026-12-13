import test from 'node:test';
import assert from 'node:assert/strict';
import {podUrlAggiornato, spegniSeAcceso, riconciliaPod, podEscluso} from '../pod.js';

function archivio(valori) {
  const values=new Map(Object.entries(valori));
  return {values,get:k=>values.get(k),put:(k,v)=>typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))),delete:k=>[].concat(k).forEach(x=>values.delete(x))};
}
const lavoro={id:'add1',name:'addestramento-mira',status:'RUNNING',createdAt:'2026-12-13T13:00:00Z',lastStartedAt:'2026-12-05T20:00:00Z',ports:[],env:{},args:'bash -c "sleep infinity"'};
function runpod(t, chiamate, pods=[lavoro]) {
  t.mock.method(globalThis,'fetch',async (u,o)=>{
    const s=String(u);
    if(o?.method && o.method!=='GET') chiamate.push(o.method+' '+s.split('/v2/')[1]+' '+(o.body||''));
    if(s.endsWith('/v2/pods')) return Response.json({pods});
    return Response.json(pods.find(p=>s.includes(p.id))||{});
  });
}
const env={RUNPOD_API_KEY:'k',VERIFICA:{tokenPodStato:async()=>'',tokenPod:async()=>'T'}};

test('nome addestramento-/lavoro- = escluso',()=>{
  assert.equal(podEscluso({name:'addestramento-mira'}),true);
  assert.equal(podEscluso({name:'lavoro-affinita'}),true);
  assert.equal(podEscluso({name:'surrexi-2026-12-06'}),false);
  assert.equal(podEscluso({}),false);
});

test('un pod di addestramento acceso non diventa il pod di Surrexi',async t=>{
  const c=[]; runpod(t,c);
  const st=archivio({podurl:'https://vecchio-8000.proxy.runpod.net'});
  assert.equal(await podUrlAggiornato({st,env,memo:{},scrivi:true}),'https://vecchio-8000.proxy.runpod.net');
  assert.deepEqual(c,[]);
});

test('già registrato per errore: niente comando/token riscritti, niente riavvio né spegnimento',async t=>{
  const c=[]; runpod(t,c);
  const st=archivio({podurl:'https://add1-8000.proxy.runpod.net',ultimoUsoChat:Date.now()-5*3600000});
  const cx={st,env,memo:{},scrivi:true};
  await riconciliaPod(cx,true);
  await spegniSeAcceso(cx);
  assert.deepEqual(c,[]);
});

test('un pod normale viene ancora sistemato e adottato',async t=>{
  const c=[]; const normale={...lavoro,id:'srx1',name:'surrexi-nuovo'}; runpod(t,c,[normale]);
  const st=archivio({podurl:'https://vecchio-8000.proxy.runpod.net'});
  const cx={st,env,memo:{},scrivi:true};
  assert.equal(await podUrlAggiornato(cx),'https://srx1-8000.proxy.runpod.net');
  await riconciliaPod(cx,true);
  assert.ok(c.some(x=>x.startsWith('PATCH pods/srx1')),'comando sistemato come prima');
});
