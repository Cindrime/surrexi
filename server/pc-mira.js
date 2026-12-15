// Mira sul PC (15/12/2026): il programma «Mira sul PC» per Windows si abbina con un codice di 6 cifre
// mostrato nell'app (nessuna chiave da copiare), poi chiede al server i comandi che l'app gli manda.
// Le azioni delicate (sovrascrivere, eseguire script, leggere file) le conferma Andrei sul PC.
// Qui solo la coda: lo stato vive nel Durable Object di Surrexi.

export const AZIONI_PC = ['apri', 'crea_cartella', 'scrivi_file', 'elenca', 'leggi_file', 'esegui'];
const MAX_CODA = 30;

const stringa = (v, max) => typeof v === 'string' && v.length <= max ? v : null;

/** Controlla e ripulisce un comando che arriva dall'app. null se non è valido. */
export function comandoValido(c) {
  if (!c || typeof c !== 'object' || !AZIONI_PC.includes(c.azione)) return null;
  const percorso = stringa(c.percorso, 600);
  const spiegazione = stringa(c.spiegazione ?? '', 300) ?? '';
  switch (c.azione) {
    case 'apri': case 'crea_cartella': case 'elenca': case 'leggi_file':
      return percorso && percorso.trim() ? {azione: c.azione, percorso: percorso.trim(), spiegazione} : null;
    case 'scrivi_file': {
      const contenuto = stringa(c.contenuto ?? '', 200 * 1024);
      return percorso && percorso.trim() && contenuto !== null ? {azione: c.azione, percorso: percorso.trim(), contenuto, spiegazione} : null;
    }
    case 'esegui': {
      const script = stringa(c.script, 20 * 1024);
      const tipo = c.tipo === 'cmd' ? 'cmd' : 'powershell';
      return script && script.trim() ? {azione: c.azione, script, tipo, spiegazione} : null;
    }
  }
  return null;
}

async function sha(s) {
  const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return Array.from(new Uint8Array(b), x => x.toString(16).padStart(2, '0')).join('');
}
const casuale = (n) => Array.from(crypto.getRandomValues(new Uint8Array(n)), x => x.toString(16).padStart(2, '0')).join('');

/** Metodi del Durable Object (st = this.ctx.storage). */
export const pcMira = {
  async abbina(st) {
    const codice = String(100000 + (crypto.getRandomValues(new Uint32Array(1))[0] % 900000));
    await st.put('pc:codice', {codice, scade: Date.now() + 10 * 60 * 1000, tentativi: 0});
    return {codice, scade: Date.now() + 10 * 60 * 1000};
  },
  async collega(st, codice, nome) {
    const c = await st.get('pc:codice');
    if (!c || Date.now() > c.scade) return {errore: 'Codice scaduto: chiedine uno nuovo nell’app Mira.'};
    if (String(codice).trim() !== c.codice) {
      // Pochi tentativi: dopo 5 sbagliati il codice non vale più.
      c.tentativi++;
      if (c.tentativi >= 5) await st.delete('pc:codice'); else await st.put('pc:codice', c);
      return {errore: 'Codice sbagliato.'};
    }
    await st.delete('pc:codice');
    const token = casuale(32);
    const pcs = (await st.get('pc:collegati')) || [];
    pcs.push({hash: await sha(token), nome: String(nome || 'PC').slice(0, 60), creato: Date.now(), visto: Date.now()});
    await st.put('pc:collegati', pcs.slice(-3));
    return {token};
  },
  async pcDaToken(st, token) {
    if (typeof token !== 'string' || token.length !== 64) return null;
    const h = await sha(token), pcs = (await st.get('pc:collegati')) || [];
    const pc = pcs.find(p => p.hash === h);
    if (!pc) return null;
    if (Date.now() - pc.visto > 20000) { pc.visto = Date.now(); await st.put('pc:collegati', pcs); }
    return pc;
  },
  async stato(st) {
    const pcs = (await st.get('pc:collegati')) || [];
    const coda = (await st.get('pc:coda')) || [];
    return {
      collegati: pcs.map(p => ({nome: p.nome, creato: p.creato, visto: p.visto, acceso: Date.now() - p.visto < 60000})),
      registro: coda.slice(-20).reverse().map(({contenuto, script, ...resto}) => resto),
    };
  },
  async scollega(st) { await st.delete(['pc:collegati', 'pc:codice']); },
  async comando(st, c) {
    const v = comandoValido(c);
    if (!v) return {errore: 'Comando non valido.'};
    if (!((await st.get('pc:collegati')) || []).length) return {errore: 'Nessun PC collegato: collegalo da Strumenti di Mira › Mira sul PC.'};
    const coda = (await st.get('pc:coda')) || [];
    const id = casuale(6);
    coda.push({id, ...v, stato: 'in_attesa', creato: Date.now()});
    await st.put('pc:coda', coda.slice(-MAX_CODA));
    return {id};
  },
  async leggiComando(st, id) {
    const c = ((await st.get('pc:coda')) || []).find(x => x.id === id);
    if (!c) return null;
    const {contenuto, script, ...resto} = c;
    return resto;
  },
  // Il PC prende il comando più vecchio in attesa (quelli vecchi di oltre 10 minuti scadono).
  async prossimo(st, pc) {
    const coda = (await st.get('pc:coda')) || [];
    let cambiata = false;
    for (const c of coda) {
      if (c.stato === 'in_attesa' && Date.now() - c.creato > 10 * 60 * 1000) { c.stato = 'scaduto'; cambiata = true; }
    }
    const c = coda.find(x => x.stato === 'in_attesa');
    if (c) { c.stato = 'preso'; c.pc = pc.nome; c.preso = Date.now(); cambiata = true; }
    if (cambiata) await st.put('pc:coda', coda);
    return c || null;
  },
  async esito(st, id, e) {
    const coda = (await st.get('pc:coda')) || [];
    const c = coda.find(x => x.id === id && x.stato === 'preso');
    if (!c) return false;
    c.stato = ['fatto', 'rifiutato', 'errore'].includes(e?.stato) ? e.stato : 'errore';
    c.output = typeof e?.output === 'string' ? e.output.slice(0, 20000) : '';
    c.finito = Date.now();
    delete c.contenuto; delete c.script; // il testo resta solo sul PC e nell'app
    await st.put('pc:coda', coda);
    return true;
  },
};
