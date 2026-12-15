import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {hashToken} from '../archivio-file.js';
import {controllaIstanza, urlClassica} from '../istanze.js';
import {gestionePod} from '../podgestione.js';
import relay from '../surrexi/index.js';
registerHooks({resolve(specifier,ctx,next){if(specifier==='cloudflare:workers')
  return {shortCircuit:true,url:'data:text/javascript,export class DurableObject {constructor(ctx,env){this.ctx=ctx;this.env=env}}'};
  return next(specifier,ctx);}});
const {Dati}=await import('../dati.js');
function archivio() {
  const values=new Map([['gruppo:pod',{attivo:true}],['podurl','https://prima-8000.proxy.runpod.net']]);
  return {get:k=>values.get(k),put:(k,v)=> typeof k==='string'?values.set(k,v):Object.entries(k).forEach(([n,x])=>values.set(n,x)),
    list:({prefix})=>new Map([...values].filter(([k])=>k.startsWith(prefix))), delete:k=>[].concat(k).forEach(x=>values.delete(x)),
    transaction:async function(f){return f(this)},getAlarm(){return this.at},setAlarm(t){this.at=t}};
}
// Formato reale di Thunder (6/12/2026): codice corto; porte e cancellazione usano l'indice.
const uuid='ijvg2vqh';
test('Thunder: prezzo confermato, un addebito, riapertura, attivazione con due modelli, eliminazione per UUID',async t=>{
  const st=archivio();
  const commit=new Map();
  const env={HF_ARCHIVIO_REPO:'cindrime/surrexi-macchine',HF_ARCHIVIO_TOKEN:'hf_test',THUNDER_API_TOKEN:'privato',THUNDER_SNAPSHOT:'snap',VERIFICA:{chiave:async k=>({admin:k==='admin'}),tokenPod:async()=>'ridotto'}};
  const dati=new Dati({storage:st},env);
  env.DATI={idFromName:()=>1,get:()=>dati};
  const chiama=(op,body,admin='admin')=>{
    const path='/api/aehtra/istanze-'+op;
    return gestionePod(new Request('https://test'+path,{method:body?'POST':'GET',headers:{'x-aehtra-admin':admin},body:body&&JSON.stringify(body)}),env,path);
  };
  let pronti=false,creati=0,eliminati=0,config=0,porta=0,pub,tokenChat;
  t.mock.method(globalThis,'fetch',async(u,o)=>{
    assert.notEqual(o?.redirect,'error','workerd accetta solo manual o follow');
    const p=new URL(u).pathname;
    if(new URL(u).hostname==='huggingface.co'){
      assert.equal(o.headers.authorization,'Bearer hf_test');
      const sha=p.split('/').pop(), c=commit.get(sha);
      return c?Response.json([{id:sha,title:c}]):new Response(null,{status:404});
    }
    if(p==='/v1/snapshots/list')return Response.json([{name:'snap',status:'READY'}]);
    if(p==='/v2/pricing')return Response.json({pricing:{a6000_x1:.35,disk_gb:.0003}});
    if(p==='/v2/specs')return Response.json({specs:{a6000_x1:{gpuCount:1,vramGB:48,displayName:'A6000',vcpuOptions:[6],ramPerVCPUGiB:8,storageGB:{min:100,max:500}}}});
    if(p==='/v2/status')return Response.json({specs:{a6000_x1:'available'}});
    if(p==='/v1/instances/create'){creati++;pub=Buffer.from(JSON.parse(o.body).public_key.split(' ')[1],'base64').subarray(-32);return Response.json({identifier:0,uuid});}
    if(p==='/v1/instances/list')return Response.json({0:{uuid,httpPorts:[]}});
    if(p.endsWith('/ports')){assert.equal(p,'/v1/instances/0/ports');if(JSON.parse(o.body).add_ports)porta++;return Response.json({});}
    if(p==='/configura'){
      const key=await crypto.subtle.importKey('raw',pub,'Ed25519',false,['verify']);
      assert.ok(await crypto.subtle.verify('Ed25519',key,Buffer.from(o.headers['x-firma'],'base64'),new TextEncoder().encode(o.body)));
      assert.equal(JSON.parse(o.body).AFFINITY_TOKEN,'ridotto');config++;return new Response(null,{status:204});
    }
    if(p.endsWith('/pronto'))return pronti?Response.json({surrexi:true,qwen4:true}):new Response(null,{status:503});
    if(p.endsWith('/salute'))return Response.json({pronto:true});
    if(p.endsWith('/delete')){assert.equal(p,'/v1/instances/0/delete');eliminati++;return Response.json({});}
    if(p.endsWith('/completions')){assert.equal(new URL(u).hostname,uuid+'-8000.thundercompute.net');tokenChat=o.headers['x-surrexi2-token'];return Response.json({},{headers:{'x-surrexi-personalita':'surrexi2'}});}
    assert.fail(u);
  });
  assert.equal((await chiama('crea',{},'intruso')).status,403);
  const [offerta]=(await (await chiama('offerte')).json()).offerte;
  assert.equal(offerta.prezzoOra,.356);
  assert.equal((await chiama('crea',{...offerta,prezzoOra:0})).status,409);
  assert.equal((await chiama('crea',offerta)).status,200);
  assert.equal((await chiama('crea',offerta)).status,409);
  assert.equal(creati,1);
  const p=await st.get('istanzaInAttesa');
  const riaperto=new Dati({storage:st},env);
  await riaperto.alarm();
  assert.equal(config,1);assert.equal(porta,1);
  await riaperto.alarm();assert.equal(config,1);
  assert.equal(await riaperto.chatAttiva(),null);
  assert.equal(st.get('podurl'),'https://prima-8000.proxy.runpod.net');
  await riaperto.rottaPod('/api/aehtra/pod','POST','',JSON.stringify({url:'https://nuovo-8000.proxy.runpod.net'}));
  assert.equal(st.get('podurl'),'https://prima-8000.proxy.runpod.net');
  const key=await hashToken(p.token);
  await riaperto.pianoFile(key,{azione:"ripristinato"});
  pronti=true;await controllaIstanza(st,env);
  assert.equal((await riaperto.chatAttiva()).id,uuid);
  assert.equal(st.get('podurl'),'https://prima-8000.proxy.runpod.net','il vecchio indirizzo di Surrexi non si sposta più');
  const result=await relay.fetch(new Request('https://test/api/surrexi/chat-qwen4',{method:'POST',
    headers:{'x-surrexi-admin':'admin','x-surrexi-ricerca':'0'},body:JSON.stringify({personalita:'surrexi2',messages:[{role:'user',content:'ciao'}]})}),
    {...env,CHAT_POD:{attuale:()=>riaperto.chatAttiva()}});
  assert.equal(result.status,200);assert.equal(tokenChat,p.token);
  assert.equal((await chiama('elimina',{id:uuid,conferma:'altro'})).status,400);
  assert.equal((await chiama('elimina',{id:uuid,conferma:uuid})).status,202);
  const piano=await (await riaperto.pianoFile(key,{azione:'leggi'})).json();
  assert.ok(piano.fermo);
  assert.equal(piano.hf.repo,'cindrime/surrexi-macchine');
  assert.equal(piano.hf.cartella,'macchine/thunder-'+uuid);
  const snapshot='c'.repeat(40), msg={azione:'conferma',job:piano.lavoro.id,snapshot};
  assert.equal((await riaperto.pianoFile(key,msg)).status,409);
  await riaperto.alarm();assert.equal(eliminati,0);
  // Un commit di un altro lavoro non vale come copia di questa eliminazione.
  commit.set(snapshot,'surrexi job vecchio host '+uuid);
  assert.equal((await riaperto.pianoFile(key,msg)).status,409);
  commit.set(snapshot,'surrexi job '+piano.lavoro.id+' host '+uuid);
  assert.equal((await riaperto.pianoFile(key,{...msg,job:'vecchio'})).status,409);
  assert.equal((await riaperto.pianoFile(key,msg)).status,200);
  await riaperto.alarm();assert.equal(await riaperto.chatAttiva(),null);
  await riaperto.preparaIstanza({provider:'runpod',id:'secondo',token:'due'});
  const key2=await hashToken('due');
  const piano2=await (await riaperto.pianoFile(key2,{azione:'leggi'})).json();
  assert.equal(piano2.snapshot,snapshot);
  assert.equal(piano2.copiaCartella,'macchine/thunder-'+uuid);
  await controllaIstanza(st,env);assert.equal(await riaperto.chatAttiva(),null);
  await riaperto.pianoFile(key2,{azione:'ripristinato',snapshot});
  await controllaIstanza(st,env);
  assert.equal((await riaperto.chatAttiva()).id,'secondo');
  assert.equal(eliminati,1);assert.equal((await (await chiama('stato')).json()).istanze.length,0);
});
test('un controllo arrivato in ritardo non ripristina una candidatura cancellata',async t=>{
  const st=archivio();
  st.put('istanzaInAttesa',{provider:'runpod',id:'nuovo',token:'x'});
  st.put('volume:runpod:nuovo',{pronto:true});
  t.mock.method(globalThis,'fetch',async url=>{
    if(url.endsWith('/salute')){st.delete('istanzaInAttesa');return Response.json({pronto:true});}
    return Response.json({surrexi:true,qwen4:true});
  });
  await controllaIstanza(st,{});
  assert.equal(st.get('podurl'),'https://prima-8000.proxy.runpod.net');
});
