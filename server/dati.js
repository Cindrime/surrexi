import {associaVolume,pianificaEliminazione,pianoDisco,eliminaVerificata,hashToken,pianificaBackup,liberaMacchina,terminaMacchina,modelliValidi,INTERVALLO_BACKUP_MIN,SPEGNIMENTO_MIN,spegniThunderInattive,thunderAccesa} from './file-istanza.js';
import {archivioConfigurato} from './archivio-hf.js';
import {chiaveVolume} from './archivio-file.js';
// Archivio di Surrexi (1/12/2026): un Durable Object tutto suo, separato da quello del gioco.
// I dati arrivano dal gioco gruppo per gruppo: la prima volta che serve un gruppo, si copiano
// le sue chiavi (ingresso «Verifica» del gioco) e da lì in poi si leggono e scrivono solo qui.
import { DurableObject } from "cloudflare:workers";
import { COPPIE_CALIBRA, RIPETUTE_CALIBRA } from "./calibra.js";
import { destinazioneChat2 } from "./destinazione-chat2.js";
import { pcMira } from "./pc-mira.js";
import { sorvegliaDO } from "./surrexi/sorveglia.js";
import { PREDEFINITE, soglieValide, valutaSpese } from "./spese-macchine.js";
import { idPodDaUrl, leggiStoricoCosti, riconciliaPod, podUrlAggiornato, spegniSeAcceso, spegniMiraSeInattiva, storicoAdd, inviaNotifichePush } from "./pod.js";

import {gql} from "./runpod.js";
import {controllaIstanza, origine} from "./istanze.js";
import {acquistaThunder, ordineThunder, ritrovaThunder, configurato, offerteThunder, eliminaThunder} from "./thunder.js";
// Gruppi già spostati e le chiavi che si portano dietro (prefissi dell'archivio del gioco).
export const GRUPPI = {
  base: {
    rotte: ["/api/aehtra/lotto-progresso", "/api/aehtra/lotto-stato", "/api/aehtra/personalita", "/api/aehtra/calibra"],
    prefissi: ["lottoProg", "lottoStato", "personalita", "cc:", "cs:", "cv:"],
  },
  // Pod e costi (2/12/2026): le rotte le gestisce rottaPod; la copia dal gioco avviene alla prima chiamata
  pod: {
    rotte: [],
    prefissi: ["storico", "tariffaOraria", "podurl", "podaggiornato", "podCambiatoQuando", "podSistematoQuando:", "ultimoUsoChat", "ultimoAvvioRichiesto", "tokenFcm"],
  },
};
export function gruppoDi(percorso) {
  for (const [nome, g] of Object.entries(GRUPPI)) if (g.rotte.includes(percorso)) return nome;
  return null;
}
const J = (o, st = 200) => Response.json(o, { status: st });

export class Dati extends DurableObject {
  constructor(ctx, env) { super(ctx, env); this.copie = {}; this.memoPod = {}; }

  // Copia (una volta sola) le chiavi del gruppo dal gioco. Restituisce lo stato del gruppo.
  async assicura(nome, pulisci = false) {
    const st = this.ctx.storage, k = "gruppo:" + nome;
    const stato = await st.get(k);
    if (stato && stato.attivo && !pulisci) return stato;
    if (!this.copie[nome]) {
      this.copie[nome] = (async () => {
        const g = GRUPPI[nome], conti = {};
        if (pulisci) for (const pref of g.prefissi) { const vecchie = [...(await st.list({ prefix: pref })).keys()]; for (let i = 0; i < vecchie.length; i += 100) await st.delete(vecchie.slice(i, i + 100)); }
        for (const pref of g.prefissi) {
          let dopo = null, n = 0;
          for (let giro = 0; giro < 500; giro++) {
            const r = await this.env.VERIFICA.esporta(pref, dopo);
            const voci = r.voci || [];
            for (let i = 0; i < voci.length; i += 100) await st.put(Object.fromEntries(voci.slice(i, i + 100)));
            n += voci.length;
            if (r.finito || !r.dopo) break;
            dopo = r.dopo;
          }
          conti[pref] = n;
        }
        const s = { attivo: true, quando: new Date().toISOString(), copiate: conti };
        await st.put(k, s);
        return s;
      })().finally(() => { delete this.copie[nome]; });
    }
    return this.copie[nome];
  }


  // ---- Pod e costi (2/12/2026: dal gioco a Surrexi). Chiamato dal gioco con l'ingresso «Pod».
  cxPod() { return { st: this.ctx.storage, env: this.env, memo: this.memoPod, scrivi: true }; }
  async preparaIstanza(p) {
    origine(p);
    const key=await hashToken(p.token);
    const st = this.ctx.storage;
    await st.transaction(async tx => {
      await associaVolume(tx,p,key);
      if (p.provider === "thunder") await tx.put("thunder:"+p.id, {id:p.id, numero:p.numero, gpu:p.gpu});
      await tx.put("istanzaInAttesa",p);
      await tx.delete("ordineIstanza");
      await tx.setAlarm(Date.now()+3000);
    });
  }
  async prenotaOrdine(dettagli) {
    return this.ctx.storage.transaction(async tx=>{
      if (await tx.get("fileElimina") || await tx.get("ordineIstanza") || await tx.get("istanzaInAttesa")) return false;
      await tx.put("ordineIstanza",{...dettagli,quando:Date.now()});
      await tx.setAlarm(Date.now()+60000);
      return true;
    });
  }
  async annullaOrdine() { await this.ctx.storage.delete("ordineIstanza"); }
  // Una macchina appena comprata e non ancora pronta non ha file nuovi da salvare:
  // si può chiudere subito. Restituisce null se la macchina non è in preparazione.
  async annullaPreparazione(provider,id) {
    const st=this.ctx.storage, p=await st.get("istanzaInAttesa");
    if (p?.provider!==provider || p.id!==id) return null;
    if ((await st.get("volume:"+provider+":"+id))?.pronto) return null;
    await terminaMacchina(this.env,provider,id);
    await st.transaction(async tx=>{
      if ((await tx.get("istanzaInAttesa"))?.id!==id) return;
      await liberaMacchina(tx,provider,id,null);
      await tx.delete("istanzaInAttesa");
    });
    return J({ok:true,annullata:true,nota:"Preparazione annullata e macchina chiusa."});
  }
  // Stato di una macchina nel registro dei backup (per il pannello RunPod).
  async macchinaGestita(provider,id) {
    const st=this.ctx.storage, v=await st.get("volume:"+provider+":"+id);
    return {gestita:Boolean(v),pronta:Boolean(v?.pronto),inAttesa:(await st.get("istanzaInAttesa"))?.id===id};
  }
  async chiudiSenzaBackup(provider,id) {
    await terminaMacchina(this.env,provider,id);
    await this.ctx.storage.transaction(tx=>liberaMacchina(tx,provider,id,null));
  }
  async chatAttiva({sfondo=false}={}) {
    // Mira può stare su una macchina diversa da Surrexi (scelta all'acquisto).
    const st = this.ctx.storage, mira = await st.get("istanzaMira");
    // ultimoUso: ultima domanda vera a Mira o in chat. Serve ai lavori di fondo per partire solo
    // quando la macchina è già sveglia per qualcuno.
    const ultimoUso = async () => Math.max((await st.get("ultimoUsoMira")) || 0, (await st.get("ultimoUsoChat")) || 0);
    if (mira && !mira.spenta) {
      // Ogni richiesta a Mira passa da qui: è il contatore del suo spegnimento automatico.
      // Un lavoro di fondo (sfondo) non conta: non deve tenere accesa la macchina.
      if (!sfondo) await st.put("ultimoUsoMira", Date.now());
      // accesso: percorso segreto della macchina Thunder per le rotte classiche (voce): lo usa Allusive.
      return {provider:mira.provider,id:mira.id,token:mira.token,...(mira.accesso?{accesso:mira.accesso}:{}),ultimoUso:await ultimoUso()};
    }
    if (mira) return null;
    const p = await st.get("istanzaAttiva");
    // Anche quando Mira non ha una macchina sua e risponde la macchina «attiva», la domanda va contata:
    // senza questo il pod si spegneva «per mancanza di domande» mentre Andrei scriveva (15/12/2026).
    if (p && !sfondo) await st.put("ultimoUsoMira", Date.now());
    return p ? {provider:p.provider,id:p.id,token:p.token,...(p.accesso?{accesso:p.accesso}:{}),ultimoUso:await ultimoUso()} : null;
  }
  // ---- Lavori seguiti (15/12/2026): immagini e video di Mira rimasti in coda mentre l'app è chiusa.
  // L'allarme chiede al pod a che punto sono e manda una notifica push quando sono pronti.
  async seguiLavoro(v) {
    const st = this.ctx.storage;
    if (!/^[0-9a-f]{12}$/.test(String(v?.lavoro || "")) || !["video", "immagine"].includes(v?.tipo)) return false;
    if ((await st.list({ prefix: "seguito:" })).size >= 20) return false;
    await st.put("seguito:" + v.lavoro, { tipo: v.tipo, lavoro: v.lavoro, testo: String(v.testo || "").slice(0, 120), creato: Date.now() });
    const al = await st.getAlarm();
    if (!al || al > Date.now() + 30000) await st.setAlarm(Date.now() + 30000);
    return true;
  }
  async smettiDiSeguire(lavoro) {
    if (/^[0-9a-f]{12}$/.test(String(lavoro || ""))) await this.ctx.storage.delete("seguito:" + lavoro);
  }
  // true se resta qualche lavoro da seguire.
  async controllaSeguiti() {
    const st = this.ctx.storage, seguiti = [...(await st.list({ prefix: "seguito:" })).values()];
    if (!seguiti.length) return false;
    let pod = null;
    try { pod = (await this.chatAttiva({ sfondo: true })) || (await destinazioneChat2(this.env, { sfondo: true })); } catch (e) {}
    const cx = this.cxPod();
    for (const l of seguiti) {
      if (Date.now() - l.creato > 3 * 3600 * 1000) { await st.delete("seguito:" + l.lavoro); continue; }
      if (!pod?.token) continue;
      const thunder = pod.provider === "thunder" && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
      if (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id)) continue;
      const host = thunder ? pod.id + "-8000.thundercompute.net" : pod.id + "-8000.proxy.runpod.net";
      let r;
      try {
        r = await fetch("https://" + host + (l.tipo === "video" ? "/v1/surrexi2/video" : "/v1/surrexi2/immagini"), {
          method: "POST", redirect: "manual", body: JSON.stringify({ lavoro: l.lavoro }),
          headers: { "content-type": "application/json", "x-surrexi2-token": pod.token }, signal: AbortSignal.timeout(20000),
        });
      } catch (e) { continue; } // ancora al lavoro o macchina lenta: si riprova al prossimo giro
      try { await r.body?.cancel(); } catch (e) {}
      const cosa = l.tipo === "video" ? "Il video" : "L'immagine";
      if (r.status === 200) {
        await st.delete("seguito:" + l.lavoro);
        await inviaNotifichePush(cx, cosa + " di Mira è pronto", (l.testo ? "«" + l.testo + "»: " : "") + "apri Mira per vederlo.");
      } else if ((r.status === 503 && l.tipo === "video") || r.status === 404) {
        await st.delete("seguito:" + l.lavoro);
        if (r.status === 503) await inviaNotifichePush(cx, cosa + " di Mira non è riuscito", "Apri Mira per vedere cosa è successo e riprovare.");
      }
    }
    return (await st.list({ prefix: "seguito:", limit: 1 })).size > 0;
  }
  // ---- Mira sul PC (15/12/2026): vedi pc-mira.js.
  async pc(metodo, ...arg) {
    if (!["abbina", "collega", "stato", "scollega", "comando", "leggiComando"].includes(metodo)) return null;
    return pcMira[metodo](this.ctx.storage, ...arg);
  }
  // Sorveglia una pagina (15/12/2026): vedi surrexi/sorveglia.js. avvisa manda la notifica push.
  async sorveglia(metodo, ...arg) {
    if (metodo === "avvisa") return inviaNotifichePush(this.cxPod(), ...arg);
    if (!["elenco", "aggiungi", "togli", "aggiorna"].includes(metodo)) return null;
    return sorvegliaDO[metodo](this.ctx.storage, ...arg);
  }
  // Spese delle macchine con soglia (15/12/2026): vedi spese-macchine.js.
  async speseMacchine(metodo, arg) {
    const st = this.ctx.storage;
    const soglie = {...PREDEFINITE, attivo: true, ...((await st.get("spese-soglie")) || {})};
    if (metodo === "leggi") return {soglie, ultimo: (await st.get("spese-ultimo")) || null};
    if (metodo === "imposta") {
      const v = soglieValide(arg);
      if (!v) return {errore: "Soglie non valide."};
      await st.put("spese-soglie", v);
      return {soglie: v};
    }
    if (metodo === "controlla") {
      const {avviso, avvisi} = valutaSpese(arg, soglie, (await st.get("spese-avvisi")) || {});
      await st.put("spese-avvisi", avvisi);
      await st.put("spese-ultimo", {...arg, quando: Date.now()});
      if (avviso) await inviaNotifichePush(this.cxPod(), avviso.titolo, avviso.corpo);
      return {avviso};
    }
    return null;
  }
  async pcDalPC(token, metodo, ...arg) {
    const pc = await pcMira.pcDaToken(this.ctx.storage, token);
    if (!pc) return {nonAutorizzato: true};
    if (metodo === "prossimo") return {comando: await pcMira.prossimo(this.ctx.storage, pc)};
    if (metodo === "esito") return {ok: await pcMira.esito(this.ctx.storage, ...arg)};
    return null;
  }
  async pianoFile(key,msg) { return pianoDisco(this.ctx.storage,this.env,key,msg); }
  async permessoFile(key) {
    const st=this.ctx.storage,ref=await st.get('disco:'+key),v=ref && await st.get(ref);
    return v && v.key===key ? {scrittura:Boolean(v.lavoro),job:v.lavoro?.id} : null;
  }
  async ricevutaFile(key,job,snapshot) {
    await this.ctx.storage.transaction(async tx=>{
      const ref=await tx.get('disco:'+key),v=ref && await tx.get(ref);
      if(v?.lavoro?.id===job && job) await tx.put('ricevutaFile:'+snapshot,{key,job});
    });
  }
  async cancellaConBackup(provider,id) { return pianificaEliminazione(this.ctx.storage,provider,id); }
  async gestisciThunder(azione, corpo) {
    const st=this.ctx.storage;
    const stato = async () => {
      const pending=await st.get("istanzaInAttesa"), active=await st.get("istanzaAttiva");
      const lista=Array.from((await st.list({prefix:"thunder:"})).values()).map(p=>({...p,
        fase:p.id===active?.id?"attiva":p.id===pending?.id?"preparazione":"inattiva"}));
      const archivi=Array.from((await st.list({prefix:'fileCopia:'})).values()).sort((a,b)=>b.quando.localeCompare(a.quando));
      const d=await st.get('fileElimina');
      const v=d && await st.get(d.ref);
      const archivio=archivioConfigurato(this.env), mira=await st.get("istanzaMira");
      const volumi=Array.from((await st.list({prefix:"volume:"})).values());
      const ultimo=Math.max(0,...volumi.map(x=>x?.ultimoBackup || 0));
      const inAttesa=pending && await st.get("volume:"+pending.provider+":"+pending.id);
      return {archivioDisponibile:archivio,archivioProvider:"huggingface",copie:archivi.slice(0,100),copiaScelta:await st.get('fileScelta') || null,
        cancellazione:d?{id:d.id,fase:v?.errore || d.fase}:null,
        tokenConfigurato:Boolean(this.env.THUNDER_API_TOKEN),templateConfigurato:Boolean(this.env.THUNDER_SNAPSHOT),
        configurato:configurato(this.env) && archivio,istanze:lista, preparazione:pending?.id || null, attiva:active?.id || null,
        surrexiSu:active?.id || null, miraSu:mira ? (mira.spenta ? null : mira.id) : active?.id || null,
        puoAnnullarePreparazione:Boolean(pending && !inAttesa?.pronto),
        intervalloBackup:(await st.get('fileIntervalloMin')) ?? INTERVALLO_BACKUP_MIN,
        spegnimentoMin:(await st.get('fileSpegnimentoMin')) ?? SPEGNIMENTO_MIN,
        ultimoBackup:ultimo ? new Date(ultimo).toISOString() : null,
        ordineInCorso:Boolean(await st.get("ordineIstanza"))};
    };
    if (azione==="stato") return J(await stato());
    if(azione==='ripristino'){
      if(corpo.id && !await st.get('fileCopia:'+corpo.id))return J({errore:"Copia non trovata."},404);
      if(corpo.id)await st.put('fileScelta',corpo.id);else await st.delete('fileScelta');
      return J({ok:true});
    }
    if(azione==='backup'){
      const minuti=Number(corpo.intervalloMin);
      if(![0,30,60,180,360,720,1440].includes(minuti)) return J({errore:"Intervallo non valido."},400);
      await st.put('fileIntervalloMin',minuti);
      return J({ok:true,intervalloBackup:minuti});
    }
    if(azione==='spegnimento'){
      const minuti=Number(corpo.minuti);
      if(![0,15,30,60,120].includes(minuti)) return J({errore:"Minuti non validi."},400);
      await st.put('fileSpegnimentoMin',minuti);
      return J({ok:true,spegnimentoMin:minuti});
    }
    // Sblocca il tasto «Compra» quando un ordine o una preparazione restano sospesi.
    // Non chiude né cancella macchine: toglie solo il segno «in corso».
    if(azione==='sblocca'){
      if(corpo.cosa==='ordine'){ await this.annullaOrdine(); return J({ok:true}); }
      if(corpo.cosa==='preparazione'){
        const ok=await st.transaction(async tx=>{
          const p=await tx.get("istanzaInAttesa");
          if(!p || p.id!==corpo.id) return false;
          await tx.delete("istanzaInAttesa");
          return true;
        });
        return ok?J({ok:true}):J({errore:"Nessuna preparazione con questo identificativo."},409);
      }
      return J({errore:"Cosa sbloccare?"},400);
    }
    if (!configurato(this.env)) return J({errore:"Configura il token Thunder, il template privato e l’archivio Hugging Face sul server."},503);
    if (azione==="elimina") {
      const p=await st.get("thunder:"+corpo.id);
      if (!p || corpo.conferma!==p.id) return J({errore:"Conferma l’identificativo dell’istanza."},400);
      const annullata=await this.annullaPreparazione("thunder",p.id);
      if (annullata) return annullata;
      return this.cancellaConBackup("thunder",p.id);
    }
    const offerte=await offerteThunder(this.env);
    if (azione==="offerte") return J({offerte});
    const scelta=offerte.find(o=>o.gpu===corpo.gpu && o.prezzoOra===corpo.prezzoOra);
    if (!scelta) return J({errore:"Disponibilità o prezzo cambiati. Riapri le offerte."},409);
    const ordine={...await ordineThunder(scelta),modelli:modelliValidi(corpo.modelli)};
    if (!await this.prenotaOrdine(ordine)) return J({errore:"C’è già un acquisto o un trasferimento in corso."},409);
    try {
      const p=await acquistaThunder(this.env,scelta,ordine);
      await this.preparaIstanza(p);
      return J({ok:true,id:p.id});
    } catch (e) {
      // Una risposta esplicita di rifiuto non ha allocato una macchina.
      if (e.rifiutato) await this.annullaOrdine();
      return J({errore:e.rifiutato?e.message:"Acquisto da verificare sul provider prima di ripeterlo."},502);
    }
  }
  async rottaPod(percorso, metodo, cerca, corpo) {
    const stato = await this.assicura("pod");
    if (!(await this.ctx.storage.getAlarm())) await this.ctx.storage.setAlarm(Date.now() + 15 * 60 * 1000);
    void stato;
    const st = this.ctx.storage, cx = this.cxPod(), q = new URLSearchParams(cerca || "");
    const json = () => { try { return JSON.parse(corpo || "{}"); } catch (e) { return null; } };
    const urlOk = (u) => /^https:\/\/[\w.-]+\.proxy\.runpod\.net$/.test(u);
    switch (percorso) {
      case "/api/aehtra/macchina": return J(await riconciliaPod(cx, q.get("forza") === "1"));
      case "/api/aehtra/pod-scelto": {
        const j = json(); if (!j) return new Response("json", { status: 400 });
        const url = String(j.url || "").trim(); if (!urlOk(url)) return new Response("url", { status: 400 });
        await st.transaction(async tx=>{
          const scelta=await tx.get("sceltaManuale");
          if ((await tx.get("istanzaAttiva") || await tx.get("istanzaInAttesa")) &&
              (scelta?.id!==idPodDaUrl(url) || Date.now()-scelta.quando>60000)) return;
          if (await tx.get("fileElimina")) return;
          await tx.delete(["istanzaAttiva","istanzaInAttesa","sceltaManuale","fileSenzaIstanza"]);
          await tx.put({podurl:url,podaggiornato:new Date().toISOString(),podCambiatoQuando:Date.now()});
        });
        return J({ ok: true, url });
      }
      case "/api/aehtra/pod": {
        if (metodo === "POST") {
          const j = json(); if (!j) return new Response("json", { status: 400 });
          const url = String(j.url || "").trim(); if (!urlOk(url)) return new Response("url", { status: 400 });
          if (await st.get("fileSenzaIstanza") || await st.get("istanzaAttiva") || await st.get("istanzaInAttesa") || await st.get("ordineIstanza")) return J({ok:true});
          await st.put("podurl", url); await st.put("podaggiornato", new Date().toISOString());
          return J({ ok: true, url });
        }
        const url = await podUrlAggiornato(cx);
        return J({ url, aggiornato: (await st.get("podaggiornato")) || null });
      }
      case "/api/aehtra/pod-preferito": {
        if (metodo === "POST") {
          const j = json(); if (!j) return new Response("json", { status: 400 });
          const id = String(j.id || "").replace(/[^a-zA-Z0-9]/g, "").slice(0, 40);
          if (!id) return new Response("id", { status: 400 });
          await st.put({podPreferito:id,sceltaManuale:{id,quando:Date.now()}});
          return J({ ok: true, id });
        }
        return J({ id: (await st.get("podPreferito")) || null });
      }
      case "/api/aehtra/podurl-attuale": {
        // Le operazioni privilegiate del vecchio gestore RunPod non si applicano a Thunder.
        if ((await st.get("istanzaAttiva"))?.provider==="thunder") return J({url:null});
        return J({url:await podUrlAggiornato(cx)});
      }
      case "/api/aehtra/usato": await st.put("ultimoUsoChat", Date.now()); return J({ ok: true });
      case "/api/aehtra/ultimo-avvio":
        if (metodo === "POST") { await st.put("ultimoAvvioRichiesto", Date.now()); return J({ ok: true }); }
        return J({ quando: (await st.get("ultimoAvvioRichiesto")) || 0 });
      case "/api/aehtra/auto-stato":
        return J({ ultimoUsoChat: (await st.get("ultimoUsoChat")) || null, ultimoAvvioRichiesto: (await st.get("ultimoAvvioRichiesto")) || null });
      case "/api/aehtra/notifiche-token": {
        const j = json(); if (!j) return new Response("json", { status: 400 });
        const token = String(j.token || "").trim(); if (!token) return new Response("token", { status: 400 });
        const set = new Set((await st.get("tokenFcm")) || []); set.add(token);
        await st.put("tokenFcm", Array.from(set));
        return J({ ok: true });
      }
      case "/api/aehtra/token-fcm": {
        if (metodo === "DELETE") {
          const j = json() || {}; const via = new Set(Array.isArray(j.token) ? j.token : []);
          await st.put("tokenFcm", ((await st.get("tokenFcm")) || []).filter((t) => !via.has(t)));
          return J({ ok: true });
        }
        return J({ token: (await st.get("tokenFcm")) || [] });
      }
      case "/api/aehtra/storico-add": { const j = json() || {}; await storicoAdd(cx, j.tipo, j.motivo); return J({ ok: true }); }
      case "/api/aehtra/tariffa": {
        if (metodo === "POST") {
          const j = json(); if (!j) return new Response("json", { status: 400 });
          const v = Number(j.tariffaOraria);
          await st.put("tariffaOraria", Number.isFinite(v) && v >= 0 ? Math.min(v, 50) : 0);
          return J({ ok: true });
        }
        return J({ tariffaOraria: (await st.get("tariffaOraria")) || 0 });
      }
      case "/api/aehtra/pod-riepilogo": {
        const l = await leggiStoricoCosti(st);
        return J({ costi: l.costi, storico: l.storico, pod: {
          url: (await st.get("podurl")) || "", aggiornato: (await st.get("podaggiornato")) || null,
          ultimoUsoChat: (await st.get("ultimoUsoChat")) || null, ultimoAvvioRichiesto: (await st.get("ultimoAvvioRichiesto")) || null } });
      }
    }
    return J({ errore: "rotta non trovata" }, 404);
  }

  // Controllo ogni 15 minuti: tiene in ordine storico e tariffa e spegne il pod dopo un'ora senza domande.
  async alarm() {
    const st=this.ctx.storage;
    if (await eliminaVerificata(st,this.env)) return;
    // Lavori seguiti: finché ce n'è uno si ricontrolla ogni 30 secondi (gli altri controlli restano come prima).
    let seguiti = false;
    try { seguiti = await this.controllaSeguiti(); } catch (e) {}
    if (seguiti) await st.setAlarm(Date.now() + 30000);
    try { await pianificaBackup(st); } catch { /* Riprova al prossimo allarme. */ }
    const ordine=await st.get("ordineIstanza");
    if (ordine) {
      await st.setAlarm(Date.now()+60000);
      let trovata;
      try {
        if (ordine.provider==="thunder") trovata=await ritrovaThunder(this.env,ordine);
        else {
          const resp=await gql(fetch,this.env.RUNPOD_API_KEY,"query { myself { pods { id env } } }");
          const vm=resp.myself.pods.find(p=>p.env?.some(v=>v==="SURREXI2_TOKEN="+ordine.token || (v.key==="SURREXI2_TOKEN" && v.value===ordine.token)));
          if (vm) trovata={...ordine,id:vm.id};
        }
        if (trovata && (await st.get("ordineIstanza"))?.token===ordine.token) await this.preparaIstanza(trovata);
      } catch { /* Il provider può essere ancora indisponibile. */ }
      if (!trovata) return;
    }
    if (await st.get("istanzaInAttesa")) {
      await st.setAlarm(Date.now()+30000);
      try { await controllaIstanza(st,this.env); } catch { /* Il prossimo allarme riprova. */ }
      if (await st.get("istanzaInAttesa")) return;
    }
    // Con soli lavori seguiti i controlli pesanti (RunPod, spegnimenti) restano ogni 5 minuti al massimo.
    if (seguiti) {
      const pieno = (await st.get("ultimoControlloPieno")) || 0;
      if (Date.now() - pieno < 5 * 60 * 1000) return;
      await st.put("ultimoControlloPieno", Date.now());
    }
    const cx = this.cxPod();
    try { await riconciliaPod(cx, true); } catch (e) {}
    try {
      // Le domande a Mira contano per la macchina registrata come «classica» se è anche quella di Mira,
      // oppure se Mira non ha una macchina sua (allora risponde proprio lei).
      const mira = await st.get("istanzaMira"), podurl = (await st.get("podurl")) || "";
      const insieme = !mira || mira.spenta || idPodDaUrl(podurl) === mira.id;
      const ultimo = Math.max((await st.get("ultimoUsoChat")) || 0, insieme ? (await st.get("ultimoUsoMira")) || 0 : 0);
      if (ultimo && Date.now() - ultimo > 60 * 60 * 1000) await spegniSeAcceso(cx);
    } catch (e) {}
    try { await spegniMiraSeInattiva(cx); } catch (e) {}
    try {
      const spenta=await spegniThunderInattive(st);
      if (spenta) {
        await storicoAdd(cx, "spegnimento", "Thunder: automatico ("+spenta.minuti+" minuti senza lavoro)");
        await inviaNotifichePush(cx, "Thunder si sta spegnendo", spenta.minuti+" minuti senza lavoro: salvo i file e poi chiudo la macchina. Per riaccenderla usa Acquista su Thunder nell'app.");
        return;
      }
    } catch (e) {}
    // Con una macchina Thunder accesa si controlla ogni 5 minuti, così si spegne in tempo.
    await this.ctx.storage.setAlarm(seguiti ? Date.now() + 30000 : Date.now() + (await thunderAccesa(st) ? 5 : 15) * 60 * 1000);
  }

  // Diagnosi leggera (nessun dato sensibile): serve a controllare che l'allarme del pod giri.
  async diagnosiPod() {
    const st = this.ctx.storage, al = await st.getAlarm();
    return { allarme: al ? new Date(al).toISOString() : null, storicoN: (await st.get("storicoN")) || 0,
      ultimoUsoChat: (await st.get("ultimoUsoChat")) || null, tariffaOraria: (await st.get("tariffaOraria")) || 0,
      ultimaRiconciliazione: this.memoPod.ultimaRiconciliazione ? new Date(this.memoPod.ultimaRiconciliazione).toISOString() : null,
      macchina: this.memoPod.macchinaCache ? { stato: this.memoPod.macchinaCache.stato || null, errore: this.memoPod.macchinaCache.errore || null } : null };
  }

  async statoGruppi() {
    const out = {};
    for (const nome of Object.keys(GRUPPI)) out[nome] = (await this.ctx.storage.get("gruppo:" + nome)) || { attivo: false };
    return out;
  }

  // Le rotte del gruppo «base», come erano nel gioco. auth = { admin, pod, chi }
  async rotta(percorso, metodo, cerca, corpo, auth) {
    const st = this.ctx.storage, q = new URLSearchParams(cerca || "");
    const json = () => { try { return JSON.parse(corpo || "{}"); } catch (e) { return {}; } };

    if (percorso === "/api/aehtra/lotto-progresso") {
      if (metodo === "POST") {
        if (!auth.admin && !auth.pod) return J("no", 403);
        await st.put("lottoProg", { ...json(), quando: new Date().toISOString() });
        return J({ ok: true });
      }
      return J({ progresso: (await st.get("lottoProg")) || null });
    }
    if (percorso === "/api/aehtra/lotto-stato") {
      const righe = (await st.get("lottoStato")) || [];
      if (metodo === "POST") {
        if (!auth.admin && !auth.pod) return J("no", 403);
        const r = String(json().riga || "").slice(0, 400);
        if (/\binizio$/.test(r)) righe.length = 0;
        righe.push(new Date().toISOString().slice(0, 10) + " " + r);
        await st.put("lottoStato", righe.slice(-150));
        return J({ ok: true });
      }
      return J({ righe });
    }
    if (percorso === "/api/aehtra/personalita") {
      const attuale = (await st.get("personalita")) || { carattere: "", voce: "", versioneVoce: 1 };
      if (metodo === "POST") {
        if (!auth.admin) return J("no", 403);
        let j; try { j = JSON.parse(corpo || ""); } catch (e) { return new Response("json", { status: 400 }); }
        const nuova = { ...attuale };
        if (typeof j.carattere === "string") nuova.carattere = j.carattere.trim().slice(0, 1500);
        if (typeof j.voce === "string" && j.voce.trim().slice(0, 600) !== (attuale.voce || "")) {
          nuova.voce = j.voce.trim().slice(0, 600);
          nuova.versioneVoce = (attuale.versioneVoce || 1) + 1;
        }
        nuova.aggiornata = Date.now();
        await st.put("personalita", nuova);
        try { await this.env.VERIFICA.logAzione(auth.chi || "", "personalità di Surrexi"); } catch (e) {}
        return J(nuova);
      }
      return J(attuale);
    }
    if (percorso === "/api/aehtra/calibra") {
      if (!auth.admin) return new Response("no", { status: 403 });
      if (metodo === "POST") {
        const j = json(), id = Number(j.id);
        const valido = Number.isInteger(id) && ((id >= 0 && id < COPPIE_CALIBRA.length) || (id >= 1000 && id < 1000 + RIPETUTE_CALIBRA));
        if (!valido) return J({ errore: "id" }, 400);
        if (j.componenti && typeof j.componenti === "object") { await st.put("cc:" + id, { ...j.componenti, quando: Date.now() }); return J({ ok: true }); }
        if (j.salta) { await st.put("cs:" + id, 1); return J({ ok: true }); }
        const voto = Number(j.voto);
        if (!Number.isFinite(voto) || voto < 0 || voto > 100) return J({ errore: "voto" }, 400);
        await st.put("cv:" + id, { voto, quando: Date.now() });
        return J({ ok: true });
      }
      const voti = new Map([...(await st.list({ prefix: "cv:" }))].map(([k, v]) => [+k.slice(3), v]));
      const saltate = new Set([...(await st.list({ prefix: "cs:" })).keys()].map((k) => +k.slice(3)));
      const tutte = [...COPPIE_CALIBRA.map((c, i) => ({ id: i, a: c[0], b: c[1], gioco: c[2] })), ...COPPIE_CALIBRA.slice(0, RIPETUTE_CALIBRA).map((c, i) => ({ id: 1000 + i, a: c[0], b: c[1], gioco: c[2] }))];
      if (q.get("tutti") === "1") {
        const comp = new Map([...(await st.list({ prefix: "cc:" }))].map(([k, v]) => [+k.slice(3), v]));
        return J({ coppie: tutte.map((c) => ({ ...c, voto: voti.has(c.id) ? voti.get(c.id).voto : null, componenti: comp.get(c.id) || null })) });
      }
      const base = tutte.filter((c) => c.id < 1000 && !voti.has(c.id) && !saltate.has(c.id));
      const daFare = base.length ? base : tutte.filter((c) => c.id >= 1000 && !voti.has(c.id) && !saltate.has(c.id));
      return J({ totale: tutte.length, votate: voti.size, saltate: saltate.size, prossime: daFare.slice(0, 20).map(({ gioco, ...c }) => c) });
    }
    return J({ errore: "rotta non trovata" }, 404);
  }
}
