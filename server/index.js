import {radiceFile, rottaFile} from './archivio-file.js';
import { assetDuale } from "./bootstrap/assets.js";
import { archivioSurrexi } from "./archivio.js";
// Server di Surrexi: vedi wrangler.jsonc.
// I file in pubblico/ (gli script del pod) li serve Cloudflare prima di arrivare qui.
import { WorkerEntrypoint } from "cloudflare:workers";
import { Dati, gruppoDi } from "./dati.js";
import { rottaGestionePod, gestionePod, saldo } from "./podgestione.js";
export { Dati };
import { destinazioneChat2 } from "./destinazione-chat2.js";

export class ChatPod extends WorkerEntrypoint {
  // opzioni.sfondo: lavoro di fondo (es. copertine Detective di Allusive) che non deve tenere accesa la macchina.
  async attuale(opzioni) { return destinazioneChat2(this.env, opzioni); }
  // Lavori di Mira da seguire con l'app chiusa (15/12/2026): notifica push quando sono pronti.
  async seguiLavoro(v) { return archivioSurrexi(this.env).seguiLavoro(v); }
  async smettiDiSeguire(lavoro) { return archivioSurrexi(this.env).smettiDiSeguire(lavoro); }
  // Mira sul PC (15/12/2026): vedi pc-mira.js.
  async pc(metodo, ...arg) { return archivioSurrexi(this.env).pc(metodo, ...arg); }
  async pcDalPC(token, metodo, ...arg) { return archivioSurrexi(this.env).pcDalPC(token, metodo, ...arg); }
  async sorveglia(metodo, ...arg) { return archivioSurrexi(this.env).sorveglia(metodo, ...arg); }
  // Spese delle macchine con soglia (15/12/2026): «controlla» legge il saldo RunPod qui, dove sta la chiave.
  async speseMacchine(metodo, arg) {
    if (metodo === "controlla") {
      const chiave = String(this.env.RUNPOD_API_KEY || "");
      if (!chiave) return null;
      return archivioSurrexi(this.env).speseMacchine("controlla", await saldo(chiave));
    }
    return archivioSurrexi(this.env).speseMacchine(metodo, arg);
  }
}

// Chiamate a RunPod (1/12/2026): la chiave RUNPOD_API_KEY sta SOLO qui. Il Worker del gioco
// non la conosce: quando deve accendere, spegnere o elencare i pod chiama questo punto
// d'ingresso tramite il suo service binding. Un punto d'ingresso con nome non è raggiungibile
// da Internet, solo da altri Worker dello stesso account che lo collegano.
export class RunPod extends WorkerEntrypoint {
  async richiesta(url, opz = {}) {
    const chiave = String(this.env.RUNPOD_API_KEY || "");
    if (!chiave) return { status: 500, tipo: "application/json", corpo: JSON.stringify({ title: "Chiave RunPod mancante nel server di Surrexi" }) };
    const u = new URL(String(url));
    if (u.protocol !== "https:" || u.hostname !== "api.runpod.io") {
      return { status: 400, tipo: "application/json", corpo: JSON.stringify({ title: "Solo api.runpod.io" }) };
    }
    if (u.searchParams.has("api_key")) u.searchParams.set("api_key", chiave);
    const h = new Headers();
    for (const [k, v] of Object.entries(opz.headers || {})) if (k.toLowerCase() !== "authorization") h.set(k, String(v));
    h.set("authorization", "Bearer " + chiave);
    try {
      const r = await fetch(u.toString(), {
        method: opz.method || "GET", headers: h, body: opz.body == null ? undefined : String(opz.body),
        signal: AbortSignal.timeout(20000),
      });
      return { status: r.status, tipo: r.headers.get("content-type") || "application/json", corpo: await r.text() };
    } catch (e) {
      return { status: 502, tipo: "application/json", corpo: JSON.stringify({ title: "RunPod non raggiungibile", detail: String((e && e.message) || e) }) };
    }
  }
}

// Pod e costi (2/12/2026): il gioco chiede qui accensioni, storico, tariffa, notifiche e indirizzo del pod.
export class Pod extends WorkerEntrypoint {
  async rotta(percorso, metodo, cerca, corpo) {
    const r = await archivioSurrexi(this.env).rottaPod(String(percorso), String(metodo || "GET"), String(cerca || ""), corpo == null ? null : String(corpo));
    return { status: r.status, tipo: r.headers.get("content-type") || "application/json", corpo: await r.text() };
  }
}

export default {
  async fetch(req, env) {
    const u = new URL(req.url);
    if (u.pathname.startsWith(radiceFile)) return rottaFile(req,env);
    if (u.pathname.startsWith("/bootstrap-duale/v1/")) return assetDuale(u.pathname);
    if (u.pathname === "/" || u.pathname === "") {
      return new Response("Surrexi · server", { headers: { "content-type": "text/plain; charset=utf-8" } });
    }
    // Rotte già spostate qui (archivio di Surrexi). La prima volta si copiano i dati dal gioco.
    const gruppo = gruppoDi(u.pathname);
    if (gruppo && env.DATI && env.VERIFICA) {
      const dati = archivioSurrexi(env);
      const corpo = req.method === "POST" ? await req.text() : null;
      try {
        await dati.assicura(gruppo);
        const k = u.searchParams.get("k") || req.headers.get("x-aehtra-admin") || "";
        const v = k ? await env.VERIFICA.chiave(k) : { admin: false, pod: false };
        return await dati.rotta(u.pathname, req.method, u.search, corpo, { admin: v.admin, pod: v.pod, chi: u.searchParams.get("chi") || "" });
      } catch (e) {
        console.log("ARCHIVIO_AETHRA", gruppo, String((e && e.stack) || e));
        // se l'archivio di Surrexi non risponde, si torna alla strada di prima (i dati del gioco)
        req = new Request(req.url, { method: req.method, headers: req.headers, body: corpo });
      }
    }
    // Comprare ed eliminare pod (2/12/2026): solo admin, con la chiave RunPod che sta qui.
    if (rottaGestionePod(u.pathname)) return gestionePod(req, env, u.pathname);
    if (u.pathname === "/api/aethra-interno/diagnosi-pod") {
      return Response.json(await archivioSurrexi(env).diagnosiPod());
    }
    if (u.pathname === "/api/aethra-interno/gruppi") {
      return Response.json(await archivioSurrexi(env).statoGruppi());
    }
    // Tutto il resto va al Worker del gioco, che oggi custodisce ancora i dati di Surrexi.
    // Si passa anche il paese di chi chiama, che il service binding non porta da solo.
    const h = new Headers(req.headers);
    h.set("x-aehtra-via", "aehtra");
    if (req.cf && req.cf.country) h.set("x-aehtra-paese", String(req.cf.country));
    return env.GIOCO.fetch(new Request(req.url, { method: req.method, headers: h, body: req.body, redirect: "manual" }));
  },
};
