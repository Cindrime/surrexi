import test from 'node:test';
import assert from 'node:assert/strict';
import {podUrlAggiornato, spegniSeAcceso} from '../pod.js';

function archivio(valori) {
  const values=new Map(Object.entries(valori));
  return {values,get:k=>values.get(k),put:(k,v)=>typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))),delete:k=>[].concat(k).forEach(x=>values.delete(x))};
}

test('la macchina di Mira non diventa il pod di Surrexi e non si spegne da sola',async t=>{
  const azioni=[];
  t.mock.method(globalThis,'fetch',async (u,o)=>{
    if(String(u).endsWith('/v2/pods')) return Response.json({pods:[{id:'mira1',status:'RUNNING',createdAt:'2026-12-05T23:46:00Z'}]});
    if(String(u).endsWith('/action')){azioni.push(JSON.parse(o.body).action);return Response.json({});}
    return Response.json({id:'mira1',status:'RUNNING',lastStartedAt:'2026-12-05T20:00:00Z'});
  });
  const st=archivio({podurl:'https://vecchio-8000.proxy.runpod.net',istanzaMira:{provider:'runpod',id:'mira1',token:'t'},
    'volume:runpod:mira1':{id:'mira1',provider:'runpod',pronto:true}});
  const cx={st,env:{RUNPOD_API_KEY:'k'},memo:{},scrivi:true};
  assert.equal(await podUrlAggiornato(cx),'https://vecchio-8000.proxy.runpod.net');
  st.put('podurl','https://mira1-8000.proxy.runpod.net');
  await spegniSeAcceso(cx);
  assert.deepEqual(azioni,[]);
});
