import test from 'node:test';
import assert from 'node:assert/strict';
import {podUrlAggiornato, spegniSeAcceso, spegniMiraSeInattiva} from '../pod.js';

function archivio(valori) {
  const values=new Map(Object.entries(valori));
  return {values,get:k=>values.get(k),put:(k,v)=>typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))),delete:k=>[].concat(k).forEach(x=>values.delete(x))};
}
function runpod(t, azioni, avvio='2026-12-05T20:00:00Z') {
  t.mock.method(globalThis,'fetch',async (u,o)=>{
    if(String(u).endsWith('/v2/pods')) return Response.json({pods:[{id:'mira1',status:'RUNNING',createdAt:avvio}]});
    if(String(u).endsWith('/action')){azioni.push(String(u).split('/')[5]+':'+JSON.parse(o.body).action);return Response.json({});}
    return Response.json({id:String(u).split('/').pop(),status:'RUNNING',lastStartedAt:avvio});
  });
}
const mira={provider:'runpod',id:'mira1',token:'t'};

test('la macchina di Mira non diventa il pod dell’altra chat',async t=>{
  const azioni=[]; runpod(t,azioni);
  const st=archivio({podurl:'https://vecchio-8000.proxy.runpod.net',istanzaMira:mira,'volume:runpod:mira1':{id:'mira1',pronto:true}});
  const cx={st,env:{RUNPOD_API_KEY:'k'},memo:{},scrivi:true};
  assert.equal(await podUrlAggiornato(cx),'https://vecchio-8000.proxy.runpod.net');
});

test('Mira si spegne da sola dopo un’ora senza domande a Mira',async t=>{
  const azioni=[]; runpod(t,azioni);
  const st=archivio({podurl:'https://vecchio-8000.proxy.runpod.net',istanzaMira:mira,ultimoUsoMira:Date.now()-10*60000});
  const cx={st,env:{RUNPOD_API_KEY:'k'},memo:{},scrivi:true};
  assert.equal(await spegniMiraSeInattiva(cx),false,'domanda 10 minuti fa: resta accesa');
  st.put('ultimoUsoMira',Date.now()-61*60000);
  assert.equal(await spegniMiraSeInattiva(cx),true);
  assert.deepEqual(azioni,['mira1:stop']);
  // Stessa macchina di Surrexi: decide la regola comune, non questa.
  st.put('podurl','https://mira1-8000.proxy.runpod.net');
  assert.equal(await spegniMiraSeInattiva(cx),false);
});

test('spegnimento di Mira invariato',async t=>{
  const azioni=[]; runpod(t,azioni);
  const st=archivio({podurl:'https://mira1-8000.proxy.runpod.net'});
  await spegniSeAcceso({st,env:{RUNPOD_API_KEY:'k'},memo:{},scrivi:true});
  assert.deepEqual(azioni,['mira1:stop']);
});
