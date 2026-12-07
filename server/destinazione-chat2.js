import { archivioSurrexi } from "./archivio.js";
import { idPodDaUrl } from "./pod.js";
import { gql } from "./runpod.js";

// Chiamato esclusivamente tramite il service binding. Prima di affidare la chat
// al pod registrato verifichiamo che appartenga all'account RunPod configurato.
export async function destinazioneChat2(env, opzioni) {
  const archivio = archivioSurrexi(env);
  const attiva = await archivio.chatAttiva({ sfondo: opzioni?.sfondo === true });
  if (attiva) return attiva;
  const stato = await archivio.rottaPod("/api/aehtra/podurl-attuale", "GET", "", null);
  const id = idPodDaUrl((await stato.json()).url);
  if (!id || id.length > 40 || !env.RUNPOD_API_KEY) return null;
  let p;
  try {
    const r = await fetch("https://api.runpod.io/v2/pods/" + id, {
      headers: {authorization: "Bearer " + env.RUNPOD_API_KEY}, redirect: "manual",
      signal: AbortSignal.timeout(6000),
    });
    if (r.ok) p = await r.json();
    else if (r.status !== 404) return null;
  } catch { /* Il pannello supporta anche GraphQL. */ }
  if (!p?.env) {
    const dati = await gql(fetch, env.RUNPOD_API_KEY,
      `query { pod(input: {podId: "${id}"}) { id desiredStatus env } }`);
    p = dati.pod;
  }
  if (p?.id !== id || (p.status || p.desiredStatus) !== "RUNNING") return null;
  const variabili = Array.isArray(p.env) ? Object.fromEntries(p.env.map(e => {
    if (typeof e !== "string") return [e.key, e.value];
    const separatore = e.indexOf("=");
    return [e.slice(0, separatore), e.slice(separatore + 1)];
  })) : p.env || {};
  if (variabili.SURREXI2_TOKEN) return {id, token: variabili.SURREXI2_TOKEN};

  // Compatibilità con l'installazione manuale, già attiva prima della migrazione.
  if (id === env.SURREXI2_POD_LEGACY) {
    const prova = await fetch(`https://${id}-8000.proxy.runpod.net/v1/surrexi2/gateway`, {
      redirect: "manual", signal: AbortSignal.timeout(3000),
    }).catch(() => null);
    if (!prova?.ok || (await prova.json().catch(() => ({}))).gateway !== "surrexi2")
      return {id, legacy: true};
  }
  if (!variabili.AFFINITY_TOKEN) return null;
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(variabili.AFFINITY_TOKEN),
    {name: "HMAC", hash: "SHA-256"}, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode("surrexi2-pod:" + id));
  return {id, token: Array.from(new Uint8Array(sig), b => b.toString(16).padStart(2,"0")).join("")};
}
