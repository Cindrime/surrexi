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
import { COMANDO_AVVIO_POD, idPodDaUrl } from "./pod.js";

const ROTTE = new Set(["/api/aehtra/pod-saldo", "/api/aehtra/pod-offerte", "/api/aehtra/pod-crea", "/api/aehtra/pod-elimina"]);
export const rottaGestionePod = (percorso) => ROTTE.has(percorso);

const J = (o, st = 200) => new Response(JSON.stringify(o), { status: st, headers: { "content-type": "application/json" } });
const idSicuro = (id) => String(id || "").replace(/[^a-zA-Z0-9]/g, "").slice(0, 40);
// stringhe messe dentro la query GraphQL: si usano le regole di JSON, che GraphQL accetta
const S = (v) => JSON.stringify(String(v == null ? "" : v));
const chiama = (url, opz) => fetch(url, opz);
// Il modello di Surrexi in 4 bit usa ~10 GB; l'addestramento con Surrexi accesa ne vuole ~24.
const VRAM_MINIMA = 16;

export async function gestionePod(req, env, percorso) {
  const u = new URL(req.url);
  const k = u.searchParams.get("k") || req.headers.get("x-aehtra-admin") || "";
  const v = k && env.VERIFICA ? await env.VERIFICA.chiave(k) : { admin: false };
  if (!v.admin) return J({ errore: "Serve la chiave admin." }, 403);
  const chiave = String(env.RUNPOD_API_KEY || "");
  if (!chiave) return J({ errore: "Chiave RunPod mancante nel server di Surrexi." }, 500);
  let corpo = {};
  if (req.method === "POST") { try { corpo = JSON.parse((await req.text()) || "{}"); } catch (e) { return J({ errore: "json" }, 400); } }
  try {
    if (percorso === "/api/aehtra/pod-saldo") return J(await saldo(chiave));
    if (percorso === "/api/aehtra/pod-offerte") return J(await offerte(chiave, u.searchParams.get("cloud")));
    if (percorso === "/api/aehtra/pod-crea" && req.method === "POST") return await crea(chiave, corpo);
    if (percorso === "/api/aehtra/pod-elimina" && req.method === "POST") return await elimina(chiave, corpo, await podInUso(env));
  } catch (e) {
    return J({ errore: String((e && e.message) || e).slice(0, 400) }, 502);
  }
  return J({ errore: "metodo" }, 405);
}

// Saldo dell'account RunPod (credito residuo) e spesa all'ora dei pod accesi in questo momento.
async function saldo(chiave) {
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

async function offerte(chiave, cloud) {
  const sicuro = cloud !== "COMMUNITY";
  let tipi;
  try {
    tipi = (await gql(chiama, chiave, `query { gpuTypes { id displayName memoryInGb secureCloud communityCloud
      lowestPrice(input: { gpuCount: 1, secureCloud: ${sicuro} }) { uninterruptablePrice stockStatus } } }`)).gpuTypes || [];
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
        adatta: Number(t.memoryInGb) >= 40 ? "chat e addestramento insieme" : Number(t.memoryInGb) >= 24 ? "chat e addestramento (a turno)" : "solo chat",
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

async function crea(chiave, j) {
  const gpu = String(j.gpu || "").trim().slice(0, 80);
  const copiaDa = idSicuro(j.copiaDa);
  if (!gpu) return J({ errore: "Scegli una GPU." }, 400);
  if (!copiaDa) return J({ errore: "Manca il pod da cui copiare le impostazioni." }, 400);
  const d = await gql(chiama, chiave, `query { pod(input: { podId: ${S(copiaDa)} }) {
    id name imageName dockerArgs ports volumeInGb containerDiskInGb volumeMountPath env } }`);
  const m = d && d.pod;
  if (!m || !m.imageName) return J({ errore: "Non trovo il pod da copiare (o non ha un'immagine)." }, 404);
  const env = envDa(m.env).filter(e => !["SURREXI2_TOKEN","SURREXI2_VISION_URL","RUNPOD_POD_ID"].includes(e.key));
  env.push({key: "SURREXI2_TOKEN", value: crypto.randomUUID() + crypto.randomUUID()});
  if (!env.some((e) => e.key === "AFFINITY_TOKEN")) return J({ errore: "Il pod da copiare non ha AFFINITY_TOKEN: il nuovo non saprebbe parlare col server." }, 400);
  const disco = Math.max(60, Math.min(500, Number(j.disco) || Number(m.volumeInGb) || 100));
  const porte = new Set(String(m.ports || "8000/http,8888/http,22/tcp").split(",").map(s => s.trim()).filter(Boolean));
  porte.add("8000/http");
  const nome = (String(j.nome || "").trim() || "aethra-" + new Date().toISOString().slice(0, 10)).replace(/[^\w .-]/g, "").slice(0, 60);
  const cloud = j.cloud === "COMMUNITY" ? "COMMUNITY" : "SECURE";
  const envGql = "[" + env.map((e) => `{ key: ${S(e.key)}, value: ${S(e.value)} }`).join(", ") + "]";
  const r = await gql(chiama, chiave, `mutation { podFindAndDeployOnDemand(input: {
    cloudType: ${cloud}, gpuCount: 1, gpuTypeId: ${S(gpu)}, name: ${S(nome)},
    imageName: ${S(m.imageName)}, dockerArgs: ${S(COMANDO_AVVIO_POD)},
    ports: ${S([...porte].join(","))}, volumeInGb: ${disco},
    containerDiskInGb: ${Math.max(20, Number(m.containerDiskInGb) || 50)}, volumeMountPath: "/workspace",
    env: ${envGql} }) { id name desiredStatus machine { gpuDisplayName } } }`);
  const p = r && r.podFindAndDeployOnDemand;
  if (!p || !p.id) return J({ errore: "RunPod non ha creato il pod (GPU non disponibile in questo momento?)." }, 409);
  return J({ ok: true, pod: { id: p.id, nome: p.name || nome, gpu: (p.machine && p.machine.gpuDisplayName) || gpu, stato: p.desiredStatus || "RUNNING" },
    nota: "Il pod parte acceso: al primo avvio prepara Surrexi con il suo adattatore e scarica Surrexi 2.0 con il supporto foto e da lì costa la tariffa oraria." });
}

// Il pod che Surrexi usa adesso (scelto nel pannello o quello dell'ultimo indirizzo registrato): non si elimina.
async function podInUso(env) {
  const usati = new Set();
  try {
    const dati = archivioSurrexi(env);
    const pref = await (await dati.rottaPod("/api/aehtra/pod-preferito", "GET", "", null)).json();
    if (pref && pref.id) usati.add(pref.id);
    const url = await (await dati.rottaPod("/api/aehtra/pod", "GET", "", null)).json();
    const daUrl = url && url.url ? idPodDaUrl(url.url) : null;
    if (daUrl) usati.add(daUrl);
  } catch (e) {}
  return usati;
}

async function elimina(chiave, j, inUso) {
  const id = idSicuro(j.id);
  if (!id) return J({ errore: "id" }, 400);
  const d = await gql(chiama, chiave, `query { pod(input: { podId: ${S(id)} }) { id name desiredStatus } }`);
  const p = d && d.pod;
  if (!p) return J({ errore: "Pod non trovato." }, 404);
  if (String(j.conferma || "").trim() !== String(p.name || p.id)) return J({ errore: "Per eliminarlo scrivi esattamente il nome del pod." }, 400);
  if (inUso.has(p.id)) return J({ errore: "È il pod che Surrexi usa adesso: scegline un altro prima di eliminarlo." }, 409);
  if (p.desiredStatus === "RUNNING") return J({ errore: "Il pod è acceso: spegnilo prima di eliminarlo." }, 409);
  await gql(chiama, chiave, `mutation { podTerminate(input: { podId: ${S(id)} }) }`);
  return J({ ok: true, id, nome: p.name || id });
}
