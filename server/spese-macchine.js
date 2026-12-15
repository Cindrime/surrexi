// Spese delle macchine con soglia (15/12/2026): il server controlla ogni 30 minuti il saldo
// RunPod e la spesa all'ora dei pod accesi e manda una notifica push se si supera la soglia
// scelta nell'app (pagina Strumenti di Mira › Spese delle macchine). Non spegne niente da solo.

export const PREDEFINITE = {saldoMin: 10, oraMax: 6};
const RIPETI_MS = 6 * 3600 * 1000;

export function soglieValide(d) {
  if (!d || typeof d !== 'object') return null;
  const n = (x, max) => { const v = Number(x); return Number.isFinite(v) && v >= 0 && v <= max ? Math.round(v * 100) / 100 : null; };
  const saldoMin = n(d.saldoMin, 10000), oraMax = n(d.oraMax, 1000);
  if (saldoMin === null || oraMax === null) return null;
  return {saldoMin, oraMax, attivo: d.attivo !== false};
}

/** Cosa notificare (o null), dato il saldo letto, le soglie e gli ultimi avvisi. */
export function valutaSpese(s, soglie, avvisi = {}, adesso = Date.now()) {
  if (!s || soglie?.attivo === false) return {avviso: null, avvisi};
  const nuovi = {...avvisi};
  const righe = [];
  if (Number.isFinite(s.saldo) && soglie.saldoMin > 0 && s.saldo < soglie.saldoMin && (avvisi.saldo == null || adesso - avvisi.saldo > RIPETI_MS)) {
    righe.push(`il saldo RunPod è ${s.saldo.toFixed(2)} $ (soglia ${soglie.saldoMin} $)` +
      (s.oreRimaste ? `, circa ${Math.floor(s.oreRimaste)} h con le macchine accese adesso` : ''));
    nuovi.saldo = adesso;
  }
  if (Number.isFinite(s.spesaOra) && soglie.oraMax > 0 && s.spesaOra > soglie.oraMax && (avvisi.ora == null || adesso - avvisi.ora > RIPETI_MS)) {
    righe.push(`le macchine accese costano ${s.spesaOra.toFixed(2)} $/h (soglia ${soglie.oraMax} $/h)`);
    nuovi.ora = adesso;
  }
  if (!righe.length) return {avviso: null, avvisi: nuovi};
  return {avviso: {titolo: 'Spese delle macchine', corpo: 'Attenzione: ' + righe.join('; ') + '.'}, avvisi: nuovi};
}
