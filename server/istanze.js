import {chiudiAvvioThunder, configuraThunder, uuidThunder} from './thunder.js';
import {modelliValidi} from './file-istanza.js';
export function origine(p) {
  if (p.provider==='runpod' && /^[a-z0-9]{1,40}$/.test(p.id)) return 'https://'+p.id+'-8000.proxy.runpod.net';
  if (p.provider==='thunder' && uuidThunder.test(p.id)) return 'https://'+p.id+'-8000.thundercompute.net';
  throw Error('Identità istanza non valida.');
}
export const urlClassica = p => origine(p)+(p.provider==='thunder'?'/'+p.accesso:'');
// Attende solo i modelli scelti all'acquisto (Surrexi, Mira o entrambe), poi sposta
// su questa macchina le chat corrispondenti. L'altra chat resta dov'era.
export async function controllaIstanza(st,env) {
  const p=await st.get('istanzaInAttesa');
  if (!p) return;
  const modelli=modelliValidi(p.modelli), surrexi=modelli!=='mira', mira=modelli!=='surrexi';
  const opts={redirect:'manual',signal:AbortSignal.timeout(6000),headers:{'x-surrexi2-token':p.token}};
  const r=await fetch(origine(p)+'/v1/surrexi2/pronto',opts).catch(()=>null);
  const salute=r?.ok && await r.json().catch(()=>null);
  if (!salute || surrexi && !salute.surrexi || mira && !salute.qwen4) {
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
  if (surrexi) {
    const classica=await fetch(urlClassica(p)+'/salute',{redirect:'manual',signal:AbortSignal.timeout(6000)});
    if (!classica.ok || (await classica.json()).pronto!==true) return;
  }
  if (p.provider==='thunder') await chiudiAvvioThunder(env,p.id);
  await st.transaction(async tx=>{
    if ((await tx.get('istanzaInAttesa'))?.id!==p.id) return;
    const {firma,...attiva}=p;
    const fine=Date.now();
    // Prima di questa versione Mira seguiva sempre la macchina di Surrexi: se ora
    // si sposta solo Surrexi, Mira resta sulla macchina precedente.
    const precedente=await tx.get('istanzaAttiva');
    if (!mira && precedente && !await tx.get('istanzaMira')) await tx.put('istanzaMira',precedente);
    if (surrexi) {
      await tx.put({istanzaAttiva:attiva,podurl:urlClassica(p),podPreferito:p.provider==='runpod'?p.id:'',
        podCambiatoQuando:fine,podaggiornato:new Date(fine).toISOString(),ultimoUsoChat:fine});
      await tx.delete('fileSenzaIstanza');
    }
    if (mira) await tx.put({istanzaMira:{...attiva,attivataQuando:fine},ultimoUsoMira:fine});
    await tx.delete('istanzaInAttesa');
  });
}
