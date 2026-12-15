import {chiudiAvvioThunder, configuraThunder, uuidThunder} from './thunder.js';
export function origine(p) {
  if (p.provider==='runpod' && /^[a-z0-9]{1,40}$/.test(p.id)) return 'https://'+p.id+'-8000.proxy.runpod.net';
  if (p.provider==='thunder' && uuidThunder.test(p.id)) return 'https://'+p.id+'-8000.thundercompute.net';
  throw Error('Identità istanza non valida.');
}
export const urlClassica = p => origine(p)+(p.provider==='thunder'?'/'+p.accesso:'');
// Attende Mira, poi sposta su questa macchina la sua chat.
export async function controllaIstanza(st,env) {
  const p=await st.get('istanzaInAttesa');
  if (!p) return;
  const opts={redirect:'manual',signal:AbortSignal.timeout(6000),headers:{'x-surrexi2-token':p.token}};
  const r=await fetch(origine(p)+'/v1/surrexi2/pronto',opts).catch(()=>null);
  const salute=r?.ok && await r.json().catch(()=>null);
  if (!salute || !salute.qwen4) {
    if (p.provider==='thunder' && p.firma && await configuraThunder(env,p)) {
      await st.transaction(async tx=>{
        if ((await tx.get('istanzaInAttesa'))?.id!==p.id) return;
        const {firma,...configurata}=p;
        await tx.put('istanzaInAttesa',configurata);
      });
      await chiudiAvvioThunder(env,p.id);
    }
    return;
  }
  const volume=await st.get('volume:'+p.provider+':'+p.id);
  if (!volume?.pronto || volume.attendi) return;
  if (p.provider==='thunder') await chiudiAvvioThunder(env,p.id);
  await st.transaction(async tx=>{
    if ((await tx.get('istanzaInAttesa'))?.id!==p.id) return;
    const {firma,...attiva}=p;
    const fine=Date.now();
    await tx.put({istanzaMira:{...attiva,attivataQuando:fine},ultimoUsoMira:fine});
    await tx.delete('istanzaInAttesa');
  });
}
