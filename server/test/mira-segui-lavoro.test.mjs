// Notifica quando finisce un lavoro di Mira con l'app chiusa (15/12/2026): il server segue
// immagini e video in coda e manda una notifica push quando sono pronti.
import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {generateKeyPairSync} from 'node:crypto';
registerHooks({resolve(specifier,ctx,next){if(specifier==='cloudflare:workers')
  return {shortCircuit:true,url:'data:text/javascript,export class DurableObject {constructor(ctx,env){this.ctx=ctx;this.env=env}}'};
  return next(specifier,ctx);}});
const {Dati}=await import('../dati.js');

function memoria(iniziali){
  const m=new Map(Object.entries(iniziali));let allarme=null;
  return {m,get:async k=>m.get(k),put:async(k,v)=>{m.set(k,v);},delete:async k=>{[].concat(k).forEach(x=>m.delete(x));},
    list:async({prefix,limit})=>new Map([...m].filter(([k])=>k.startsWith(prefix)).slice(0,limit??1e9)),
    getAlarm:async()=>allarme,setAlarm:async t=>{allarme=t;}};
}
const {privateKey}=generateKeyPairSync('rsa',{modulusLength:2048});
const sa=JSON.stringify({client_email:'x@y',project_id:'p',private_key:privateKey.export({type:'pkcs8',format:'pem'})});
const mira={provider:'thunder',id:'0b8f3a2c-1d2e-4f50-9a6b-7c8d9e0f1a2b',token:'t'};

function rete(t,stati){
  const push=[],chiamate=[];
  t.mock.method(globalThis,'fetch',async(u,o)=>{
    u=String(u);
    if(u.startsWith('https://oauth2.googleapis.com'))return Response.json({access_token:'a'});
    if(u.includes('fcm.googleapis.com')){push.push(JSON.parse(o.body).message.notification);return Response.json({});}
    const id=JSON.parse(o.body).lavoro;chiamate.push(u.split('/').pop()+':'+id);
    return new Response(stati[id]===200?'mp4':'{}',{status:stati[id]??202});
  });
  return {push,chiamate};
}

test('segue un video finché è pronto, poi manda la notifica e smette', async t=>{
  const st=memoria({istanzaMira:mira,tokenFcm:['tel']});
  const d=new Dati({storage:st},{FIREBASE_SERVICE_ACCOUNT:sa});
  assert.equal(await d.seguiLavoro({tipo:'video',lavoro:'abcdef012345',testo:'un faro sotto la neve'}),true);
  assert.ok(await st.getAlarm()<=Date.now()+30000,'allarme entro 30 secondi');
  const stati={abcdef012345:202};
  const {push,chiamate}=rete(t,stati);
  assert.equal(await d.controllaSeguiti(),true,'ancora in coda: si continua');
  assert.deepEqual(chiamate,['video:abcdef012345']);
  assert.equal(push.length,0);
  stati.abcdef012345=200;
  assert.equal(await d.controllaSeguiti(),false);
  assert.equal(push.length,1);
  assert.match(push[0].title,/Il video di Mira è pronto/);
  assert.match(push[0].body,/un faro sotto la neve/);
});

test('l’app riaperta smette di farlo seguire; un video fallito avvisa; dati non validi rifiutati', async t=>{
  const st=memoria({istanzaMira:mira,tokenFcm:['tel']});
  const d=new Dati({storage:st},{FIREBASE_SERVICE_ACCOUNT:sa});
  assert.equal(await d.seguiLavoro({tipo:'video',lavoro:'NON-VALIDO'}),false);
  assert.equal(await d.seguiLavoro({tipo:'altro',lavoro:'abcdef012345'}),false);
  await d.seguiLavoro({tipo:'immagine',lavoro:'111111111111'});
  await d.smettiDiSeguire('111111111111');
  await d.seguiLavoro({tipo:'video',lavoro:'222222222222'});
  const {push,chiamate}=rete(t,{'222222222222':503});
  assert.equal(await d.controllaSeguiti(),false);
  assert.deepEqual(chiamate,['video:222222222222']);
  assert.match(push[0].title,/non è riuscito/);
});

test('macchina spenta: non chiama nessuno e dopo 3 ore lascia perdere', async t=>{
  const st=memoria({istanzaMira:{...mira,spenta:true}});
  const d=new Dati({storage:st},{});
  await d.seguiLavoro({tipo:'immagine',lavoro:'333333333333'});
  const {chiamate}=rete(t,{});
  t.mock.method(globalThis,'fetch',async()=>{chiamate.push('x');return new Response('',{status:500});});
  assert.equal(await d.controllaSeguiti(),true);
  st.m.get('seguito:333333333333').creato-=4*3600*1000;
  assert.equal(await d.controllaSeguiti(),false);
});
