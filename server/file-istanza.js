import {chiaveVolume,hashToken} from './archivio-file.js';
import {verificaCopia,idCommit,cartellaMacchina,tokenMacchine} from './archivio-hf.js';
import {eliminaThunder} from './thunder.js';
import {gql} from './runpod.js';

const J=(o,status=200)=>Response.json(o,{status,headers:{'cache-control':'no-store'}});
const lavoro=tipo=>({id:crypto.randomUUID(),tipo});
// Dal 15/12/2026 le macchine caricano solo Mira: i vecchi valori «surrexi» e «entrambe» contano come «mira».
export const MODELLI=['mira'];
export const modelliValidi=()=>'mira';
export const INTERVALLO_BACKUP_MIN=30;
export async function associaVolume(tx,p,key) {
  const volume=chiaveVolume(p);
  if (await tx.get(volume)) return;
  const precedente=await tx.get('istanzaAttiva');
  const selezionata=await tx.get('fileScelta');
  const fonte=precedente && await tx.get(chiaveVolume(precedente));
  let attendi=null;
  // Disco di rete (RunPod): i file sono già lì e restano tra un pod e l'altro. Niente attesa
  // del backup della macchina precedente e niente ripristino da Hugging Face sopra i file attuali.
  if (p.volumeRete) {
    await tx.put({[volume]:{id:p.id,provider:p.provider,key,attendi:null,copia:null,pronto:false,modelli:modelliValidi(p.modelli),volumeRete:String(p.volumeRete)},
      ['disco:'+key]:volume});
    await tx.delete('fileScelta');
    return;
  }
  // Senza una copia scelta a mano, la macchina in uso salva prima i file più recenti.
  if (fonte?.pronto && !selezionata) {
    attendi=chiaveVolume(precedente);
    await tx.put(attendi,{...fonte,lavoro:fonte.lavoro || lavoro('copia')});
  }
  const copia=selezionata || await tx.get('fileUltima') || null;
  await tx.put({[volume]:{id:p.id,provider:p.provider,key,attendi,copia,pronto:false,modelli:modelliValidi(p.modelli)},
    ['disco:'+key]:volume});
  await tx.delete('fileScelta');
}
export async function pianificaEliminazione(st,provider,id) {
  return st.transaction(async tx=>{
    const ref=chiaveVolume({provider,id}), v=await tx.get(ref);
    if (!v?.pronto) return J({errore:"Il disco deve essere acceso e registrato nel servizio di backup prima della cancellazione."},409);
    const d=await tx.get('fileElimina');
    if (d && d.ref!==ref || await tx.get('istanzaInAttesa') || await tx.get('ordineIstanza'))
      return J({errore:"Attendi il completamento del trasferimento già in corso."},409);
    if (!d) {
      const job=lavoro('elimina');
      await tx.put({[ref]:{...v,lavoro:job},fileElimina:{ref,id,provider,job:job.id,fase:'backup'}});
      await tx.setAlarm(Date.now()+30000);
    }
    return J({ok:true,inCorso:true,nota:"Backup su Hugging Face richiesto. La cancellazione avverrà dopo la verifica della copia."},202);
  });
}
// Backup automatico: ogni macchina pronta salva i propri file ogni «fileIntervalloMin» minuti.
export async function pianificaBackup(st,ora=Date.now()) {
  const intervallo=(await st.get('fileIntervalloMin')) ?? INTERVALLO_BACKUP_MIN;
  if (!intervallo) return 0;
  return st.transaction(async tx=>{
    if (await tx.get('fileElimina')) return 0;
    let n=0;
    for (const [ref,v] of await tx.list({prefix:'volume:'})) {
      if (!v?.pronto || v.lavoro || v.attendi) continue;
      if (ora-(v.ultimoBackup || v.prontoQuando || 0) < intervallo*60000) continue;
      await tx.put(ref,{...v,lavoro:lavoro('periodico')});
      n++;
    }
    return n;
  });
}
// Spegnimento automatico su Thunder (6/12/2026): Thunder non ha «pausa», quindi una macchina senza
// lavoro da «fileSpegnimentoMin» minuti viene salvata e poi cancellata con la procedura normale
// (backup verificato prima della cancellazione). Si riaccende ricomprandola dall'app: il disco torna
// dall'ultima copia. Lavoro = domande a Mira o a Surrexi, oppure la macchina che dice di essere
// occupata (Mira che scrive, immagini, video, lavori di Allusive). Non tocca mai le macchine RunPod.
export const SPEGNIMENTO_MIN=30;
export async function spegniThunderInattive(st,ora=Date.now()) {
  const minuti=(await st.get('fileSpegnimentoMin')) ?? SPEGNIMENTO_MIN;
  if (!minuti) return null;
  if (await st.get('fileElimina') || await st.get('istanzaInAttesa') || await st.get('ordineIstanza')) return null;
  const uso=Math.max((await st.get('ultimoUsoMira')) || 0,(await st.get('ultimoUsoChat')) || 0);
  for (const v of (await st.list({prefix:'volume:'})).values()) {
    if (v?.provider!=='thunder' || !v.pronto || v.lavoro || v.attendi) continue;
    if (ora-Math.max(uso,v.ultimaAttivita || 0,v.prontoQuando || 0) < minuti*60000) continue;
    const r=await pianificaEliminazione(st,'thunder',v.id);
    if (r.status===202) return {id:v.id,minuti};
  }
  return null;
}
export const thunderAccesa=async st=>[...(await st.list({prefix:'volume:'})).values()].some(v=>v?.provider==='thunder');
export async function pianoDisco(st,env,key,msg) {
  const ref=await st.get('disco:'+key);
  if (!ref) return J({errore:'Istanza sconosciuta.'},403);
  const snapshot=msg.snapshot || null;
  // Il commit deve esistere su Hugging Face e portare l'identificativo del lavoro.
  if (msg.azione==='conferma' && (!idCommit.test(snapshot) || !await verificaCopia(env,snapshot,msg.job)))
    return J({errore:'Copia assente su Hugging Face.'},409);
  return st.transaction(async tx=>{
    const v=await tx.get(ref);
    if (!v || v.key!==key) return J({},403);
    if(msg.azione==='ripristinato'){
      if(v.attendi || snapshot!==v.copia) return J({},409);
      await tx.put(ref,{...v,pronto:true,errore:null,prontoQuando:Date.now()});
      return J({ok:true});
    }
    if(msg.azione==='errore'){
      await tx.put(ref,{...v,errore:'Backup o ripristino incompleto. La macchina riprova.'});
      return J({ok:true});
    }
    if(msg.azione==='conferma'){
      if(!v.lavoro || msg.job!==v.lavoro.id) return J({ok:v.ultimoJob===msg.job},v.ultimoJob===msg.job?200:409);
      const data={id:snapshot,origine:v.provider+' '+v.id,cartella:cartellaMacchina(v),quando:new Date().toISOString()};
      await tx.put({[ref]:{...v,lavoro:null,ultimoJob:msg.job,salvata:snapshot,ultimoBackup:Date.now(),errore:null},['fileCopia:'+snapshot]:data});
      const attiva=await tx.get('istanzaAttiva');
      if(!attiva || chiaveVolume(attiva)===ref || !await tx.get('fileUltima')) await tx.put('fileUltima',snapshot);
      const nuova=await tx.get('istanzaInAttesa');
      if(nuova){
        const nref=chiaveVolume(nuova),n=await tx.get(nref);
        if(n?.attendi===ref) await tx.put(nref,{...n,attendi:null,copia:snapshot});
      }
      const d=await tx.get('fileElimina');
      if(d?.ref===ref && d.job===msg.job){
        await tx.put('fileElimina',{...d,fase:'verificato',snapshot});
        await tx.setAlarm(Date.now()+1000);
      }
      return J({ok:true});
    }
    if(msg.azione!=='leggi') return J({},400);
    // La macchina Thunder dice a ogni giro (15 s) se sta lavorando: conta per lo spegnimento automatico.
    if(msg.occupata===true && v.provider==='thunder') await tx.put(ref,{...v,ultimaAttivita:Date.now()});
    const d=await tx.get('fileElimina');
    const fonte=v.copia ? await tx.get('fileCopia:'+v.copia) : null;
    return J({id:v.id,attendi:Boolean(v.attendi),snapshot:v.copia,copiaCartella:fonte?.cartella || null,
      // «lavoro» c'è sempre (null se non c'è nulla da salvare): il supervisore lo legge a ogni giro.
      pronto:Boolean(v.pronto),lavoro:v.lavoro || null,fermo:d?.ref===ref,modelli:modelliValidi(v.modelli),
      hf:{repo:String(env.HF_ARCHIVIO_REPO || ''),token:tokenMacchine(env),cartella:cartellaMacchina(v)}});
  });
}
export async function eliminaVerificata(st,env) {
  const d=await st.get('fileElimina');
  if(!d) return false;
  await st.setAlarm(Date.now()+30000);
  if(d.fase!=='verificato') return true;
  const copia=await st.get('fileCopia:'+d.snapshot);
  if(!copia || !await verificaCopia(env,d.snapshot)) return true;
  await terminaMacchina(env,d.provider,d.id);
  await st.transaction(async tx=>{
    if((await tx.get('fileElimina'))?.job!==d.job) return;
    await liberaMacchina(tx,d.provider,d.id,d.snapshot);
    await tx.delete('fileElimina');
    await tx.put('fileUltimaEliminazione',{id:d.id,snapshot:d.snapshot});
  });
  return false;
}
export async function terminaMacchina(env,provider,id) {
  if(provider==='thunder') return eliminaThunder(env,id);
  if(!/^[a-z0-9]{1,40}$/.test(id)) throw Error('ID RunPod non valido');
  const r=await gql(fetch,env.RUNPOD_API_KEY,'query { pod(input: {podId: "'+id+'"}) { id } }');
  if(r?.pod?.id===id) await gql(fetch,env.RUNPOD_API_KEY,'mutation { podTerminate(input: {podId: "'+id+'"}) }');
}
// Toglie la macchina dal registro e dalle chat che usava.
export async function liberaMacchina(tx,provider,id,snapshot) {
  const ref=chiaveVolume({provider,id});
  const attiva=await tx.get('istanzaAttiva');
  if(attiva && chiaveVolume(attiva)===ref){
    await tx.delete('istanzaAttiva');
    await tx.put({podurl:'',podPreferito:'',fileSenzaIstanza:true});
    if(snapshot) await tx.put('fileUltima',snapshot);
  }
  const mira=await tx.get('istanzaMira');
  if(mira && chiaveVolume(mira)===ref) await tx.put('istanzaMira',{spenta:true});
  const v=await tx.get(ref);
  if(v) await tx.delete('disco:'+v.key);
  await tx.delete([ref,'thunder:'+id]);
}
export {hashToken};
