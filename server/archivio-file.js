// /archivio-istanze/piano: coordinamento dei backup con le macchine (ora su Hugging Face).
// /archivio-istanze/repo/: vecchio archivio restic su R2, attivo solo se il bucket è collegato.
import {archivioSurrexi} from './archivio.js';
const tipo='application/vnd.x.restic.rest.v2';
const categorie='data|index|keys|locks|snapshots';
const singolo=new RegExp('^(?:config|(?:'+categorie+')/[0-9a-f]{64})$');
const elenco=new RegExp('^('+categorie+')/$');
export const radiceFile='/archivio-istanze/';
export const chiaveVolume=p=>'volume:'+p.provider+':'+p.id;
export const hashToken=async token=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(token))),b=>b.toString(16).padStart(2,'0')).join('');

export async function oggettoRestic(req,bucket,path,scrittura) {
  const fine=(s=200)=>new Response(null,{status:s});
  if (req.method==='POST' && !path && new URL(req.url).searchParams.get('create')==='true') return fine(scrittura?200:403);
  const lista=elenco.exec(path);
  if (lista && req.method==='GET') {
    const prefix='restic/'+path, voci=[];
    let cursor;
    do {
      const pagina=await bucket.list({prefix,cursor});
      for (const o of pagina.objects) voci.push({name:o.key.slice(prefix.length),size:o.size});
      cursor=pagina.truncated?pagina.cursor:undefined;
    } while (cursor);
    return Response.json(voci,{headers:{'content-type':tipo,'cache-control':'no-store'}});
  }
  if (!singolo.test(path)) return fine(404);
  const key='restic/'+path;
  if (req.method==='HEAD' || req.method==='GET') {
    const range=req.headers.get('range');
    if (range && !/^bytes=\d+-\d*$/.test(range)) return fine(416);
    const o=req.method==='HEAD'?await bucket.head(key):await bucket.get(key,range?{range:req.headers}:undefined);
    if (!o) return fine(404);
    const h={'content-type':'application/octet-stream','cache-control':'no-store','content-length':String(o.size),'accept-ranges':'bytes'};
    if(range && o.range) {
      const {offset,length}=o.range;
      h['content-length']=String(length);
      h['content-range']=`bytes ${offset}-${offset+length-1}/${o.size}`;
    }
    return new Response(req.method==='HEAD'?null:o.body,{status:range?206:200,headers:h});
  }
  if (!scrittura && !path.startsWith('locks/')) return fine(403);
  if (req.method==='DELETE' && path.startsWith('locks/')) {await bucket.delete(key);return fine();}
  if (req.method!=='POST' || !req.body) return fine(405);
  const hash=path.split('/')[1];
  const options={onlyIf:{etagDoesNotMatch:'*'}};
  if(hash) options.sha256=hash;
  const r=await bucket.put(key,req.body,options);
  return fine(r || hash ? 200 : 409);
}

export async function rottaFile(req,env) {
  const path=new URL(req.url).pathname.slice(radiceFile.length);
  const h=req.headers.get('authorization')||'';
  let token=h.startsWith('Bearer ')?h.slice(7):'';
  if (h.startsWith('Basic ')) {
    try {const raw=atob(h.slice(6));if(raw.startsWith('surrexi:')) token=raw.slice(8);} catch {}
  }
  if (!token || token.length>160) return new Response(null,{status:403});
  const key=await hashToken(token), dati=archivioSurrexi(env);
  if (path==='piano' && req.method==='POST') return dati.pianoFile(key,await req.json());
  // Il vecchio archivio restic su R2 resta leggibile solo se il bucket è ancora collegato.
  if (!env.ARCHIVIO_FILE) return new Response(null,{status:404});
  const permesso=await dati.permessoFile(key);
  if (!permesso || !path.startsWith('repo/')) return new Response(null,{status:403});
  const nome=path.slice(5);
  const risposta=await oggettoRestic(req,env.ARCHIVIO_FILE,nome,permesso.scrittura);
  if (risposta.ok && req.method==='POST' && /^snapshots\/[0-9a-f]{64}$/.test(nome))
    await dati.ricevutaFile(key,permesso.job,nome.slice(10));
  return risposta;
}
