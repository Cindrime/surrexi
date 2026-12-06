// Archivio di Surrexi (1/12/2026): un Durable Object tutto suo, separato da quello del gioco.
// I dati arrivano dal gioco gruppo per gruppo: la prima volta che serve un gruppo, si copiano
// le sue chiavi (ingresso «Verifica» del gioco) e da lì in poi si leggono e scrivono solo qui.
import { DurableObject } from "cloudflare:workers";
import { COPPIE_CALIBRA, RIPETUTE_CALIBRA } from "./calibra.js";
import { leggiStoricoCosti, riconciliaPod, podUrlAggiornato, spegniSeAcceso, storicoAdd } from "./pod.js";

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
        if (url !== (await st.get("podurl"))) { await st.put("podurl", url); await st.put("podaggiornato", new Date().toISOString()); }
        await st.put("podCambiatoQuando", Date.now());
        return J({ ok: true, url });
      }
      case "/api/aehtra/pod": {
        if (metodo === "POST") {
          const j = json(); if (!j) return new Response("json", { status: 400 });
          const url = String(j.url || "").trim(); if (!urlOk(url)) return new Response("url", { status: 400 });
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
          await st.put("podPreferito", id);
          return J({ ok: true, id });
        }
        return J({ id: (await st.get("podPreferito")) || null });
      }
      case "/api/aehtra/podurl-attuale": return J({ url: await podUrlAggiornato(cx) });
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
    const cx = this.cxPod();
    try { await riconciliaPod(cx, true); } catch (e) {}
    try {
      const ultimo = (await this.ctx.storage.get("ultimoUsoChat")) || 0;
      if (ultimo && Date.now() - ultimo > 60 * 60 * 1000) await spegniSeAcceso(cx);
    } catch (e) {}
    await this.ctx.storage.setAlarm(Date.now() + 15 * 60 * 1000);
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
