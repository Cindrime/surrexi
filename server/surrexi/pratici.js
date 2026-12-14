// Dati pratici per Mira (6/12/2026): meteo da Open-Meteo e cambi valuta dalla BCE.
// Servizi gratuiti e senza chiave. Il Worker riconosce la domanda, prende i dati
// e li passa a Mira già calcolati: Mira li racconta, non li inventa e non fa conti.
// Al servizio esterno arrivano solo il nome della città o niente (cambi).

const UA = {'user-agent': 'Surrexi/1.0 (dati pratici, mira.cindrime.eu)'};
const FONTE_METEO = 'https://open-meteo.com/';
const FONTE_BCE = 'https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.it.html';

// --- Meteo -------------------------------------------------------------------

// Parole sicure: bastano da sole. Le altre (piove, temperatura…) contano solo con una città.
// Dopo «farà» o «pioverà» \b non vale (la à non è una lettera per \b): fine parola esplicita.
const METEO_FORTE = /\b(?:meteo|che tempo (?:fa|farà|fara|ha fatto)|previsioni (?:del tempo|meteo))(?![\wàèéìòù])/i;
const METEO_DEBOLE = /\b(?:piover[àa]|piove|nevica|nevicher[àa]|temperatura|quanti gradi|fa (?:caldo|freddo))(?![\wàèéìòù])/i;
const QUANDO = /\b(?:oggi|stasera|stanotte|domani|dopodomani|adesso|ora|questa settimana|nel weekend|nel fine settimana|nei prossimi giorni)\b/i;

/** Città chiesta nella domanda sul meteo, o '' se manca. null se non è una domanda sul meteo. */
export function domandaMeteo(testo) {
  const q = String(testo || '').replace(/\s+/g, ' ').trim();
  if (q.length < 4 || q.length > 160) return null;
  const forte = METEO_FORTE.test(q);
  if (!forte && !(METEO_DEBOLE.test(q) && QUANDO.test(q))) return null;
  const senzaQuando = q.replace(QUANDO, ' ');
  const m = senzaQuando.match(/\b(?:a|ad|in|di|per|su|sul|sulla|da)\s+([A-ZÀ-Ý][\p{L}'’.-]*(?:\s+(?:(?:di|del|della|sul|sulla|in|al|d['’]|de|la|le|lo|san|santa|sant['’])\s*)?[A-ZÀ-Ý][\p{L}'’.-]*){0,3})/u)
    || senzaQuando.match(/\b[Mm]eteo\s+([A-ZÀ-Ý][\p{L}'’.-]*(?:\s+[A-ZÀ-Ý][\p{L}'’.-]*){0,2})/u)
    // tutto minuscolo dalla tastiera o dalla dettatura: «meteo a torino domani»
    || senzaQuando.match(/\b(?:meteo|tempo fa|tempo farà|del tempo|piove|piover[àa]|nevica|temperatura|gradi|caldo|freddo)\s+(?:a|ad|in|di|per|su)\s+([\p{L}'’.-]{2,}(?:\s+[\p{L}'’.-]{2,}){0,2}?)\s*(?:[?!.,]|$)/iu);
  const citta = m ? m[1].replace(/[?!.,;:]+$/, '').trim() : '';
  if (!citta || /^(?:questa|questo|qui|casa|solito)$/i.test(citta)) return forte ? '' : null;
  return citta.slice(0, 60);
}

function giorno(testo) {
  if (/\bdopodomani\b/i.test(testo)) return 2;
  if (/\bdomani\b/i.test(testo)) return 1;
  if (/\b(?:oggi|stasera|stanotte|adesso|ora)\b/i.test(testo)) return 0;
  return null;
}

const CODICI_WMO = {
  0: 'sereno', 1: 'quasi sereno', 2: 'poco nuvoloso', 3: 'coperto', 45: 'nebbia', 48: 'nebbia con brina',
  51: 'pioviggine debole', 53: 'pioviggine', 55: 'pioviggine intensa', 56: 'pioviggine gelata', 57: 'pioviggine gelata intensa',
  61: 'pioggia debole', 63: 'pioggia', 65: 'pioggia forte', 66: 'pioggia gelata', 67: 'pioggia gelata forte',
  71: 'neve debole', 73: 'neve', 75: 'neve forte', 77: 'granelli di neve',
  80: 'rovesci deboli', 81: 'rovesci', 82: 'rovesci violenti', 85: 'rovesci di neve', 86: 'rovesci di neve forti',
  95: 'temporale', 96: 'temporale con grandine', 99: 'temporale con grandine forte',
};
const cielo = c => CODICI_WMO[c] ?? 'condizioni non indicate';

async function json(url, ms = 5000) {
  const r = await fetch(url, {headers: UA, signal: AbortSignal.timeout(ms)});
  if (!r.ok) throw new Error(String(r.status));
  return r.json();
}

export async function datiMeteo(citta, testo) {
  const geo = new URL('https://geocoding-api.open-meteo.com/v1/search');
  geo.search = new URLSearchParams({name: citta, count: '1', language: 'it', format: 'json'});
  const luogo = (await json(geo))?.results?.[0];
  if (!luogo) return {risposta: `Non trovo la località «${citta}». Prova con il nome della città, per esempio «meteo a Torino».`};
  const prev = new URL('https://api.open-meteo.com/v1/forecast');
  prev.search = new URLSearchParams({
    latitude: String(luogo.latitude), longitude: String(luogo.longitude), timezone: 'auto', forecast_days: '4',
    current: 'temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,precipitation',
    daily: 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,wind_speed_10m_max',
  });
  const j = await json(prev);
  const nome = [luogo.name, luogo.admin1, luogo.country].filter(Boolean).filter((v, i, a) => a.indexOf(v) === i).join(', ');
  const c = j.current || {}, d = j.daily || {};
  const righe = [`Località: ${nome}. Fuso orario locale: ${j.timezone || 'non indicato'}.`];
  if (c.time) righe.push(`Adesso (${c.time.replace('T', ' ')}): ${cielo(c.weather_code)}, ${c.temperature_2m} °C (percepiti ${c.apparent_temperature} °C), umidità ${c.relative_humidity_2m}%, vento ${c.wind_speed_10m} km/h, precipitazioni ${c.precipitation} mm.`);
  const nomi = ['Oggi', 'Domani', 'Dopodomani', 'Fra tre giorni'];
  for (let i = 0; i < (d.time || []).length; i++) {
    righe.push(`${nomi[i] || d.time[i]} (${d.time[i]}): ${cielo(d.weather_code[i])}, minima ${d.temperature_2m_min[i]} °C, massima ${d.temperature_2m_max[i]} °C, probabilità di pioggia ${d.precipitation_probability_max[i] ?? 'n.d.'}%, precipitazioni ${d.precipitation_sum[i]} mm, vento fino a ${d.wind_speed_10m_max[i]} km/h.`);
  }
  const g = giorno(testo);
  const focus = g == null ? 'Riassumi adesso e i prossimi giorni.' : `L’utente chiede soprattutto di: ${nomi[g].toLowerCase()}.`;
  return {
    dati: 'Dati meteo verificati dal server, da Open-Meteo (previsioni, possono cambiare). ' + focus +
      ' Usa solo questi numeri, senza inventarne altri, e cita Open-Meteo come fonte.\n' + righe.join('\n'),
    fonti: [{titolo: 'Open-Meteo', url: FONTE_METEO, testo: nome}],
  };
}

// --- Cambi valuta --------------------------------------------------------------

// Dalla più specifica alla più generica: «dollaro canadese» prima di «dollaro».
const VALUTE = [
  [/dollar[oi]\s+canades[ei]/, 'CAD'], [/dollar[oi]\s+australian[oi]/, 'AUD'], [/dollar[oi]\s+neozelandes[ei]/, 'NZD'],
  [/dollar[oi]\s+(?:di\s+)?hong\s*kong/, 'HKD'], [/dollar[oi]\s+(?:di\s+)?singapore/, 'SGD'],
  [/franc(?:o|hi)\s+svizzer[oi]|\bfranchi\b|\bfranco\b/, 'CHF'], [/coron[ae]\s+cec[ah]e?/, 'CZK'], [/coron[ae]\s+svedes[ei]/, 'SEK'],
  [/coron[ae]\s+norveges[ei]/, 'NOK'], [/coron[ae]\s+danes[ei]/, 'DKK'], [/coron[ae]\s+islandes[ei]/, 'ISK'],
  [/lir[ae]\s+turc(?:a|he)/, 'TRY'], [/rupi[ae]\s+indonesian[ae]/, 'IDR'], [/rupi[ae](?:\s+indian[ae])?/, 'INR'],
  [/pes[oi]\s+messican[oi]|\bpesos?\b/, 'MXN'], [/pes[oi]\s+filippin[oi]/, 'PHP'], [/\bdollar[oi](?:\s+(?:american[oi]|usa|statunitens[ei]))?|\$/, 'USD'],
  [/sterlin[ae]|\bpound\b|£/, 'GBP'], [/\byen\b|¥/, 'JPY'], [/\byuan\b|renminbi/, 'CNY'], [/\b(?:leu|lei)\b(?:\s+romen[oi])?/, 'RON'],
  [/\bzloty\b|\bzłoty\b/, 'PLN'], [/fiorin[oi](?:\s+ungheres[ei])?/, 'HUF'], [/\breais?\b/, 'BRL'], [/\brand\b/, 'ZAR'],
  [/\bwon\b/, 'KRW'], [/\bshekel\b/, 'ILS'], [/\bringgit\b/, 'MYR'], [/\bbaht\b/, 'THB'], [/\beuro\b|€/, 'EUR'],
];
const CODICI = new Set(['EUR', 'USD', 'JPY', 'BGN', 'CZK', 'DKK', 'GBP', 'HUF', 'PLN', 'RON', 'SEK', 'CHF', 'ISK', 'NOK', 'TRY', 'AUD', 'BRL', 'CAD', 'CNY', 'HKD', 'IDR', 'ILS', 'INR', 'KRW', 'MXN', 'MYR', 'NZD', 'PHP', 'SGD', 'THB', 'ZAR']);

/** {importo, da, a} se la domanda chiede un cambio di valuta, altrimenti null. */
export function domandaCambio(testo) {
  const q = String(testo || '').replace(/\s+/g, ' ').trim();
  if (q.length < 5 || q.length > 160) return null;
  let s = q.toLowerCase();
  const trovate = [];
  for (const [re, cod] of VALUTE) {
    const g = new RegExp(re.source, 'g');
    s = s.replace(g, (m, ...r) => {
      trovate.push({cod, pos: r.at(-2)});
      return ' '.repeat(m.length);
    });
  }
  for (const m of q.matchAll(/\b([A-Z]{3})\b/g)) {
    if (CODICI.has(m[1]) && !trovate.some(t => t.pos === m.index)) trovate.push({cod: m[1], pos: m.index});
  }
  trovate.sort((a, b) => a.pos - b.pos);
  const valute = trovate.map(t => t.cod).filter((c, i, a) => a.indexOf(c) === i);
  if (!valute.length || (valute.length === 1 && valute[0] === 'EUR')) return null;
  const numero = q.match(/(\d{1,3}(?:[.\s]\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?)\s*(?:mila|k)?/i);
  const intento = /\b(?:cambio|cambi|tasso|tassi|convert\w*|valgono|vale|quotazione|corrispond\w*)\b|\bquant[oie]\s+(?:fa|fanno|sono|fanno)\b/i.test(q);
  if (!intento && !(numero && valute.length >= 2)) return null;
  let importo = 1;
  if (numero) {
    let n = numero[1];
    n = /,\d+$/.test(n) || /[.\s]\d{3}(?:[.\s]|$)/.test(n) && !/^\d+\.\d{1,2}$/.test(n) ? n.replace(/[.\s]/g, '').replace(',', '.') : n.replace(',', '.');
    importo = Number(n) * (/mila|k/i.test(numero[0]) ? 1000 : 1);
    if (!Number.isFinite(importo) || importo <= 0 || importo > 1e12) importo = 1;
  }
  // L'importo è della valuta scritta subito dopo il numero («10 mila corone ceche»).
  const dopo = numero ? trovate.find(t => t.pos >= numero.index)?.cod : null;
  if (valute.length === 1) return numero ? {importo, da: valute[0], a: 'EUR'} : {importo, da: 'EUR', a: valute[0]};
  const da = dopo || valute[0];
  return {importo, da, a: valute.find(c => c !== da)};
}

export function leggiBce(xml) {
  const data = (String(xml).match(/time=['"](\d{4}-\d{2}-\d{2})['"]/) || [])[1];
  const tassi = {EUR: 1};
  for (const m of String(xml).matchAll(/currency=['"]([A-Z]{3})['"]\s+rate=['"]([\d.]+)['"]/g)) tassi[m[1]] = Number(m[2]);
  return {data, tassi};
}

const fmt = (n, cifre = 2) => n.toLocaleString('it-IT', {minimumFractionDigits: cifre, maximumFractionDigits: cifre});

export async function datiCambio({importo, da, a}) {
  const r = await fetch('https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml', {headers: UA, signal: AbortSignal.timeout(5000)});
  if (!r.ok) throw new Error(String(r.status));
  const {data, tassi} = leggiBce(await r.text());
  if (!data || !tassi.USD) throw new Error('bce');
  for (const c of [da, a]) {
    if (!tassi[c]) return {risposta: `La BCE non pubblica il cambio per ${c}. Valute disponibili: ${Object.keys(tassi).join(', ')}.`};
  }
  const uno = tassi[a] / tassi[da];
  const risultato = importo * uno;
  const cifre = risultato >= 100 ? 2 : 4;
  return {
    dati: `Cambio di riferimento ufficiale della Banca centrale europea (BCE) del ${data}, già calcolato dal server: ` +
      `${fmt(importo, importo % 1 ? 2 : 0)} ${da} = ${fmt(risultato, cifre)} ${a}. Tasso: 1 ${da} = ${fmt(uno, 4)} ${a}; 1 ${a} = ${fmt(1 / uno, 4)} ${da}. ` +
      'Riporta questi numeri senza ricalcolarli. Precisa che è il cambio di riferimento BCE (aggiornato nei giorni lavorativi verso le 16) e che banche e servizi di pagamento applicano commissioni o un cambio diverso.',
    fonti: [{titolo: 'BCE, tassi di cambio di riferimento', url: FONTE_BCE, testo: data}],
  };
}

/**
 * Domanda su meteo o cambi: {dati, fonti} da dare a Mira, {risposta} da mostrare
 * subito (città mancante o servizio giù), oppure null se non riguarda questi dati.
 */
export async function datiPratici(testo) {
  const cambio = domandaCambio(testo);
  if (cambio) {
    try { return await datiCambio(cambio); } catch { return {risposta: 'Il servizio dei cambi della BCE non risponde in questo momento. Riprova tra poco.'}; }
  }
  const citta = domandaMeteo(testo);
  if (citta === null) return null;
  if (!citta) return {risposta: 'Per quale città? Scrivi per esempio «meteo a Torino domani».'};
  try { return await datiMeteo(citta, testo); } catch { return {risposta: 'Il servizio meteo non risponde in questo momento. Riprova tra poco.'}; }
}
