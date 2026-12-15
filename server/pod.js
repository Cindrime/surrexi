// Gestione del pod di Surrexi (1/12/2026), portata dal gioco: stato su RunPod, storico, costi,
// accensione e spegnimento. Funziona su un contesto `cx`:
//   cx.st      archivio (Durable Object Dati; in «ombra» è a sola lettura)
//   cx.env     segreti e ingressi del Worker (RUNPOD_API_KEY, VERIFICA, FIREBASE_SERVICE_ACCOUNT)
//   cx.memo    memoria breve dell'istanza (cache, ultimo controllo)
//   cx.scrivi  false = non cambia nulla né su RunPod né nell'archivio
import { runpodFetch, senzaGpu } from "./runpod.js";

export const COMANDO_AVVIO_POD =
  'bash -c "for i in 1 2 3 4 5 6 7 8 9 10; do curl -fsSL https://aehtra.cindrime.eu/pod/avvio.sh -o /tmp/avvio.sh && break; sleep 5; done; bash /tmp/avvio.sh & /start.sh"';
export const COMANDO_AVVIO_DUALE =
  'bash -c "(while true; do curl -fsSL --retry 4 https://aehtra.cindrime.eu/bootstrap-duale/v1/avvio.sh -o /tmp/surrexi-avvio.sh && bash /tmp/surrexi-avvio.sh; sleep 30; done) & exec /start.sh"';
export const COMANDO_AVVIO_POD_VECCHIO =
  'bash -c "for i in 1 2 3 4 5 6 7 8 9 10; do curl -fsSL https://affinity.sascau1607.workers.dev/pod/avvio.sh -o /tmp/avvio.sh && break; sleep 5; done; bash /tmp/avvio.sh & /start.sh"';
// 13/12/2026: i comandi con aehtra.giveme1m.it (dominio in scadenza) restano accettati così
// questo controllo non cambia da solo il comando dei pod già creati né li riavvia: il comando
// di avvio dei pod lo aggiorna Andrei a mano. Da togliere quando nessun pod li usa più.
const COMANDI_GIVEME1M = new Set([COMANDO_AVVIO_POD, COMANDO_AVVIO_DUALE].map((c) => c.replaceAll("aehtra.cindrime.eu", "aehtra.giveme1m.it")));
export const comandoPodOk = (p) => p.args === COMANDO_AVVIO_DUALE || p.args === COMANDO_AVVIO_POD || COMANDI_GIVEME1M.has(p.args) || (p.status === "RUNNING" && p.args === COMANDO_AVVIO_POD_VECCHIO);

// 13/12/2026: pod di lavoro (addestramento, prove) che il Worker non deve MAI adottare come pod di Surrexi,
// né sistemargli comando/token (lo riavvierebbe cancellando il disco) né spegnerlo per inattività della chat.
// Basta il nome: «addestramento-…» o «lavoro-…».
export const podEscluso = (p) => /^(addestramento|lavoro)-/i.test(String((p && p.name) || ""));

export function idPodDaUrl(url) {
  const m = /^https:\/\/([a-z0-9]+)-\d+\.proxy\.runpod\.net$/.exec(String(url || ""));
  return m ? m[1] : null;
}
const enc = (s) => new TextEncoder().encode(s);
const intest = (cx, extra = {}) => ({ authorization: `Bearer ${cx.env.RUNPOD_API_KEY}`, ...extra });
const UNORA = 60 * 60 * 1000;

// Archivio a sola lettura, per la prova «in ombra»
export function solaLettura(st) {
  return { get: (k) => st.get(k), list: (o) => st.list(o), put: async () => {}, delete: async () => {} };
}

export async function storicoAdd(cx, tipo, motivo) {
  const st = cx.st;
  const n = ((await st.get("storicoN")) || 0) + 1;
  await st.put("storico:" + String(n).padStart(6, "0"), { tipo: tipo || "?", motivo: motivo || "", quando: Date.now() });
  await st.put("storicoN", n);
  if (n > 200) await st.delete("storico:" + String(n - 200).padStart(6, "0"));
}

// Costi: identico al gioco
export function calcolaCosti(storicoAsc, tariffaOraria) {
  const oraMs = Date.now();
  const minutiPerMese = new Map(); // "AAAA-MM" -> ms accesi in quel mese
  const aggiungiIntervallo = (inizio, fine) => {
    let cursore = inizio;
    while (cursore < fine) {
      const d = new Date(cursore);
      const chiave = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
      const finemese = Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1);
      const limite = Math.min(fine, finemese);
      minutiPerMese.set(chiave, (minutiPerMese.get(chiave) || 0) + (limite - cursore));
      cursore = limite;
    }
  };
  // Ogni accensione può portare la tariffa del pod acceso in quel momento
  // (30/11/2026: i pod hanno GPU e prezzi diversi). Si conta il costo di ogni
  // intervallo con la sua tariffa; le voci vecchie senza tariffa usano quella
  // attuale. Le ore restano le stesse, cambia solo quanto pesano.
  const costoPerMese = new Map();
  let costoTotale = 0;
  const aggiungiCosto = (inizio, fine, tariffa) => {
    let cursore = inizio;
    while (cursore < fine) {
      const d = new Date(cursore);
      const chiave = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}`;
      const limite = Math.min(fine, Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1));
      const c = ((limite - cursore) / 3600000) * tariffa;
      costoPerMese.set(chiave, (costoPerMese.get(chiave) || 0) + c);
      costoTotale += c;
      cursore = limite;
    }
  };
  let accesoDa = null, tariffaDa = tariffaOraria, msAccesoTotale = 0;
  for (const s of storicoAsc) {
    if (s.tipo === "accensione") {
      if (accesoDa != null) { // due accensioni di fila: la prima finisce qui
        aggiungiIntervallo(accesoDa, s.quando); aggiungiCosto(accesoDa, s.quando, tariffaDa);
        msAccesoTotale += s.quando - accesoDa;
      }
      accesoDa = s.quando;
      tariffaDa = Number(s.tariffa) > 0 ? Number(s.tariffa) : tariffaOraria;
    } else if (s.tipo === "spegnimento" && accesoDa != null) {
      aggiungiIntervallo(accesoDa, s.quando); aggiungiCosto(accesoDa, s.quando, tariffaDa);
      msAccesoTotale += s.quando - accesoDa;
      accesoDa = null;
    }
  }
  if (accesoDa != null) {
    aggiungiIntervallo(accesoDa, oraMs); aggiungiCosto(accesoDa, oraMs, tariffaDa);
    msAccesoTotale += oraMs - accesoDa;
  }
  const oggi = new Date();
  const chiaveMeseCorrente = `${oggi.getUTCFullYear()}-${String(oggi.getUTCMonth() + 1).padStart(2, "0")}`;
  const meseScorsoD = new Date(Date.UTC(oggi.getUTCFullYear(), oggi.getUTCMonth() - 1, 1));
  const chiaveMeseScorso = `${meseScorsoD.getUTCFullYear()}-${String(meseScorsoD.getUTCMonth() + 1).padStart(2, "0")}`;
  const oreMeseCorrente = (minutiPerMese.get(chiaveMeseCorrente) || 0) / 3600000;
  const oreMeseScorso = (minutiPerMese.get(chiaveMeseScorso) || 0) / 3600000;
  const giorniTrascorsi = oggi.getUTCDate();
  const giorniTotaliMese = new Date(Date.UTC(oggi.getUTCFullYear(), oggi.getUTCMonth() + 1, 0)).getUTCDate();
  const costoMeseCorrente = costoPerMese.get(chiaveMeseCorrente) || 0;
  const proiezioneFineMese = giorniTrascorsi > 0 ? (costoMeseCorrente / giorniTrascorsi) * giorniTotaliMese : 0;
  return {
    tariffaOraria,
    oreAccesoTotali: Math.round((msAccesoTotale / 3600000) * 10) / 10,
    oreMeseCorrente: Math.round(oreMeseCorrente * 10) / 10,
    oreMeseScorso: Math.round(oreMeseScorso * 10) / 10,
    costoStimatoTotale: Math.round(costoTotale * 100) / 100,
    costoMeseCorrente: Math.round(costoMeseCorrente * 100) / 100,
    costoMeseScorso: Math.round((costoPerMese.get(chiaveMeseScorso) || 0) * 100) / 100,
    proiezioneFineMese: Math.round(proiezioneFineMese * 100) / 100,
  };
}

export async function leggiStoricoCosti(st) {
  const completo = [];
  for (const [, v] of await st.list({ prefix: "storico:" })) completo.push(v);
  const tariffaOraria = (await st.get("tariffaOraria")) || 0;
  return { storico: completo.slice(-30).reverse(), costi: calcolaCosti(completo, tariffaOraria) };
}

// Se il pod registrato non è acceso e un altro sì, si passa a quello acceso. Al massimo ogni 30 secondi.
export async function podUrlAggiornato(cx) {
  const st = cx.st, m = cx.memo;
  const url = (await st.get("podurl")) || "";
  if (await st.get("fileSenzaIstanza") || await st.get("istanzaAttiva") || await st.get("istanzaInAttesa") || await st.get("ordineIstanza")) return url;
  if (Date.now() - (m.ultimoControlloPod || 0) < 30000) return url;
  m.ultimoControlloPod = Date.now();
  try {
    const r = await runpodFetch("https://api.runpod.io/v2/pods", { headers: intest(cx), signal: AbortSignal.timeout(8000) });
    if (!r.ok) return url;
    const j = await r.json();
    // Le macchine gestite (Mira o in preparazione) non diventano mai il pod di Surrexi per caso.
    const gestite = await macchineGestite(st);
    const accesi = (j.pods || []).filter((p) => p.status === "RUNNING" && !gestite.has(p.id) && !podEscluso(p));
    if (!accesi.length) return url;
    const idAttuale = idPodDaUrl(url);
    if (accesi.some((p) => p.id === idAttuale)) return url;
    accesi.sort((a, b) => new Date(b.createdAt || 0) - new Date(a.createdAt || 0));
    const nuovo = `https://${accesi[0].id}-8000.proxy.runpod.net`;
    if (await st.get("fileSenzaIstanza") || await st.get("istanzaAttiva") || await st.get("istanzaInAttesa") || await st.get("ordineIstanza")) return (await st.get("podurl")) || "";
    await st.put("podurl", nuovo);
    await st.put("podaggiornato", new Date().toISOString());
    await st.put("podCambiatoQuando", Date.now());
    console.log("POD_CAMBIATO", JSON.stringify({ da: url, a: nuovo }));
    return nuovo;
  } catch (e) {
    return url;
  }
}

// Controlla porta 8000, token e comando di avvio; se manca qualcosa li corregge e riavvia il pod acceso.
export async function assicuraImpostazioniPod(cx, pod) {
  if (podEscluso(pod)) return pod;
  const portaOk = (pod.ports || []).includes("8000/http");
  const tokenPod = (pod.env || {}).AFFINITY_TOKEN || "";
  const stato = await cx.env.VERIFICA.tokenPodStato(tokenPod);
  const tokenOk = stato === "ridotto" || (pod.status === "RUNNING" && stato === "pieno");
  if (portaOk && tokenOk && comandoPodOk(pod)) return pod;
  if (!cx.scrivi) return pod;
  const PT = await cx.env.VERIFICA.tokenPod();
  const porteNuove = Array.from(new Set([...(pod.ports || []), "8000/http"]));
  const comando = COMANDO_AVVIO_DUALE; // dal 15/12/2026 ogni pod parte solo con Mira
  // HF_TOKEN: chiave ristretta al dataset delle macchine, serve a scaricare l'adattatore g9 se manca sul disco.
  const hf = String(cx.env.HF_ARCHIVIO_TOKEN_MACCHINE || "");
  const envNuovo = { ...(pod.env || {}), AFFINITY_TOKEN: PT, ...(hf && !(pod.env || {}).HF_TOKEN ? { HF_TOKEN: hf } : {}) };
  const r = await runpodFetch(`https://api.runpod.io/v2/pods/${pod.id}`, {
    method: "PATCH", headers: intest(cx, { "content-type": "application/json" }),
    body: JSON.stringify({ ports: porteNuove, env: envNuovo, args: comando }), signal: AbortSignal.timeout(15000),
  });
  if (r.status === 501) return pod;
  if (!r.ok) throw new Error("Non riesco a sistemare le impostazioni del pod: " + r.status + " " + (await r.text()).slice(0, 300));
  const sistemato = { ...pod, ports: porteNuove, env: envNuovo, args: comando };
  if (pod.status === "RUNNING") {
    await runpodFetch(`https://api.runpod.io/v2/pods/${pod.id}/action`, {
      method: "POST", headers: intest(cx, { "content-type": "application/json" }),
      body: JSON.stringify({ action: "restart" }), signal: AbortSignal.timeout(15000),
    });
    sistemato.status = "RESTARTING";
  }
  return sistemato;
}

// Legge da RunPod lo stato del pod e tiene in ordine storico e tariffa.
export async function riconciliaPod(cx, forza) {
  const m = cx.memo;
  if (!forza && m.macchinaCache && Date.now() - (m.ultimaRiconciliazione || 0) < 60000) return m.macchinaCache;
  m.ultimaRiconciliazione = Date.now();
  const st = cx.st;
  const id = idPodDaUrl(await podUrlAggiornato(cx));
  if (!id) return (m.macchinaCache = { errore: "Il pod di Surrexi non si è ancora registrato." });
  let p;
  try {
    const r = await runpodFetch(`https://api.runpod.io/v2/pods/${id}`, { headers: intest(cx), signal: AbortSignal.timeout(8000) });
    if (r.status === 404) {
      const n0 = (await st.get("storicoN")) || 0;
      const u0 = n0 ? await st.get("storico:" + String(n0).padStart(6, "0")) : null;
      if (u0 && u0.tipo === "accensione") {
        const m0 = n0 + 1;
        await st.put("storico:" + String(m0).padStart(6, "0"), { tipo: "spegnimento", motivo: "rilevato (pod non più esistente)", quando: Date.now() });
        await st.put("storicoN", m0);
      }
      return (m.macchinaCache = { stato: "TERMINATED", nome: null, id, gpu: null, tariffaOraria: null, accesoDa: null, assente: true });
    }
    if (!r.ok) return (m.macchinaCache = { errore: "RunPod ha risposto " + r.status, id });
    p = await r.json();
  } catch (e) {
    return (m.macchinaCache = { errore: "Non riesco a contattare RunPod: " + e, id });
  }
  if (p.status === "RUNNING" && !podEscluso(p)) {
    const stato = await cx.env.VERIFICA.tokenPodStato((p.env || {}).AFFINITY_TOKEN || "");
    const configurato = (p.ports || []).includes("8000/http") && !!stato && comandoPodOk(p);
    if (!configurato && cx.scrivi && Date.now() - ((await st.get("podSistematoQuando:" + id)) || 0) > 10 * 60 * 1000) {
      await st.put("podSistematoQuando:" + id, Date.now());
      try {
        await assicuraImpostazioniPod(cx, p);
        console.log("POD_SISTEMATO", id);
        await st.put("podCambiatoQuando", Date.now());
      } catch (e) { console.log("POD_NON_SISTEMATO", id, String(e)); }
    }
  }
  const tariffa = Number(p.cost ?? p.costPerHr ?? p.adjustedCostPerHr) || 0;
  const gpu = (p.gpu && (p.gpu.displayName || p.gpu.id)) || (p.machine && (p.machine.gpuDisplayName || p.machine.gpuTypeId)) || p.gpuTypeId || null;
  const acceso = p.status === "RUNNING";
  if (acceso && tariffa > 0) await st.put("tariffaOraria", tariffa);
  const n = (await st.get("storicoN")) || 0;
  const chiaveUltima = "storico:" + String(n).padStart(6, "0");
  const ultima = n ? await st.get(chiaveUltima) : null;
  const aggiungi = async (voce) => {
    const k = ((await st.get("storicoN")) || 0) + 1;
    await st.put("storico:" + String(k).padStart(6, "0"), voce);
    await st.put("storicoN", k);
    if (k > 200) await st.delete("storico:" + String(k - 200).padStart(6, "0"));
  };
  const accesoDalle = Date.parse(p.startedAt || p.lastStartedAt || "") || Date.now();
  if (acceso) {
    if (!ultima || ultima.tipo !== "accensione") {
      await aggiungi({ tipo: "accensione", motivo: "rilevata (pod acceso fuori dall'app)", quando: Math.max(accesoDalle, ultima ? ultima.quando + 1 : 0), tariffa, pod: id });
    } else if (ultima.pod && ultima.pod !== id) {
      const ora = Date.now();
      await aggiungi({ tipo: "spegnimento", motivo: "passaggio a un altro pod", quando: ora - 1 });
      await aggiungi({ tipo: "accensione", motivo: "rilevata (pod nuovo)", quando: ora, tariffa, pod: id });
    } else if (!ultima.pod || (tariffa > 0 && !(Number(ultima.tariffa) > 0))) {
      await st.put(chiaveUltima, { ...ultima, pod: id, tariffa: Number(ultima.tariffa) > 0 ? ultima.tariffa : tariffa });
    }
  } else if (ultima && ultima.tipo === "accensione") {
    await aggiungi({ tipo: "spegnimento", motivo: "rilevato (pod spento fuori dall'app)", quando: Date.now() });
  }
  return (m.macchinaCache = { stato: p.status || "sconosciuto", nome: p.name || null, id, gpu, tariffaOraria: tariffa || null, accesoDa: p.status === "RUNNING" ? (p.startedAt || null) : null });
}

// --- Notifiche push (Firebase Cloud Messaging), portate dal gioco ---
function base64url(dati) {
  const bytes = typeof dati === "string" ? enc(dati) : new Uint8Array(dati);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
async function chiavePrivataFirebase(pem) {
  const corpo = String(pem || "").replace(/-----BEGIN PRIVATE KEY-----/, "").replace(/-----END PRIVATE KEY-----/, "").replace(/\s+/g, "");
  const bin = atob(corpo);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return crypto.subtle.importKey("pkcs8", bytes.buffer, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
}
async function tokenAccessoFirebase(sa) {
  const ora = Math.floor(Date.now() / 1000);
  const daFirmare = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" })) + "." + base64url(JSON.stringify({
    iss: sa.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: "https://oauth2.googleapis.com/token", iat: ora, exp: ora + 3600,
  }));
  const chiave = await chiavePrivataFirebase(sa.private_key);
  const firma = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", chiave, enc(daFirmare));
  const jwt = daFirmare + "." + base64url(firma);
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: "grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=" + encodeURIComponent(jwt), signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) throw new Error("Google non dà un token di accesso: " + r.status + " " + (await r.text()).slice(0, 300));
  return (await r.json()).access_token;
}
// Non fa mai fallire chi la chiama: se Firebase non è configurato o va storto, non succede nulla.
export async function inviaNotifichePush(cx, titolo, corpo) {
  try {
    let sa = {}; try { sa = JSON.parse(cx.env.FIREBASE_SERVICE_ACCOUNT || "{}"); } catch (e) {}
    if (!sa.client_email || !sa.private_key || !sa.project_id) return;
    const lista = (await cx.st.get("tokenFcm")) || [];
    if (!lista.length) return;
    const accesso = await tokenAccessoFirebase(sa);
    const daRimuovere = [];
    for (const token of lista) {
      const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
        method: "POST", headers: { authorization: `Bearer ${accesso}`, "content-type": "application/json" },
        body: JSON.stringify({ message: { token, notification: { title: titolo, body: corpo } } }), signal: AbortSignal.timeout(15000),
      });
      if (!r.ok) { const t = await r.text(); if (r.status === 404 || /UNREGISTERED|NOT_FOUND|INVALID_ARGUMENT/.test(t)) daRimuovere.push(token); }
    }
    if (daRimuovere.length) await cx.st.put("tokenFcm", lista.filter((t) => !daRimuovere.includes(t)));
  } catch (e) { /* la notifica è un extra */ }
}

// Macchine registrate nel servizio di backup o assegnate a Mira.
async function macchineGestite(st) {
  const ids = new Set();
  for (const v of (await st.list({ prefix: "volume:" })).values()) if (v?.id) ids.add(v.id);
  for (const k of ["istanzaMira", "istanzaInAttesa"]) { const m = await st.get(k); if (m?.id) ids.add(m.id); }
  return ids;
}

// Mira su una macchina RunPod tutta sua: si spegne dopo un'ora senza domande a Mira.
export async function spegniMiraSeInattiva(cx) {
  const st = cx.st, mira = await st.get("istanzaMira");
  if (!mira || mira.spenta || mira.provider !== "runpod" || !/^[a-z0-9]{1,40}$/.test(mira.id)) return false;
  if (idPodDaUrl((await st.get("podurl")) || "") === mira.id) return false; // stessa macchina di Surrexi: vale la regola comune
  const r = await runpodFetch(`https://api.runpod.io/v2/pods/${mira.id}`, { headers: intest(cx), signal: AbortSignal.timeout(15000) });
  if (!r.ok) return false;
  const pod = await r.json();
  if (pod.status !== "RUNNING") return false;
  const acceso = Date.parse(pod.startedAt || pod.lastStartedAt || "") || 0;
  const ultimo = Math.max(acceso, (await st.get("ultimoUsoMira")) || 0, mira.attivataQuando || 0);
  if (Date.now() - ultimo < UNORA) return false;
  await runpodFetch(`https://api.runpod.io/v2/pods/${mira.id}/action`, {
    method: "POST", headers: intest(cx, { "content-type": "application/json" }),
    body: JSON.stringify({ action: "stop" }), signal: AbortSignal.timeout(15000),
  });
  await storicoAdd(cx, "spegnimento", "Mira: automatico (un'ora senza domande)");
  await inviaNotifichePush(cx, "Mira si è spenta", "Un'ora senza domande a Mira: il suo pod si è spento da solo.");
  return true;
}

// Spegne il pod se è acceso da più di un'ora e non arrivano domande in chat.
export async function spegniSeAcceso(cx) {
  const id = idPodDaUrl(await podUrlAggiornato(cx));
  if (!id) return;
  const r = await runpodFetch(`https://api.runpod.io/v2/pods/${id}`, { headers: intest(cx), signal: AbortSignal.timeout(15000) });
  if (!r.ok) return;
  const pod = await r.json();
  if (pod.status !== "RUNNING" || podEscluso(pod)) return;
  const acceso = Date.parse(pod.startedAt || pod.lastStartedAt || "") || 0;
  const riconosciuto = (await cx.st.get("podCambiatoQuando")) || 0;
  if (Date.now() - Math.max(acceso, riconosciuto) < UNORA) return;
  await runpodFetch(`https://api.runpod.io/v2/pods/${id}/action`, {
    method: "POST", headers: intest(cx, { "content-type": "application/json" }),
    body: JSON.stringify({ action: "stop" }), signal: AbortSignal.timeout(15000),
  });
  await storicoAdd(cx, "spegnimento", "automatico (un'ora senza domande)");
  await inviaNotifichePush(cx, "Surrexi si è spenta", "Un'ora senza domande in chat: il pod si è spento da solo.");
}
