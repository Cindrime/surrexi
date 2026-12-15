import assert from 'node:assert/strict';
import test from 'node:test';
import {gestionePod,volumeMira} from '../podgestione.js';
import {associaVolume} from '../file-istanza.js';

const path='/api/aehtra/pod-crea';
function ambiente(extra={}) {
  const ordini=[];
  return {ordini,env:{HF_ARCHIVIO_REPO:'cindrime/surrexi-macchine',HF_ARCHIVIO_TOKEN:'hf_test',
    DATI:{idFromName:()=>1,get:()=>({prenotaOrdine:async o=>{ordini.push(o);return true},preparaIstanza:async()=>{}})},
    RUNPOD_API_KEY:'test',VERIFICA:{chiave:async()=>({admin:true}),tokenPod:async()=>'ridotto'},...extra}};
}
const compra=env=>gestionePod(new Request('https://test'+path+'?k=test',{method:'POST',body:JSON.stringify({gpu:'NVIDIA A40',cloud:'COMMUNITY',disco:200})}),env,path);

test('l’acquisto dall’app monta il disco di rete di Mira in CA-MTL-1, senza disco nuovo', async t => {
  let mutation;
  t.mock.method(globalThis,'fetch',async (_u,op)=>{mutation=JSON.parse(op.body).query;return Response.json({data:{podFindAndDeployOnDemand:{id:'nuovo'}}});});
  const {env,ordini}=ambiente();
  assert.equal((await compra(env)).status,200);
  assert.match(mutation,/networkVolumeId: "ngi8r07znj"/);
  assert.match(mutation,/dataCenterId: "CA-MTL-1"/);
  assert.match(mutation,/cloudType: SECURE/);
  assert.match(mutation,/volumeMountPath: "\/workspace"/);
  assert.doesNotMatch(mutation,/volumeInGb/);
  assert.match(mutation,/avvio\.sh/);
  assert.equal(ordini[0].volumeRete,'ngi8r07znj');
});

test('con MIRA_VOLUME_ID vuoto si torna al disco nuovo', async t => {
  let mutation;
  t.mock.method(globalThis,'fetch',async (_u,op)=>{mutation=JSON.parse(op.body).query;return Response.json({data:{podFindAndDeployOnDemand:{id:'nuovo'}}});});
  const {env,ordini}=ambiente({MIRA_VOLUME_ID:''});
  assert.equal(volumeMira(env),null);
  assert.equal((await compra(env)).status,200);
  assert.match(mutation,/volumeInGb: 200/);
  assert.doesNotMatch(mutation,/networkVolumeId/);
  assert.equal(ordini[0].volumeRete,undefined);
});

test('le offerte chiedono lo stock del centro dati del disco di rete', async t => {
  let q;
  t.mock.method(globalThis,'fetch',async (_u,op)=>{q=JSON.parse(op.body).query;return Response.json({data:{gpuTypes:[]}});});
  const {env}=ambiente();
  const p='/api/aehtra/pod-offerte';
  await gestionePod(new Request('https://test'+p+'?k=test&cloud=COMMUNITY'),env,p);
  assert.match(q,/dataCenterId: "CA-MTL-1"/);
  assert.match(q,/secureCloud: true/);
});

test('un pod con disco di rete non aspetta il backup della macchina precedente né ripristina copie', async () => {
  const dati=new Map([['istanzaAttiva',{provider:'runpod',id:'vecchio'}],['volume:runpod:vecchio',{pronto:true}],['fileUltima','a'.repeat(40)]]);
  const tx={get:async k=>dati.get(k),put:async(k,v)=>{if(typeof k==='object')for(const [a,b] of Object.entries(k))dati.set(a,b);else dati.set(k,v)},delete:async k=>dati.delete(k)};
  await associaVolume(tx,{provider:'runpod',id:'nuovo',volumeRete:'ngi8r07znj',modelli:['mira']},'chiave');
  const v=dati.get('volume:runpod:nuovo');
  assert.equal(v.attendi,null);
  assert.equal(v.copia,null);
  assert.equal(v.volumeRete,'ngi8r07znj');
  assert.equal(dati.get('volume:runpod:vecchio').lavoro,undefined);
});
