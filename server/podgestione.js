import { archivioSurrexi } from "./archivio.js";
// Comprare ed eliminare pod dal pannello admin di Surrexi (2/12/2026).
// Tutto passa da qui (server di Surrexi), perché la chiave RunPod sta solo qui. Solo admin.
//   GET  /api/aehtra/pod-offerte          GPU che si possono noleggiare ora: VRAM, prezzo all'ora, disponibilità
//   POST /api/aehtra/pod-crea             {gpu, cloud?, disco?, nome?, copiaDa}: nuovo pod con le stesse impostazioni
//                                          di un pod esistente (immagine, porte, variabili) e l'avvio automatico di Surrexi
//   POST /api/aehtra/pod-elimina          {id, conferma}: elimina un pod SPENTO; «conferma» deve essere il suo nome
// Comprare = RunPod addebita la tariffa oraria da quando il pod parte. Eliminare cancella anche il suo disco
// (/workspace): adattatore, log e modello scaricato su quel pod spariscono (l'adattatore resta anche sul server).
import { gql } from "./runpod.js";
import { archivioConfigurato } from "./archivio-hf.js";
import { modelliValidi } from "./file-istanza.js";
import { COMANDO_AVVIO_DUALE, idPodDaUrl } from "./pod.js";

const ROTTE = new Set(["/api/aehtra/pod-saldo", "/api/aehtra/pod-offerte", "/api/aehtra/pod-crea", "/api/aehtra/pod-elimina"]);
export const rottaGestionePod = (percorso) => ROTTE.has(percorso) || /^\/api\/aehtra\/istanze-(stato|offerte|crea|elimina|ripristino|backup|spegnimento)$/.test(percorso);

const J = (o, st = 200) => new Response(JSON.stringify(o), { status: st, headers: { "content-type": "application/json" } });
const idSicuro = (id) => String(id || "").replace(/[^a-zA-Z0-9]/g, "").slice(0, 40);
// stringhe messe dentro la query GraphQL: si usano le regole di JSON, che GraphQL accetta
const S = (v) => JSON.stringify(String(v == null ? "" : v));
const chiama = (url, opz) => fetch(url, opz);
// Mira (Qwen4-35B-A3B Q4_K_M) occupa ~22 GB di VRAM fissi, più contesto e visione: sotto i 32 GB finirebbe sulla CPU.
const VRAM_MINIMA = 32;

export async function gestionePod(req, env, percorso) {
  const u = new URL(req.url);
  const k = u.searchParams.get("k") || req.headers.get("x-aehtra-admin") || "";
  const v = k && env.VERIFICA ? await env.VERIFICA.chiave(k) : { admin: false };
  if (!v.admin) return J({ errore: "Serve la chiave admin." }, 403);
  const mutazioneIstanza = /(?:istanze|pod)-(?:elimina|crea)$/.test(percorso);
  if (mutazioneIstanza && !archivioConfigurato(env))
    return J({errore:"Archivio Hugging Face da collegare (HF_ARCHIVIO_REPO e HF_ARCHIVIO_TOKEN sul Worker). Operazione sospesa per proteggere i file."},409);
  if (percorso.includes("/istanze-")) {
    const azione = percorso.split("/istanze-")[1];
    if (req.method !== (["stato","offerte"].includes(azione)?"GET":"POST")) return J({errore:"Metodo non consentito."},405);
    if (azione==="backup" && !archivioConfigurato(env)) return J({errore:"Archivio Hugging Face non collegato."},409);
    try { return await archivioSurrexi(env).gestisciThunder(azione,req.method==="POST"?await req.json():{}); }
    catch (e) { return J({errore:e?.perUtente ? e.message : "Thunder Compute non raggiungibile. Verifica lo stato prima di riprovare."},502); }
  }
  const chiave = String(env.RUNPOD_API_KEY || "");
  if (!chiave) return J({ errore: "Chiave RunPod mancante nel server di Surrexi." }, 500);
  let corpo = {};
  if (req.method === "POST") { try { corpo = JSON.parse((await req.text()) || "{}"); } catch (e) { return J({ errore: "json" }, 400); } }
  try {
    if (percorso === "/api/aehtra/pod-saldo") return J(await saldo(chiave));
    if (percorso === "/api/aehtra/pod-offerte") return J(await offerte(chiave, u.searchParams.get("cloud"), volumeMira(env)));
    if (percorso === "/api/aehtra/pod-crea" && req.method === "POST") return await crea(chiave, corpo, archivioSurrexi(env),env.VERIFICA,volumeMira(env));
    if (percorso === "/api/aehtra/pod-elimina" && req.method === "POST") return await elimina(chiave, corpo, archivioSurrexi(env));
  } catch (e) {
    return J({ errore: String((e && e.message) || e).slice(0, 400) }, 502);
  }
  return J({ errore: "metodo" }, 405);
}

// Saldo dell'account RunPod (credito residuo) e spesa all'ora dei pod accesi in questo momento.
export async function saldo(chiave) {
  let m;
  try {
    m = (await gql(chiama, chiave, "query { myself { clientBalance currentSpendPerHr spendLimit } }")).myself || {};
  } catch (e) {
    m = (await gql(chiama, chiave, "query { myself { clientBalance } }")).myself || {};
  }
  const sal = Number(m.clientBalance), ora = Number(m.currentSpendPerHr);
  return {
    saldo: Number.isFinite(sal) ? sal : null,
    spesaOra: Number.isFinite(ora) ? ora : null,
    oreRimaste: Number.isFinite(sal) && ora > 0 ? sal / ora : null,
    limiteSpesa: Number(m.spendLimit) > 0 ? Number(m.spendLimit) : null,
  };
}

// Il volume di rete a pagamento «mira-chat-a40» ha già modello, llama.cpp e g9:
// i pod comprati dall'app nascono nel suo centro dati e lo montano su /workspace.
export const VOLUME_MIRA = "ngi8r07znj", CENTRO_DATI_MIRA = "CA-MTL-1";
export function volumeMira(env) {
  const id = String((env && env.MIRA_VOLUME_ID) ?? VOLUME_MIRA).trim();
  if (!/^[a-z0-9]{3,40}$/i.test(id)) return null; // MIRA_VOLUME_ID="" = disco nuovo come prima
  const dc = String((env && env.MIRA_VOLUME_DC) || CENTRO_DATI_MIRA).trim();
  return /^[A-Z0-9-]{3,20}$/.test(dc) ? { id, dc } : null;
}
async function offerte(chiave, cloud, vol = null) {
  // Con il volume di rete si può comprare solo nel suo centro dati (e solo Secure Cloud).
  if (vol) cloud = "SECURE";
  const sicuro = cloud !== "COMMUNITY";
  let tipi;
  const dcQ = vol ? `, dataCenterId: ${S(vol.dc)}` : "";
  try {
    tipi = (await gql(chiama, chiave, `query { gpuTypes { id displayName memoryInGb secureCloud communityCloud
      lowestPrice(input: { gpuCount: 1, secureCloud: ${sicuro}${dcQ} }) { uninterruptablePrice stockStatus } } }`)).gpuTypes || [];
  } catch (e) {

    // se il prezzo non si può chiedere così, si mostra almeno l'elenco
    tipi = (await gql(chiama, chiave, "query { gpuTypes { id displayName memoryInGb } }")).gpuTypes || [];
  }
  const gpu = tipi
    .filter((t) => Number(t.memoryInGb) >= VRAM_MINIMA)
    .filter((t) => (sicuro ? t.secureCloud !== false : t.communityCloud !== false))
    .map((t) => {
      const p = t.lowestPrice || {};
      const prezzo = Number(p.uninterruptablePrice);
      return {
        id: t.id, nome: t.displayName || t.id, vramGb: Number(t.memoryInGb) || null,
        prezzoOra: prezzo > 0 ? prezzo : null,
        disponibilita: p.stockStatus || null, // High, Medium, Low o None
        // A Surrexi bastano ~10 GB; con 40 GB e più l'addestramento gira con la chat accesa
        adatta: Number(t.memoryInGb) >= 70 ? "Mira con contesto lungo" : "Mira",
      };
    })
    .filter((g) => g.disponibilita !== "None")
    .sort((a, b) => (a.prezzoOra == null) - (b.prezzoOra == null) || (a.prezzoOra || 0) - (b.prezzoOra || 0));
  return { cloud: sicuro ? "SECURE" : "COMMUNITY", gpu };
}

// env del pod: nella GraphQL può arrivare come ["K=V", …] o come [{key, value}, …]
function envDa(lista) {
  const out = [];
  for (const e of lista || []) {
    if (e && typeof e === "object" && e.key) out.push({ key: String(e.key), value: String(e.value == null ? "" : e.value) });
    else if (typeof e === "string" && e.includes("=")) { const i = e.indexOf("="); out.push({ key: e.slice(0, i), value: e.slice(i + 1) }); }
  }
  return out;
}

async function crea(chiave, j, archivio,verifica,vol=null) {
  const gpu = String(j.gpu || "").trim().slice(0, 80);
  const copiaDa = idSicuro(j.copiaDa);
  if (!gpu) return J({ errore: "Scegli una GPU." }, 400);
  let m={imageName:"runpod/pytorch:2.2.0-cu1320-torch2130-ubuntu2404",volumeInGb:120,containerDiskInGb:50,env:[],ports:"8000/http"};
  if (copiaDa) {
    const d=await gql(chiama,chiave,`query { pod(input: {podId: ${S(copiaDa)}}) {
      id name imageName ports volumeInGb containerDiskInGb env } }`);
    if (!d.pod?.imageName) return J({errore:"Pod di origine non trovato."},404);
    m=d.pod;
  }
  const env = envDa(m.env).filter(e => !["SURREXI2_TOKEN","SURREXI2_VISION_URL","RUNPOD_POD_ID","AFFINITY_URL","AFFINITY_TOKEN","SURREXI_THUNDER_PATH"].includes(e.key));
  env.push({key: "SURREXI2_TOKEN", value: crypto.randomUUID() + crypto.randomUUID()});
  const ridotto=await verifica.tokenPod();
  if (!ridotto) return J({errore:"Token del pod non disponibile."},503);
  env.push({key:"AFFINITY_TOKEN",value:ridotto});
  const disco = Math.max(60, Math.min(500, Number(j.disco) || Number(m.volumeInGb) || 100));
  const porte = new Set(String(m.ports || "8000/http,8888/http,22/tcp").split(",").map(s => s.trim()).filter(Boolean));
  porte.add("8000/http");
  const nome = (String(j.nome || "").trim() || "surrexi-" + new Date().toISOString().slice(0, 10)).replace(/[^\w .-]/g, "").slice(0, 60);
  const cloud = vol || j.cloud !== "COMMUNITY" ? "SECURE" : "COMMUNITY";
  const envGql = "[" + env.map((e) => `{ key: ${S(e.key)}, value: ${S(e.value)} }`).join(", ") + "]";
  const ordine={provider:"runpod", token:env.find(e=>e.key==="SURREXI2_TOKEN").value, modelli:modelliValidi(j.modelli)};
  if (vol) ordine.volumeRete = vol.id;
  if (!await archivio.prenotaOrdine(ordine)) return J({errore:"Acquisto o trasferimento già in corso."},409);
  let r;
  try { r = await gql(chiama, chiave, `mutation { podFindAndDeployOnDemand(input: {
    cloudType: ${cloud}, gpuCount: 1, gpuTypeId: ${S(gpu)}, name: ${S(nome)},
    imageName: ${S(m.imageName)}, dockerArgs: ${S(COMANDO_AVVIO_DUALE)},
    ports: ${S([...porte].join(","))},
    ${vol ? `networkVolumeId: ${S(vol.id)}, dataCenterId: ${S(vol.dc)}` : `volumeInGb: ${disco}`},
    containerDiskInGb: ${Math.max(20, Number(m.containerDiskInGb) || 50)}, volumeMountPath: "/workspace",
    env: ${envGql} }) { id name desiredStatus machine { gpuDisplayName } } }`);
  } catch (e) {
    if (e.rifiutato) await archivio.annullaOrdine();
    return J({errore:e.rifiutato?"RunPod ha rifiutato la richiesta.":"Verifica dell’acquisto in corso presso RunPod."},502);
  }
  const p = r && r.podFindAndDeployOnDemand;
  if (!p || !p.id) { await archivio.annullaOrdine(); return J({ errore: "RunPod non ha creato il pod (GPU non disponibile in questo momento?)." }, 409); }
  await archivio.preparaIstanza({...ordine,id:p.id});
  return J({ ok: true, pod: { id: p.id, nome: p.name || nome, gpu: (p.machine && p.machine.gpuDisplayName) || gpu, stato: p.desiredStatus || "RUNNING" },
    nota: (vol ? "Il pod parte acceso con il tuo disco di rete (modello, llama.cpp e g9 già dentro) e carica Mira. " : "Il pod parte acceso, ripristina i file da Hugging Face e carica Mira. ")+"La chat passa qui quando è pronta. Il costo decorre dalla creazione." });
}

async function elimina(chiave, j, archivio) {
  const id = idSicuro(j.id);
  if (!id) return J({ errore: "id" }, 400);
  const d = await gql(chiama, chiave, `query { pod(input: { podId: ${S(id)} }) { id name desiredStatus } }`);
  const p = d && d.pod;
  if (!p) return J({ errore: "Pod non trovato." }, 404);
  if (String(j.conferma || "").trim() !== String(p.name || p.id)) return J({ errore: "Per eliminarlo scrivi esattamente il nome del pod." }, 400);
  const annullato = await archivio.annullaPreparazione("runpod", p.id);
  if (annullato) return annullato;
  const m = await archivio.macchinaGestita("runpod", p.id);
  if (!m.pronta) {
    // Pod creato prima del backup su Hugging Face o mai registrato: nessuna copia possibile.
    if (j.senzaBackup !== true) return J({errore:"Questo pod non ha il backup su Hugging Face. Conferma l’eliminazione senza backup: i file del suo disco andranno persi.",senzaBackup:true},409);
    const usato = await archivio.rottaPod("/api/aehtra/pod","GET","",null).then(r=>r.json()).catch(()=>({}));
    if (idPodDaUrl(usato.url) === p.id) return J({errore:"Il pod è in uso dalla chat: scegli prima un altro pod."},409);
    await archivio.chiudiSenzaBackup("runpod", p.id);
    return J({ok:true,senzaBackup:true});
  }
  if (p.desiredStatus !== "RUNNING") return J({errore:"Accendi il pod: prima di eliminarlo salvo i suoi file su Hugging Face."},409);
  return archivio.cancellaConBackup("runpod",p.id);
}
