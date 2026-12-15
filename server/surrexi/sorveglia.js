// Sorveglia una pagina (15/12/2026): «avvisami quando il prezzo scende sotto 50 €», «quando compare
// "disponibile"», «quando cambia». Il Worker surrexi la riapre ogni 30 minuti (cron) e manda una
// notifica push. Le voci stanno nel Durable Object di Surrexi; qui la logica, senza rete.

export const MAX_VOCI = 10;
export const GIORNI = 30;

const NUM = String.raw`\d{1,3}(?:[.\s ]\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?`;
const PREZZO = new RegExp(String.raw`(?:€\s?(${NUM})|(${NUM})\s?(?:€|EUR\b|euro\b))`, 'gi');

/** «1.299,00» → 1299; «59.90» → 59.9 */
export function numero(s) {
  let t = String(s).replace(/[\s ]/g, '');
  if (/,\d{1,2}$/.test(t)) t = t.replace(/\./g, '').replace(',', '.');
  else if (/\.\d{3}(?:\.|$)/.test(t)) t = t.replace(/\./g, '');
  return Number(t);
}

/** Prezzi in euro trovati nel testo della pagina (al massimo 200). */
export function prezzi(testo) {
  const out = [];
  for (const m of String(testo).matchAll(PREZZO)) {
    const v = numero(m[1] || m[2]);
    if (Number.isFinite(v) && v > 0 && v < 1e7) out.push(v);
    if (out.length >= 200) break;
  }
  return out;
}

async function impronta(testo) {
  // Le cifre cambiano sempre (orari, contatori): l'impronta guarda solo le parole.
  const t = String(testo).replace(/\d+/g, '#').replace(/\s+/g, ' ').trim().slice(0, 200000);
  const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t));
  return Array.from(new Uint8Array(b).slice(0, 12), x => x.toString(16).padStart(2, '0')).join('');
}

/** Controlla una pagina appena letta. Restituisce il nuovo stato e, se serve, l'avviso. */
export async function valuta(voce, testo, adesso = Date.now()) {
  const stato = {...(voce.stato || {}), ultimo: adesso, errore: null};
  let avviso = null;
  const nome = voce.nome || new URL(voce.url).hostname;
  if (voce.modo === 'prezzo') {
    const p = prezzi(testo);
    const minimo = p.length ? Math.min(...p) : null;
    stato.valore = minimo;
    const sotto = minimo !== null && minimo <= voce.soglia;
    if (sotto && !stato.avvisato) {
      avviso = {titolo: 'Prezzo sceso: ' + nome, corpo: `Ora c'è un prezzo di ${minimo.toLocaleString('it-IT')} € (la tua soglia era ${voce.soglia.toLocaleString('it-IT')} €).`};
    }
    stato.avvisato = sotto;
  } else if (voce.modo === 'parola') {
    const c = String(testo).toLowerCase().includes(String(voce.parola).toLowerCase());
    if (c && !stato.presente) avviso = {titolo: 'Novità su ' + nome, corpo: `Nella pagina adesso c'è «${voce.parola}».`};
    stato.presente = c;
  } else {
    const h = await impronta(testo);
    // Al massimo un avviso ogni 6 ore per le pagine che cambiano spesso.
    if (stato.impronta && h !== stato.impronta && adesso - (stato.avvisatoIl || 0) > 6 * 3600 * 1000) {
      avviso = {titolo: 'La pagina è cambiata: ' + nome, corpo: 'Aprila per vedere cosa c’è di nuovo.'};
      stato.avvisatoIl = adesso;
    }
    stato.impronta = h;
  }
  return {stato, avviso};
}

/** Controlla e ripulisce una voce che arriva dall'app. null se non è valida. */
export function voceValida(d) {
  if (!d || typeof d !== 'object') return null;
  let u;
  try { u = new URL(String(d.url || '')); } catch { return null; }
  if (!['https:', 'http:'].includes(u.protocol) || u.href.length > 800) return null;
  const modo = ['prezzo', 'parola', 'cambia'].includes(d.modo) ? d.modo : 'cambia';
  const v = {url: u.href, modo, nome: String(d.nome || u.hostname).slice(0, 80)};
  if (modo === 'prezzo') {
    const s = Number(d.soglia);
    if (!Number.isFinite(s) || s <= 0) return null;
    v.soglia = s;
  }
  if (modo === 'parola') {
    const p = String(d.parola || '').trim();
    if (p.length < 2 || p.length > 80) return null;
    v.parola = p;
  }
  return v;
}

/** Metodi del Durable Object (st = this.ctx.storage). */
export const sorvegliaDO = {
  async elenco(st) { return (await st.get('sorveglia')) || []; },
  async aggiungi(st, v, stato) {
    const l = ((await st.get('sorveglia')) || []).filter(x => x.url !== v.url || x.modo !== v.modo);
    if (l.length >= MAX_VOCI) return {errore: `Sorveglio già ${MAX_VOCI} pagine: togline una dall'app.`};
    const id = Array.from(crypto.getRandomValues(new Uint8Array(5)), x => x.toString(16).padStart(2, '0')).join('');
    l.push({id, ...v, creato: Date.now(), stato: stato || {}});
    await st.put('sorveglia', l);
    return {id};
  },
  async togli(st, id) { await st.put('sorveglia', ((await st.get('sorveglia')) || []).filter(x => x.id !== id)); },
  async aggiorna(st, id, stato) {
    const l = (await st.get('sorveglia')) || [];
    const v = l.find(x => x.id === id);
    if (!v) return;
    v.stato = stato;
    await st.put('sorveglia', l.filter(x => Date.now() - x.creato < GIORNI * 86400000));
  },
};
