const api = 'https://api.thundercompute.com:8443';
// L'«uuid» di Thunder è un codice corto (es. «ijvg2vqh», verificato il 6/12/2026), non un UUID standard.
// Va nell'indirizzo pubblico (https://<uuid>-<porta>.thundercompute.net); porte e cancellazione invece
// vogliono l'indice della macchina (la chiave di /v1/instances/list), che si ricava dall'uuid.
export const uuidThunder = /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i;
const pathIstanza = indice => '/v1/instances/'+encodeURIComponent(indice);
async function indiceThunder(env,uuid,lista) {
  lista=lista || await richiesta(env,'/v1/instances/list');
  for (const [indice,vm] of Object.entries(lista)) if (vm?.uuid===uuid) return indice;
  return null;
}
export const configurato = env => Boolean(env.THUNDER_API_TOKEN && env.THUNDER_SNAPSHOT);
async function richiesta(env, path, method='GET', data) {
  const headers = {'content-type':'application/json'};
  if (path.startsWith('/v1/')) headers.authorization = 'Bearer '+env.THUNDER_API_TOKEN;
  const r = await fetch(api+path,{method,headers,body:data && JSON.stringify(data),redirect:'manual',signal:AbortSignal.timeout(18000)});
  if (r.status===404 && path.endsWith("/delete")) return {};
  if (!r.ok) {
    const testo = r.status===401 || r.status===403 ? 'Chiave Thunder rifiutata: controlla THUNDER_API_TOKEN sul Worker.'
      : r.status===429 ? 'Thunder Compute ha troppe richieste: riprova tra poco.'
      : 'Thunder Compute ha risposto '+r.status+'.';
    throw Object.assign(new Error(testo),{rifiutato:[400,401,403,409,429].includes(r.status),perUtente:true});
  }
  return r.status === 204 ? {} : r.json();
}
export async function offerteThunder(env) {
  const [{pricing},{specs},available,snapshots] = await Promise.all(
    ['/v2/pricing','/v2/specs','/v2/status','/v1/snapshots/list'].map(p=>richiesta(env,p)));
  const snapshot=snapshots.find(s=>s.name===env.THUNDER_SNAPSHOT && s.status?.toUpperCase()==='READY');
  if (!snapshot) throw Object.assign(Error('Su Thunder manca il template «'+env.THUNDER_SNAPSHOT+'» in stato READY. Va creato una volta (guida THUNDER.md) prima di poter acquistare.'),{perUtente:true});
  const offerte=[];
  for (const [k,s] of Object.entries(specs)) {
    if (s.gpuCount!==1 || s.vramGB<40 || available.specs?.[k]!=='available') continue;
    // Scheda grande: oltre a Mira ci stanno immagini (22 GB) e video (32 GB), quindi più disco.
    const disco=Math.max(s.vramGB>=70?200:120,s.storageGB.min,snapshot.minimumDiskSizeGb || 0);
    const cpu=s.vcpuOptions.find(n=>n*s.ramPerVCPUGiB>=48);
    if (!cpu || disco>s.storageGB.max || !(pricing[k]>0) || !(pricing.disk_gb>=0)) continue;
    const prezzo=pricing[k]+(disco-100)*pricing.disk_gb+(cpu-s.vcpuOptions[0])*(pricing.additional_vcpus||0);
    offerte.push({gpu:k.split('_')[0],nome:s.displayName,disco,cpu,prezzoOra:Number(prezzo.toFixed(5))});
  }
  return offerte.sort((a,b)=>a.prezzoOra-b.prezzoOra);
}
export async function ordineThunder(offerta) {
  const chiavi = await crypto.subtle.generateKey('Ed25519',true,['sign','verify']);
  const pub = new Uint8Array(await crypto.subtle.exportKey('raw',chiavi.publicKey));
  const formato = new Uint8Array([0,0,0,11,...new TextEncoder().encode('ssh-ed25519'),0,0,0,32,...pub]);
  const firma = await crypto.subtle.exportKey('jwk',chiavi.privateKey);
  return {provider:'thunder', gpu:offerta.nome,firma,
    publicKey:'ssh-ed25519 '+btoa(String.fromCharCode(...formato))+' surrexi',
    token:crypto.randomUUID()+crypto.randomUUID(),accesso:crypto.randomUUID()};
}
export async function acquistaThunder(env,offerta,ordine) {
  const p = await richiesta(env,'/v1/instances/create','POST',{gpu_type:offerta.gpu,num_gpus:1,
    cpu_cores:offerta.cpu,disk_size_gb:offerta.disco,template:env.THUNDER_SNAPSHOT,
    public_key:ordine.publicKey});
  if (!uuidThunder.test(p.uuid) || !Number.isInteger(p.identifier)) throw Error('Identità Thunder non confermata.');
  return {...ordine,id:p.uuid,numero:p.identifier};
}
export async function ritrovaThunder(env,ordine) {
  const elenco=await richiesta(env,'/v1/instances/list');
  const publicKey=ordine.publicKey.split(' ')[1];
  for (const [numero,vm] of Object.entries(elenco)) {
    if (uuidThunder.test(vm.uuid) && /^\d+$/.test(numero) && vm.sshPublicKeys?.some(k=>k.split(' ')[1]===publicKey))
      return {...ordine,id:vm.uuid,numero:Number(numero)};
  }
  return null;
}
export async function configuraThunder(env,p) {
  const lista=await richiesta(env,'/v1/instances/list');
  const indice=await indiceThunder(env,p.id,lista);
  if (indice===null) return false;
  const vm=lista[indice];
  const port = pathIstanza(indice)+'/ports';
  if (!vm.httpPorts?.includes(8000)) await richiesta(env,port,'PATCH',{add_ports:[8111,8000]});
  const base='https://'+p.id+'-8111.thundercompute.net';
  const payload=JSON.stringify({AFFINITY_TOKEN:await env.VERIFICA.tokenPod(),SURREXI2_TOKEN:p.token,SURREXI_THUNDER_PATH:p.accesso});
  const key=await crypto.subtle.importKey('jwk',p.firma,'Ed25519',false,['sign']);
  const sig=await crypto.subtle.sign('Ed25519',key,new TextEncoder().encode(payload));
  const r=await fetch(base+'/configura',{method:'POST',redirect:'manual',signal:AbortSignal.timeout(6000),
    headers:{'content-type':'application/json','x-firma':btoa(String.fromCharCode(...new Uint8Array(sig)))},body:payload});
  return r.status===204;
}
export async function chiudiAvvioThunder(env,id) {
  const indice=await indiceThunder(env,id);
  if (indice!==null) await richiesta(env,pathIstanza(indice)+'/ports','PATCH',{remove_ports:[8111]});
}
export async function eliminaThunder(env,id) {
  if (!uuidThunder.test(id)) throw Error('Identificativo non valido.');
  const indice=await indiceThunder(env,id);
  if (indice===null) return {}; // già cancellata
  return richiesta(env,pathIstanza(indice)+'/delete','POST',{});
}
