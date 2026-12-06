import test from 'node:test';
import assert from 'node:assert/strict';
import {spegniThunderInattive, pianoDisco, thunderAccesa} from '../file-istanza.js';

function archivio(valori) {
  const values=new Map(Object.entries(valori));
  const st={values,get:k=>values.get(k),put:(k,v)=>typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))),delete:k=>[].concat(k).forEach(x=>values.delete(x)),
    setAlarm:()=>{}};
  st.transaction=f=>f(st);
  return st;
}
const MIN=60000, ora=Date.parse('2026-12-06T20:00:00Z');

test('Thunder senza lavoro da 30 minuti: backup e poi cancellazione',async()=>{
  const st=archivio({'volume:thunder:t1':{id:'t1',provider:'thunder',pronto:true,prontoQuando:ora-120*MIN,ultimaAttivita:ora-31*MIN}});
  assert.deepEqual(await spegniThunderInattive(st,ora),{id:'t1',minuti:30});
  assert.equal(st.get('fileElimina').fase,'backup');
  assert.equal(st.get('volume:thunder:t1').lavoro.tipo,'elimina');
});

test('lavoro recente, domande a Mira o spegnimento tolto: resta accesa',async()=>{
  const v={id:'t1',provider:'thunder',pronto:true,prontoQuando:ora-120*MIN};
  let st=archivio({'volume:thunder:t1':{...v,ultimaAttivita:ora-10*MIN}});
  assert.equal(await spegniThunderInattive(st,ora),null);
  st=archivio({'volume:thunder:t1':v,ultimoUsoMira:ora-5*MIN});
  assert.equal(await spegniThunderInattive(st,ora),null);
  st=archivio({'volume:thunder:t1':v,fileSpegnimentoMin:0});
  assert.equal(await spegniThunderInattive(st,ora),null);
  st=archivio({'volume:thunder:t1':v,fileSpegnimentoMin:180});
  assert.equal(await spegniThunderInattive(st,ora),null);
});

test('le macchine RunPod non si toccano mai',async()=>{
  const st=archivio({'volume:runpod:p1':{id:'p1',provider:'runpod',pronto:true,prontoQuando:0}});
  assert.equal(await spegniThunderInattive(st,ora),null);
  assert.equal(st.get('fileElimina'),undefined);
  assert.equal(await thunderAccesa(st),false);
});

test('la macchina Thunder segnala il lavoro a ogni giro',async()=>{
  const st=archivio({'disco:k':'volume:thunder:t1','volume:thunder:t1':{id:'t1',provider:'thunder',key:'k',pronto:true}});
  await pianoDisco(st,{},'k',{azione:'leggi',occupata:true});
  assert.ok(st.get('volume:thunder:t1').ultimaAttivita>0);
  const r=archivio({'disco:k':'volume:runpod:p1','volume:runpod:p1':{id:'p1',provider:'runpod',key:'k',pronto:true}});
  await pianoDisco(r,{},'k',{azione:'leggi',occupata:true});
  assert.equal(r.get('volume:runpod:p1').ultimaAttivita,undefined);
});
