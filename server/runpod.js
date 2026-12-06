// Chiamate a RunPod con riserva (1/12/2026). Il server usa la REST API v2 (api.runpod.io/v2, la v1 è stata spenta il 15/11/2026).
// Se la v2 risponde 404 (percorso che RunPod non riconosce), si passa alla GraphQL di RunPod, che esiste da anni,
// e si restituisce una risposta con la stessa forma della v2: così il resto del server non cambia.
// Con la GraphQL non si possono correggere porte/variabili/comando del pod (PATCH): si risponde 501 e si salta quel passo.

const GQL = "https://api.runpod.io/graphql";
// Chi fa davvero la chiamata HTTP (1/12/2026): di solito il server di Surrexi, che ha la chiave RunPod
// (vedi usaChiamata, impostata da worker.js). I parametri «chiama = predefinita» si valutano a ogni chiamata.
let predefinita = (url, opz) => fetch(url, opz);
export function usaChiamata(f) { predefinita = f; }
const json = (o, st = 200) => new Response(JSON.stringify(o), { status: st, headers: { "content-type": "application/json" } });

export async function gql(chiama, chiave, query) {
  const r = await chiama(GQL + "?api_key=" + encodeURIComponent(chiave), {
    method: "POST", headers: { "content-type": "application/json", authorization: "Bearer " + chiave },
    body: JSON.stringify({ query }), signal: AbortSignal.timeout(15000),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || (j.errors && j.errors.length)) throw new Error("GraphQL RunPod " + r.status + ": " + JSON.stringify(j.errors || j).slice(0, 300));
  return j.data;
}
// pod della GraphQL nella forma della v2
function comeV2(p) {
  return { id: p.id, name: p.name, status: p.desiredStatus === "RUNNING" ? "RUNNING" : p.desiredStatus || "EXITED",
    desiredStatus: p.desiredStatus, gpu: { displayName: (p.machine && p.machine.gpuDisplayName) || "" }, gpuCount: p.gpuCount,
    lastStartedAt: p.lastStatusChange || null, viaGraphql: true };
}
const CAMPI = "id name desiredStatus gpuCount lastStatusChange machine { gpuDisplayName }";
const idSicuro = (id) => String(id || "").replace(/[^a-zA-Z0-9]/g, "").slice(0, 40);

async function viaGraphql(chiama, chiave, url, opz) {
  const u = new URL(url), parti = u.pathname.split("/").filter(Boolean); // ["v2","pods",id?,"action"?]
  const metodo = (opz && opz.method) || "GET", id = idSicuro(parti[2]);
  if (parti.length === 2 && metodo === "GET") {
    const d = await gql(chiama, chiave, `query { myself { pods { ${CAMPI} } } }`);
    return json({ pods: ((d.myself && d.myself.pods) || []).map(comeV2) });
  }
  if (parti.length === 3 && metodo === "GET") {
    const d = await gql(chiama, chiave, `query { pod(input: { podId: "${id}" }) { ${CAMPI} } }`);
    return d.pod ? json(comeV2(d.pod)) : json({ title: "Not Found", detail: "The requested Pod does not exist." }, 404);
  }
  if (parti.length === 3 && metodo === "PATCH") return json({ title: "Not Implemented", detail: "Impostazioni del pod non modificabili dalla GraphQL." }, 501);
  if (parti.length === 4 && parti[3] === "action" && metodo === "POST") {
    let azione = "start"; try { azione = JSON.parse(opz.body || "{}").action || "start"; } catch (e) {}
    const avvia = () => gql(chiama, chiave, `mutation { podResume(input: { podId: "${id}", gpuCount: 1 }) { id desiredStatus } }`);
    const ferma = () => gql(chiama, chiave, `mutation { podStop(input: { podId: "${id}" }) { id desiredStatus } }`);
    if (azione === "start") await avvia();
    else if (azione === "stop") await ferma();
    else if (azione === "restart") { await ferma(); await avvia(); }
    else return json({ title: "Bad Request", detail: "Azione non disponibile dalla GraphQL: " + azione }, 400);
    return json({ ok: true, viaGraphql: true });
  }
  return null;
}

// Da usare al posto di fetch per tutte le chiamate a https://api.runpod.io/v2/pods…
export async function runpodFetch(url, opz = {}, chiama = predefinita) {
  let r = null, errore = null;
  try { r = await chiama(url, opz); } catch (e) { errore = e; }
  if (r && r.status !== 404) return r;
  const chiave = String((opz.headers && (opz.headers.authorization || opz.headers.Authorization)) || "").replace(/^Bearer\s+/i, "");
  if (!chiave) { if (errore) throw errore; return r; }
  try {
    const g = await viaGraphql(chiama, chiave, url, opz);
    if (g) return g;
  } catch (e) {
    // anche la GraphQL non va: si mostra la risposta della v2 (o l'errore di rete) insieme a quella della GraphQL
    const prima = r ? `v2 ${r.status}: ${(await r.clone().text().catch(() => "")).slice(0, 200)}` : String(errore);
    return json({ title: "RunPod non raggiungibile", detail: prima + " · " + String(e.message || e) }, r ? r.status : 502);
  }
  if (errore) throw errore;
  return r;
}

// Elenco completo dei pod per il pannello admin (1/12/2026): nome, stato, GPU, VRAM, RAM, tariffa.
// Usa direttamente la GraphQL. Se i campi «extra» (RAM, tariffa, vCPU) non sono accettati si riprova
// con quelli di base; la VRAM viene dal catalogo delle GPU (gpuTypes), se anche quello manca resta null.
export async function elencoPodCompleto(chiave, chiama = predefinita) {
  let d;
  try {
    d = await gql(chiama, chiave, "query { myself { pods { id name desiredStatus gpuCount costPerHr memoryInGb vcpuCount machine { gpuDisplayName } } } }");
  } catch (e) {
    d = await gql(chiama, chiave, "query { myself { pods { id name desiredStatus gpuCount machine { gpuDisplayName } } } }");
  }
  let tipi = [];
  try { tipi = ((await gql(chiama, chiave, "query { gpuTypes { id displayName memoryInGb } }")).gpuTypes) || []; } catch (e) {}
  const vramDi = (nome) => {
    const n = String(nome || "").toLowerCase().trim();
    if (!n) return null;
    const t = tipi.find((x) => String(x.displayName || "").toLowerCase().trim() === n)
      || tipi.find((x) => String(x.id || "").toLowerCase().includes(n) || n.includes(String(x.displayName || "~").toLowerCase()));
    return t && Number(t.memoryInGb) > 0 ? Number(t.memoryInGb) : null;
  };
  const pods = ((d.myself && d.myself.pods) || []).map((p) => {
    const gpu = (p.machine && p.machine.gpuDisplayName) || null;
    const acceso = p.desiredStatus === "RUNNING";
    const gpuCount = Number(p.gpuCount) || 0;
    const v = vramDi(gpu);
    return {
      id: p.id, nome: p.name || p.id, gpu, gpuCount,
      vramGb: v && gpuCount ? v * gpuCount : v,
      ramGb: Number(p.memoryInGb) > 0 ? Number(p.memoryInGb) : null,
      vcpu: Number(p.vcpuCount) > 0 ? Number(p.vcpuCount) : null,
      costo: Number(p.costPerHr) > 0 ? Number(p.costPerHr) : null,
      stato: p.desiredStatus || "EXITED", acceso,
      // «disponibile»: ha una GPU assegnata (acceso o spento). Con GPU a 0 il pod è senza GPU:
      // se è acceso gira solo con la CPU, se è spento di solito non parte.
      disponibile: gpuCount >= 1,
      // acceso ma con 0 GPU: RunPod l'ha riavviato senza GPU (solo CPU, niente AI veloce)
      senzaGpu: acceso && gpuCount === 0,
    };
  });
  // disponibili per primi; tra loro prima gli accesi, poi quelli con più VRAM
  pods.sort((a, b) => (b.disponibile - a.disponibile) || (b.acceso - a.acceso) || ((b.vramGb || 0) - (a.vramGb || 0)) || a.nome.localeCompare(b.nome));
  return pods;
}

// Un pod acceso ma con 0 GPU (RunPod lo riavvia «solo CPU» quando la sua GPU non è libera) non serve a Surrexi.
export function senzaGpu(p) {
  const n = p && (p.gpuCount != null ? p.gpuCount : p.gpu && p.gpu.count);
  return n != null && Number(n) === 0;
}
