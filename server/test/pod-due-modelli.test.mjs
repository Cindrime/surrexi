import assert from 'node:assert/strict';
import test from 'node:test';
import {createHmac} from 'node:crypto';
import worker from '../surrexi/index.js';
import {destinazioneChat2} from '../destinazione-chat2.js';
import {gestionePod} from '../podgestione.js';

test('la creazione dal pannello prepara entrambe le chat e isola il token del nuovo pod', async t => {
  let mutation;
  t.mock.method(globalThis,'fetch',async (_url, op) => {
    const {query} = JSON.parse(op.body);
    if (!query.startsWith('mutation')) return Response.json({data:{pod:{
      imageName:'immagine', env:['AFFINITY_TOKEN=classica','SURREXI2_TOKEN=vecchio','SURREXI2_VISION_URL=https://precedente'],
      ports:'22/tcp',volumeInGb:100}}});
    mutation=query;
    return Response.json({data:{podFindAndDeployOnDemand:{id:'nuovo'}}});
  });
  const path='/api/aehtra/pod-crea';
  const env={HF_ARCHIVIO_REPO:'cindrime/surrexi-macchine',HF_ARCHIVIO_TOKEN:'hf_test',DATI:{idFromName:()=>1,get:()=>({prenotaOrdine:async()=>true,preparaIstanza:async()=>{}})},RUNPOD_API_KEY:'test',VERIFICA:{chiave:async()=>({admin:true}),tokenPod:async()=>'ridotto'}};
  const crea=disco=>gestionePod(new Request('https://test'+path+'?k=test',{
    method:'POST',body:JSON.stringify({gpu:'A40',copiaDa:'prima',disco})}),env,path);
  assert.equal((await crea(100)).status,200);
  assert.match(mutation,/AFFINITY_TOKEN/);
  assert.match(mutation,/SURREXI2_TOKEN/);
  assert.match(mutation,/8000\/http/);
  assert.match(mutation,/avvio\.sh/);
  assert.doesNotMatch(mutation,/vecchio|precedente/);
});

test('la richiesta Qwen4 segue due cambi dello stesso registro usato da Surrexi',async t=>{
  let id='primo', expectedToken;
  let metadata=true, legacy=false;
  const segreto='solo-per-test';
  const schema={
    RUNPOD_API_KEY:'test',SURREXI2_POD_LEGACY:'primo',
    DATI:{idFromName:()=>1,get:()=>({chatAttiva:async()=>null,rottaPod:async(path,metodo)=>{
      assert.equal(path,'/api/aehtra/podurl-attuale');
      assert.equal(metodo,'GET');
      return Response.json({url:`https://${id}-8000.proxy.runpod.net`});
    }})}
  };
  const chatEnv={
    VERIFICA:{chiave:async()=>({admin:true}),tokenPod:async()=>'ridotto'},
    CHAT_POD:{attuale:()=>destinazioneChat2(schema)}, SURREXI2_TOKEN:'manuale'
  };
  const invii=[];
  t.mock.method(globalThis,'fetch',async (url,op)=>{
    if (url.startsWith('https://api.runpod.io/v2/pods/')) {
      assert.equal(url,'https://api.runpod.io/v2/pods/'+id);
      return Response.json({id: metadata ? id : 'altro',status:'RUNNING',
        env:id==='secondo'?{SURREXI2_TOKEN:'secondo-token'}:{AFFINITY_TOKEN:segreto}});
    }
    if (url.endsWith('/gateway')) return Response.json(legacy?{}:{gateway:'surrexi2'});
    invii.push(url);
    assert.equal(op.headers['x-surrexi2-token'],expectedToken);
    assert.equal(JSON.parse(op.body).messages.at(-1).content,'ciao');
    return Response.json({ok:true},{headers:{'x-surrexi-personalita':'surrexi2'}});
  });
  const chat=()=>worker.fetch(new Request('https://test/api/surrexi/chat-qwen4',{
    method:'POST',headers:{'x-surrexi-admin':'test','x-surrexi-ricerca':'0'},
    body:JSON.stringify({personalita:'surrexi2',messages:[{role:'user',content:'ciao'}]})}),chatEnv);
  expectedToken=createHmac('sha256',segreto).update('surrexi2-pod:primo').digest('hex');
  assert.equal((await chat()).status,200);
  id='secondo'; expectedToken='secondo-token';
  assert.equal((await chat()).status,200);
  id='primo'; legacy=true; expectedToken='manuale';
  assert.equal((await chat()).status,200);
  metadata=false;
  assert.equal((await chat()).status,503);
  assert.deepEqual(invii,['primo-8000','secondo-8000','primo-8888'].map(s=>
    'https://'+s+'.proxy.runpod.net/v1/surrexi2/completions'));
});
