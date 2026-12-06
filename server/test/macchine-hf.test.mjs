import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {hashToken} from '../archivio-file.js';
import {controllaIstanza} from '../istanze.js';
import {pianificaBackup} from '../file-istanza.js';
import {gestionePod} from '../podgestione.js';
registerHooks({resolve(specifier,ctx,next){if(specifier==='cloudflare:workers')
  return {shortCircuit:true,url:'data:text/javascript,export class DurableObject {constructor(ctx,env){this.ctx=ctx;this.env=env}}'};
  return next(specifier,ctx);}});
const {Dati}=await import('../dati.js');
function archivio() {
  const values=new Map([['gruppo:pod',{attivo:true}],['podurl','https://prima-8000.proxy.runpod.net']]);
  return {values,get:k=>values.get(k),put:(k,v)=> typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))), delete:k=>[].concat(k).forEach(x=>values.delete(x)),
    transaction:async function(f){return f(this)},getAlarm(){return this.at},setAlarm(t){this.at=t}};
}
const HF={HF_ARCHIVIO_REPO:'cindrime/surrexi-macchine',HF_ARCHIVIO_TOKEN:'hf_test'};
const admin={VERIFICA:{chiave:async k=>({admin:k==='admin'}),tokenPod:async()=>'ridotto'}};
function ambiente(extra={}) {
  const st=archivio(), env={...HF,...admin,RUNPOD_API_KEY:'rp',...extra};
  const dati=new Dati({storage:st},env);
  env.DATI={idFromName:()=>1,get:()=>dati};
  const chiama=(path,body)=>gestionePod(new Request('https://test'+path,{method:body?'POST':'GET',
    headers:{'x-aehtra-admin':'admin'},body:body&&JSON.stringify(body)}),env,path);
  return {st,env,dati,chiama};
}
async function pronta(dati,p) {
  await dati.preparaIstanza(p);
  const key=await hashToken(p.token);
  const {snapshot}=await (await dati.pianoFile(key,{azione:'leggi'})).json();
  const r=await dati.pianoFile(key,{azione:'ripristinato',snapshot});
  assert.equal(r.status,200);
}

test('backup automatico ogni 30 minuti su Hugging Face, ultimo backup nel pannello, intervallo modificabile',async t=>{
  const {st,dati,chiama}=ambiente();
  const commit=new Map();
  t.mock.method(globalThis,'fetch',async u=>{
    const sha=new URL(u).pathname.split('/').pop(), c=commit.get(sha);
    return c?Response.json([{id:sha,title:c}]):new Response(null,{status:404});
  });
  await pronta(dati,{provider:'runpod',id:'macchina',token:'tok'});
  const key=await hashToken('tok');
  const ora=Date.now();
  assert.equal(await pianificaBackup(st,ora+29*60000),0);
  assert.equal(await pianificaBackup(st,ora+31*60000),1);
  assert.equal(await pianificaBackup(st,ora+32*60000),0, 'un solo backup alla volta');
  const piano=await (await dati.pianoFile(key,{azione:'leggi'})).json();
  assert.equal(piano.lavoro.tipo,'periodico');
  assert.equal(piano.hf.cartella,'macchine/runpod-macchina');
  assert.equal(piano.modelli,'entrambe');
  let stato=await (await chiama('/api/aehtra/istanze-stato')).json();
  assert.equal(stato.ultimoBackup,null);
  assert.equal(stato.intervalloBackup,30);
  assert.equal(stato.archivioProvider,'huggingface');
  const sha='a'.repeat(40);
  commit.set(sha,'surrexi job '+piano.lavoro.id+' host macchina');
  assert.equal((await dati.pianoFile(key,{azione:'conferma',job:piano.lavoro.id,snapshot:sha})).status,200);
  stato=await (await chiama('/api/aehtra/istanze-stato')).json();
  assert.ok(Math.abs(Date.parse(stato.ultimoBackup)-Date.now())<5000);
  assert.equal(stato.copie[0].id,sha);
  assert.equal(stato.copie[0].cartella,'macchine/runpod-macchina');
  assert.equal(await pianificaBackup(st,Date.now()+10*60000),0);
  assert.equal((await chiama('/api/aehtra/istanze-backup',{intervalloMin:7})).status,400);
  assert.equal((await chiama('/api/aehtra/istanze-backup',{intervalloMin:0})).status,200);
  assert.equal(await pianificaBackup(st,Date.now()+999*60000),0,'backup automatico spento');
  assert.equal((await (await chiama('/api/aehtra/istanze-stato')).json()).intervalloBackup,0);
});

test('acquisto solo Mira o solo Surrexi: si sposta solo la chat scelta',async t=>{
  const {st,dati}=ambiente();
  // Situazione precedente: entrambe le chat sulla stessa macchina.
  st.put('istanzaAttiva',{provider:'runpod',id:'vecchio',token:'v'});
  const salute={};
  t.mock.method(globalThis,'fetch',async u=>{
    const h=new URL(u).hostname.split('-')[0];
    if(u.endsWith('/pronto')) return Response.json(salute[h]);
    if(u.endsWith('/salute')) return Response.json({pronto:salute[h].surrexi});
    assert.fail(u);
  });
  salute.solomira={surrexi:false,qwen4:true};
  await pronta(dati,{provider:'runpod',id:'solomira',token:'m',modelli:'mira'});
  assert.equal((await (await dati.pianoFile(await hashToken('m'),{azione:'leggi'})).json()).modelli,'mira');
  await controllaIstanza(st,{});
  assert.equal((await dati.chatAttiva()).id,'solomira');
  assert.equal(st.get('podurl'),'https://prima-8000.proxy.runpod.net','Surrexi resta dov’era');
  assert.equal(st.get('istanzaAttiva').id,'vecchio');

  salute.solosurrexi={surrexi:true,qwen4:false};
  await pronta(dati,{provider:'runpod',id:'solosurrexi',token:'s',modelli:'surrexi'});
  await controllaIstanza(st,{});
  assert.equal(st.get('podurl'),'https://solosurrexi-8000.proxy.runpod.net');
  assert.equal((await dati.chatAttiva()).id,'solomira','Mira resta dov’era');

  // Compatibilità: prima esisteva solo istanzaAttiva per entrambe le chat.
  st.delete('istanzaMira');
  st.put('istanzaAttiva',{provider:'runpod',id:'duale',token:'d'});
  salute.nuovasurrexi={surrexi:true,qwen4:false};
  await pronta(dati,{provider:'runpod',id:'nuovasurrexi',token:'n',modelli:'surrexi'});
  await controllaIstanza(st,{});
  assert.equal(st.get('istanzaAttiva').id,'nuovasurrexi');
  assert.equal((await dati.chatAttiva()).id,'duale');

  // Macchina per entrambe: attende tutti e due i modelli.
  // La macchina in uso salverebbe prima i suoi file: qui si sceglie una copia già fatta.
  st.put('fileScelta','b'.repeat(40));
  salute.tutte={surrexi:true,qwen4:false};
  await pronta(dati,{provider:'runpod',id:'tutte',token:'e',modelli:'entrambe'});
  await controllaIstanza(st,{});
  assert.ok(st.get('istanzaInAttesa'));
  salute.tutte={surrexi:true,qwen4:true};
  await controllaIstanza(st,{});
  assert.equal(st.get('istanzaAttiva').id,'tutte');
  assert.equal((await dati.chatAttiva()).id,'tutte');
});

test('eliminazione: preparazione annullata subito, pod senza backup solo con conferma, pod in uso protetto',async t=>{
  const {st,dati,chiama}=ambiente();
  const terminati=[];
  const pod={id:'inattesa',name:'pod-in-attesa',desiredStatus:'RUNNING'};
  t.mock.method(globalThis,'fetch',async (u,o)=>{
    const {query}=JSON.parse(o.body);
    if(query.includes('podTerminate')){terminati.push(/podId: "(\w+)"/.exec(query)[1]);return Response.json({data:{}});}
    const id=/podId: "(\w+)"/.exec(query)?.[1];
    return Response.json({data:{pod:{...pod,id,name:id==='inattesa'?pod.name:id}}});
  });
  await dati.preparaIstanza({provider:'runpod',id:'inattesa',token:'x',modelli:'mira'});
  assert.equal((await (await chiama('/api/aehtra/istanze-stato')).json()).puoAnnullarePreparazione,true);
  const r=await chiama('/api/aehtra/pod-elimina',{id:'inattesa',conferma:'pod-in-attesa'});
  assert.equal(r.status,200);
  assert.deepEqual(terminati,['inattesa']);
  assert.equal(st.get('istanzaInAttesa'),undefined);
  assert.equal(st.get('volume:runpod:inattesa'),undefined);

  // Pod vecchio, mai registrato nel backup: serve la conferma esplicita.
  let e=await chiama('/api/aehtra/pod-elimina',{id:'vecchio',conferma:'vecchio'});
  assert.equal(e.status,409);
  assert.equal((await e.json()).senzaBackup,true);
  assert.deepEqual(terminati,['inattesa']);
  e=await chiama('/api/aehtra/pod-elimina',{id:'vecchio',conferma:'vecchio',senzaBackup:true});
  assert.equal(e.status,200);
  assert.deepEqual(terminati,['inattesa','vecchio']);
  // Il pod che la chat sta usando non si elimina senza backup.
  e=await chiama('/api/aehtra/pod-elimina',{id:'prima',conferma:'prima',senzaBackup:true});
  assert.equal(e.status,409);
  assert.deepEqual(terminati,['inattesa','vecchio']);
});

test('senza archivio Hugging Face acquisti ed eliminazioni restano bloccati',async ()=>{
  const st=archivio(), env={...admin,RUNPOD_API_KEY:'rp'};
  const path='/api/aehtra/pod-crea';
  const r=await gestionePod(new Request('https://test'+path,{method:'POST',headers:{'x-aehtra-admin':'admin'},body:'{"gpu":"A40"}'}),env,path);
  assert.equal(r.status,409);
  assert.match((await r.json()).errore,/Hugging Face/);
  void st;
});

test('Thunder senza template: il pannello riceve il motivo preciso',async t=>{
  const {chiama}=ambiente({THUNDER_API_TOKEN:'th',THUNDER_SNAPSHOT:'surrexi-duale-v1'});
  t.mock.method(globalThis,'fetch',async u=>{
    const p=new URL(u).pathname;
    if(p==='/v1/snapshots/list') return Response.json([]);
    if(p==='/v2/pricing') return Response.json({pricing:{}});
    if(p==='/v2/specs') return Response.json({specs:{}});
    if(p==='/v2/status') return Response.json({specs:{}});
    assert.fail(u);
  });
  const r=await chiama('/api/aehtra/istanze-offerte');
  assert.equal(r.status,502);
  assert.match((await r.json()).errore,/manca il template «surrexi-duale-v1»/);
  t.mock.restoreAll();
  t.mock.method(globalThis,'fetch',async ()=>new Response('no',{status:401}));
  assert.match((await (await chiama('/api/aehtra/istanze-offerte')).json()).errore,/THUNDER_API_TOKEN/);
});
