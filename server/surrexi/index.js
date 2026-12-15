import { valuta, voceValida } from './sorveglia.js';
import {datiPratici} from './pratici.js';
import {cercaDuck, cercaNotizie, diarioPerPasso, fontiDalTelefono, fontiNumerate, istruzioniFonti, leggiPasso, passaggiRilevanti, passoUsato, queryNotizie, regolePasso, titoloPertinente} from './naviga.js';

// Il dominio precedente serve ancora i client installati e lo stesso archivio.
const origine = 'aehtra.cindrime.eu';
const intestazioni = ['admin', 'sessione', 'utente', 'dispositivo', 'ricerca', 'nome'];



function domandaWeb(t) {
  const q = t.replace(/\s+/g,' ').trim();
  if (q.length < 8 || q.length > 220 ||
      /\b(?:password|token segreto|chiave api|codice fiscale|iban)\b|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i.test(q)) return null;
  if (/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\b/i.test(q)) {
    const tema = q.replace(/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\s*(?:(?:online|sul web|su internet)\b)?[\s:,-]*/i, '').trim();
    return tema.length >= 2 ? tema : null;
  }
  if (/\x60\x60\x60|^(?:(?:mi )?(?:puoi |potresti )?)?(?:ciao|scrivi|traduci|riassumi|calcola|genera|inventa|correggi|programma|debug)\b/i.test(q) ||
      /\b(?:mio file|mia foto|allegato|mio codice|nel codice|funzione in python|in javascript|in dart|in flutter)\b/i.test(q)) return null;
  const aggiornabile=/\b(?:oggi|ieri|domani|adesso|attual[ei]|ultim[oaie]|aggiornat[oaie]|recent[ei]|notizie|previsioni|meteo|prezz[oi]|quotazion[ei]|quanto costa|disponibil[ei]|quando esce|classifica|orari)\b/i.test(q);
  const versione=/\b(?:gpt[\s-]*\d|qwen[\s-]*\d|claude[\s-]*\d|gemini[\s-]*\d|iphone\s*\d|android\s*\d|ios\s*\d|rtx\s*\d)/i.test(q);
  const domanda=/\?\s*$|^(?:qual[ei]?|che|chi|cosa|dove|quando|quanto|quanti|quante|com[e'è]|perch[eé]|spiegami|dimmi|mi dici)\b/i.test(q);
  const confronto=/^(?:differenz[ae]\s+(?:tra|fra)|confront(?:o|a)\b|comparazion[ei]\b|alternativ[ae]\s+(?:a|al|alla)|competitor\s+(?:di|del))|\bvs\.?\s/i.test(q);
  if (!(domanda||confronto)||!(aggiornabile||versione)) return null;
  if (confronto) {
    return q.replace(/^(?:differenz[ae]\s+(?:tra|fra)|confront(?:o|a)\s+(?:tra|fra)|comparazion[ei]\s+(?:tra|fra))\s*/i,'')
      .replace(/\s+(?:e\s+)?(?:i\s+)?competitor\b/i,' benchmark alternative')
      .replace(/\?$/,'').trim();
  }
  return q;
}
// --- Lettura di un link incollato (6/12/2026) ---
// Il Worker scarica la pagina e ne passa il testo al modello come una fonte.
// Solo http/https sulle porte standard, mai indirizzi interni o privati (SSRF):
// il controllo vale per l'indirizzo scritto, per ogni redirect e per gli IP
// che il nome risolve via DNS.
function linkNelTesto(t) {
  const m = /\bhttps?:\/\/[^\s<>"'`«»]+/i.exec(String(t||''));
  if (!m) return null;
  const grezzo = m[0].replace(/[).,;:!?\]}»"']+$/,'');
  try { return new URL(grezzo).href; } catch { return null; }
}
function ipv4Privato(ip) {
  const p = ip.split('.').map(Number);
  if (p.length!==4 || p.some(n=>!Number.isInteger(n)||n<0||n>255)) return true;
  const [a,b,c] = p;
  return a===0 || a===10 || a===127 || a>=224 || (a===100&&b>=64&&b<=127) || (a===169&&b===254) ||
    (a===172&&b>=16&&b<=31) || (a===192&&b===168) || (a===192&&b===0&&(c===0||c===2)) ||
    (a===198&&(b===18||b===19)) || (a===198&&b===51&&c===100) || (a===203&&b===0&&c===113);
}
function ipv6Privato(ip) {
  const x = ip.toLowerCase().replace(/^\[|\]$/g,'');
  const v4 = /(?:^|:)(\d+\.\d+\.\d+\.\d+)$/.exec(x);
  if (v4) return ipv4Privato(v4[1]);
  const mappato = /^(?:0*:)*:?ffff:([0-9a-f]{1,4}):([0-9a-f]{1,4})$/.exec(x);
  if (mappato) {
    const h = parseInt(mappato[1],16), l = parseInt(mappato[2],16);
    return ipv4Privato([h>>8,h&255,l>>8,l&255].join('.'));
  }
  return x==='::' || x==='::1' || /^(?:fc|fd|fe[89ab]|ff)/.test(x) || /^(?:0*:)+/.test(x) ||
    x.startsWith('64:ff9b:') || x.startsWith('2001:db8:') || x.startsWith('2001:0db8:') || x.startsWith('100:');
}
const nomiVietati = /(?:^|\.)(?:localhost|local|internal|intranet|lan|home|corp|home\.arpa|giveme1m\.it|cindrime\.eu|runpod\.net|runpod\.io|thundercompute\.net|workers\.dev)\.?$/i;
function linkConsentito(u) {
  let url;
  try { url = new URL(u); } catch { return 'indirizzo non valido'; }
  if (!['http:','https:'].includes(url.protocol)) return 'solo link http o https';
  if (url.username || url.password) return 'link con credenziali';
  if (url.port && !((url.protocol==='http:'&&url.port==='80')||(url.protocol==='https:'&&url.port==='443'))) return 'porta non consentita';
  const host = url.hostname;
  if (host.startsWith('[')) return ipv6Privato(host) ? 'indirizzo privato' : null;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(host)) return ipv4Privato(host) ? 'indirizzo privato' : null;
  if (!host.includes('.') || nomiVietati.test(host)) return 'indirizzo interno';
  return null;
}
async function risolveSoloPubblico(host) {
  if (host.startsWith('[') || /^\d+\.\d+\.\d+\.\d+$/.test(host)) return true;
  const tipi = await Promise.all(['A','AAAA'].map(async tipo => {
    const r = await fetch('https://cloudflare-dns.com/dns-query?name='+encodeURIComponent(host)+'&type='+tipo,
      {headers:{accept:'application/dns-json'},signal:AbortSignal.timeout(2500)});
    if (!r.ok) throw new Error('dns');
    const j = await r.json();
    return (Array.isArray(j?.Answer)?j.Answer:[]).filter(a=>a.type===(tipo==='A'?1:28)).map(a=>String(a.data));
  }));
  const ip = tipi.flat();
  if (!ip.length) return false;
  return !ip.some(x => x.includes(':') ? ipv6Privato(x) : ipv4Privato(x));
}
function entita(s) {
  const nomi = {amp:'&',lt:'<',gt:'>',quot:'"',apos:"'",nbsp:' ',egrave:'è',eacute:'é',agrave:'à',ograve:'ò',ugrave:'ù',igrave:'ì',laquo:'«',raquo:'»',rsquo:'’',lsquo:'‘',ldquo:'“',rdquo:'”',hellip:'…',ndash:'–',mdash:'—',euro:'€',copy:'©'};
  return s.replace(/&(?:#(\d+)|#x([0-9a-f]+)|([a-z]+));/gi,(m,d,h,n)=>{
    const c = d ? +d : h ? parseInt(h,16) : null;
    if (c!==null) return c>0&&c<0x110000 ? String.fromCodePoint(c) : '';
    return nomi[n.toLowerCase()] ?? m;
  });
}
function testoDaHtml(html) {
  const meta = (nome) => {
    const m = new RegExp('<meta[^>]+(?:property|name)=["\']'+nome+'["\'][^>]*>','i').exec(html);
    const c = m && /content=["']([^"']*)["']/i.exec(m[0]);
    return c ? entita(c[1]).trim() : '';
  };
  const titolo = meta('og:title') || entita((/<title[^>]*>([\s\S]*?)<\/title>/i.exec(html)?.[1]||'')).replace(/\s+/g,' ').trim();
  const descrizione = meta('og:description') || meta('description');
  let corpo = html.replace(/<!--[\s\S]*?-->/g,' ')
    .replace(/<(script|style|noscript|svg|template|iframe|head|nav|footer|form|aside)\b[\s\S]*?<\/\1\s*>/gi,' ');
  // Un solo <article> è la pagina di una notizia; tanti sono le schede di una home.
  const articoli = corpo.match(/<article\b[\s\S]*?<\/article>/gi) || [];
  const principale = (articoli.length === 1 ? articoli[0] : null) || /<main\b[\s\S]*<\/main>/i.exec(corpo)?.[0];
  if (principale && principale.length > 600) corpo = principale;
  // Prima i paragrafi e i titoli: lasciano fuori menu, elenchi di lingue e link sparsi.
  const pulisci = (h) => entita(h.replace(/<[^>]+>/g,' ')).replace(/\s+/g,' ').trim();
  const blocchi = [...corpo.matchAll(/<(p|h[1-3]|li|blockquote|pre|td)\b[^>]*>([\s\S]*?)<\/\1\s*>/gi)]
    .map(m => [m[1].toLowerCase(), pulisci(m[2])])
    .filter(([tag,t]) => tag==='p'||tag==='pre'||tag==='blockquote' ? t.length >= 30 : tag[0]==='h' ? t.length >= 3 : t.length >= 60)
    .map(([tag,t]) => tag[0]==='h' ? '## '+t : t);
  const paragrafi = blocchi.join('\n');
  if (paragrafi.replace(/## [^\n]*\n?/g,'').length >= 400)
    return {titolo: titolo.slice(0,140), testo: (descrizione && !paragrafi.includes(descrizione) ? descrizione+'\n' : '')+paragrafi};
  const testo = entita(corpo.replace(/<(?:br|\/p|\/div|\/h[1-6]|\/li|\/tr|\/section|\/article)\b[^>]*>/gi,'\n').replace(/<[^>]+>/g,' '))
    .replace(/[ \t\f\v ]+/g,' ').replace(/ *\n[\s]*/g,'\n').trim();
  return {titolo: titolo.slice(0,140), testo: (descrizione && !testo.includes(descrizione) ? descrizione+'\n' : '')+testo};
}
class LinkRifiutato extends Error {}
async function leggiLink(indirizzo) {
  let u = indirizzo;
  for (let salti = 0; salti < 4; salti++) {
    const vietato = linkConsentito(u);
    if (vietato) throw new LinkRifiutato(vietato);
    const url = new URL(u);
    if (!(await risolveSoloPubblico(url.hostname))) throw new LinkRifiutato('indirizzo privato o inesistente');
    const r = await fetch(url.href, {redirect:'manual', signal:AbortSignal.timeout(7000), headers:{
      'user-agent':'Mozilla/5.0 (compatible; SurrexiMira/1.0; +link indicato dall utente)',
      accept:'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.1','accept-language':'it,en;q=0.8'}});
    if (r.status>=300 && r.status<400 && r.headers.get('location')) {
      u = new URL(r.headers.get('location'), url).href;
      await r.body?.cancel();
      continue;
    }
    if (!r.ok) { await r.body?.cancel(); throw new LinkRifiutato('la pagina risponde con errore '+r.status); }
    const tipo = (r.headers.get('content-type')||'').toLowerCase();
    if (!/text\/html|application\/xhtml|text\/plain/.test(tipo)) { await r.body?.cancel(); throw new LinkRifiutato('non è una pagina di testo ('+(tipo.split(';')[0]||'tipo sconosciuto')+')'); }
    const reader = r.body.getReader(), pezzi = [];
    let n = 0;
    while (n < 1536*1024) {
      const {done,value} = await reader.read();
      if (done) break;
      pezzi.push(value); n += value.byteLength;
    }
    await reader.cancel().catch(()=>{});
    const dati = new Uint8Array(n); let o = 0;
    for (const p of pezzi) { dati.set(p.subarray(0, Math.min(p.byteLength, n-o)), o); o += p.byteLength; if (o>=n) break; }
    let charset = /charset=([\w-]+)/.exec(tipo)?.[1] || 'utf-8';
    if (!/charset=/.test(tipo) && tipo.includes('html')) charset = /<meta[^>]+charset=["']?([\w-]+)/i.exec(new TextDecoder('latin1').decode(dati.subarray(0,4096)))?.[1] || charset;
    let html;
    try { html = new TextDecoder(charset).decode(dati); } catch { html = new TextDecoder().decode(dati); }
    const {titolo,testo} = tipo.includes('text/plain') ? {titolo:'',testo:html.trim()} : testoDaHtml(html);
    if (testo.length < 40) throw new LinkRifiutato('la pagina non ha testo leggibile (forse serve JavaScript o un accesso)');
    return {titolo: titolo || url.hostname, url: url.href, testo};
  }
  throw new LinkRifiutato('troppi reindirizzamenti');
}

// --- Decisione rapida «cercare sul web?» (6/12/2026) ---
// Un passaggio breve del modello (poche decine di token, senza streaming) al
// posto delle sole regole a parole chiave. Se non risponde in tempo o in modo
// leggibile, si torna alle regole di domandaWeb.
const vietatoCercare = /\b(?:password|token segreto|chiave api|codice fiscale|iban)\b|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i;
function ovviamenteNo(q) {
  return q.length < 8 || q.length > 600 || vietatoCercare.test(q) || /\x60\x60\x60/.test(q) ||
    /^(?:(?:mi )?(?:puoi |potresti )?)?(?:ciao|salve|buongiorno|buonasera|grazie|ok|okay|scrivi(?:mi)?|traduci(?:mi)?|riassumi(?:mi)?|calcola(?:mi)?|genera(?:mi)?|inventa(?:mi)?|correggi(?:mi)?|riscrivi(?:mi)?|programma|debug|componi|immagina)\b/i.test(q) ||
    /\b(?:mio file|mia foto|allegato|mio codice|nel codice)\b/i.test(q);
}
function contestoPerDecisione(messages) {
  const veri = messages.filter(m => m && (m.role==='user'||m.role==='assistant') && typeof m.content==='string' &&
    !m.content.startsWith('Dati storici.') && m.content!=='Contesto ricevuto.');
  return veri.slice(-3,-1).map(m => (m.role==='user'?'Utente: ':'Mira: ')+m.content.replace(/\s+/g,' ').slice(0, m.role==='user'?200:300));
}
const regoleDecisione = 'Sei un filtro, non rispondere alla domanda. Decidi se per rispondere bene all\'ultimo messaggio dell\'utente serve cercare sul web: ' +
  'serve per fatti recenti o che cambiano (notizie, prezzi, meteo, risultati, orari, uscite, versioni di prodotti o modelli), per persone, aziende, luoghi o eventi specifici poco noti, ' +
  'e quando l\'utente chiede di verificare o cercare. Non serve per saluti, chiacchiere, opinioni, consigli generali, scrittura, traduzioni, codice, calcoli o conoscenze stabili. ' +
  'Rispondi solo con JSON su una riga: {"cerca":false} oppure {"cerca":true,"query":"…"} con una query breve per un motore di ricerca, nella lingua dell\'utente, ' +
  'che risolva i riferimenti alla conversazione e non contenga dati personali. Oggi è ';
// Chi chiede esplicitamente di cercare (anche in fondo alla frase) viene accontentato
// anche se il filtro del modello dice di no (14/12: «… Cerca la documentazione» non cercava).
const chiedeDiCercare = /\b(?:cerca(?:mi|re|la|lo)?|search|look\s+up|google)\b|\b(?:sul web|online|su internet|documentazione|fonti)\b/i;
function queryEsplicita(testo) {
  const q = testo.replace(/\b(?:cerca(?:mi|re|la|lo)?|search(?: for)?|look\s+up|google)\b(?:\s+(?:la|le|il|lo|i|gli|the))?(?:\s+(?:documentazione|fonti|online|sul web|su internet))?/gi,' ')
    .replace(/\b(?:sul web|online|su internet)\b/gi,' ').replace(/\s+/g,' ').replace(/^[\s.,;:?!-]+|[\s.,;:!-]+$/g,'').trim();
  return q.length >= 3 && !vietatoCercare.test(q) ? q.slice(0,200) : null;
}
async function decidiRicerca(testo, messages, chiamaPod) {
  const q = await decidiRicercaModello(testo, messages, chiamaPod);
  return q || (chiedeDiCercare.test(testo) ? queryEsplicita(testo) : null);
}
async function decidiRicercaModello(testo, messages, chiamaPod) {
  const contesto = contestoPerDecisione(messages);
  const contenuto = regoleDecisione + new Date().toISOString().slice(0,10) + '.\n' +
    JSON.stringify({conversazione_precedente: contesto, ultimo_messaggio: testo});
  const res = await chiamaPod({personalita:'surrexi2', model:'surrexi', stream:false, max_tokens:48, temperature:0,
    decisioneRicerca:true, messages:[{role:'user',content:contenuto}]}, 2500);
  if (!res.ok) throw new Error(String(res.status));
  const j = await res.json();
  const grezzo = String(j?.choices?.[0]?.message?.content||'');
  const m = /\{[\s\S]*\}/.exec(grezzo.replace(/<think>[\s\S]*?<\/think>/g,''));
  if (!m) throw new Error('formato');
  const d = JSON.parse(m[0]);
  if (d?.cerca !== true) return null;
  const q = String(d.query||'').replace(/\s+/g,' ').trim().slice(0,200);
  if (q.length < 2 || vietatoCercare.test(q)) return null;
  return q;
}

async function ricercaPubblica(q, lingua='it') {
  const query = q.replace(/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)(?:\s+(?:online|sul web|su internet))?(?:\s+(?:chi|cosa|dove|quando|qual è))?\s*[:,-]?\s*/i,'').trim() || q;
  const url = new URL('https://'+(lingua==='en'?'en':'it')+'.wikipedia.org/w/api.php');
  url.search = new URLSearchParams({action:'query',generator:'search',gsrsearch:query,gsrnamespace:'0',gsrlimit:'3',prop:'extracts|info',exintro:'1',explaintext:'1',exchars:'520',inprop:'url',format:'json',formatversion:'2'});
  const r = await fetch(url,{headers:{'user-agent':'Surrexi/1.0 (ricerca web, mira.cindrime.eu)'},signal:AbortSignal.timeout(6000)});
  if (!r.ok) throw new Error(String(r.status));
  const j = await r.json();
  return (j?.query?.pages || []).sort((a,b)=>(a.index||0)-(b.index||0)).map(p=>({titolo:p.title,url:p.fullurl,testo:p.extract}));
}


async function ricercaTavily(q, chiave) {
  if (!chiave) return [];
  const r = await fetch('https://api.tavily.com/search', {
    method:'POST', redirect:'manual',
    headers:{'content-type':'application/json', authorization:'Bearer '+chiave},
    body:JSON.stringify({query:q,search_depth:'basic',auto_parameters:false,max_results:3,include_answer:false,include_raw_content:false,include_images:false}),
    signal:AbortSignal.timeout(6000),
  });
  if (!r.ok) throw new Error(String(r.status));
  const j = await r.json();
  return (Array.isArray(j?.results) ? j.results : []).slice(0,3).map(p=>({titolo:p.title,url:p.url,testo:p.content}));
}
async function ricercaExa(q, chiave) {
  if (!chiave) return [];
  const risposta = await fetch('https://api.exa.ai/search',{
    method:'POST', redirect:'manual',
    headers:{'content-type':'application/json','x-api-key':chiave},
    body:JSON.stringify({query:q,type:'lite',numResults:3,contents:{highlights:true}}),
    signal:AbortSignal.timeout(6000),
  });
  if (!risposta.ok) throw new Error(String(risposta.status));
  const j = await risposta.json();
  return (Array.isArray(j?.results) ? j.results : []).slice(0,3).map(f=>({
    titolo:f.title,url:f.url,testo:Array.isArray(f.highlights) ? f.highlights.filter(t=>typeof t==='string').join(' ').slice(0,460) : '',
  }));
}

async function provaFonte(chiamata, senzaTesto=false) {
  try {
    const fonti = fontiPerModello(await chiamata(), senzaTesto);
    return {fonti, esito:fonti.length?'fonti trovate':'nessuna fonte'};
  } catch(e) {
    const code = String(e?.message||'');
    const esito = code==='401'||code==='403' ? 'accesso rifiutato' :
        code==='429' ? 'limite temporaneo' : code==='432'||code==='402' ? 'quota o credito esaurito' :
        /^[45]\d\d$/.test(code) ? 'errore '+code :
        e?.name==='TimeoutError'||e?.name==='AbortError' ? 'tempo scaduto' : 'connessione non riuscita';
    return {fonti:[],esito};
  }
}
async function ricercaChat(q, env, testoUtente='') {
  const chiave = typeof env.TAVILY_API_KEY === 'string' ? env.TAVILY_API_KEY.trim() : '';
  const riserva = typeof env.EXA_API_KEY === 'string' ? env.EXA_API_KEY.trim() : '';
  const nonConfigurato={fonti:[],esito:'non configurato'};
  // La lingua la dice chi scrive, non la query (che può essere fatta di soli nomi).
  const inglese = !/[àèéìòù]|\b(?:il|lo|la|di|che|oggi|quanto|quando|come|dove|perch[eé]|prezzo|notizie|cosa|sono|domani|cerca)\b/i.test(testoUtente||q);
  const lingua = inglese ? 'en' : 'it';
  // Tutte insieme: il tempo è quello della più lenta, non la somma.
  const [tavily, duck, notizie, wiki] = await Promise.all([
    chiave ? provaFonte(()=>ricercaTavily(q,chiave)) : nonConfigurato,
    provaFonte(()=>cercaDuck(q), true),
    provaFonte(()=>cercaNotizie(queryNotizie(q), lingua)),
    provaFonte(()=>ricercaPubblica(q, lingua)),
  ]);
  const exa = tavily.fonti.length||duck.fonti.length ? {fonti:[],esito:'non necessario'} :
    riserva ? await provaFonte(()=>ricercaExa(q,riserva)) : nonConfigurato;
  const esteso=[...tavily.fonti,...exa.fonti,...duck.fonti];
  // Le voci di Wikipedia fuori tema (la ricerca interna trova sempre qualcosa) si scartano.
  const pubblico={...wiki, fonti:wiki.fonti.filter(f=>titoloPertinente(f.titolo,q))};
  // Come farebbe una persona: apre davvero le prime pagine e ne legge il testo.
  const daAprire=[...esteso.slice(0,3), ...(esteso.length<2 ? pubblico.fonti.slice(0,1) : [])];
  const aperte=await Promise.all(daAprire.map(async f=>{
    try {
      const p=await leggiLink(f.url);
      return {titolo:p.titolo||f.titolo,url:f.url,testo:passaggiRilevanti(p.testo,q,6000),aperta:true};
    } catch { return f; }
  }));
  const aperteWeb=aperte.slice(0,Math.min(3,esteso.length)), aperteWiki=aperte.slice(Math.min(3,esteso.length));
  const visti = new Set();
  const fonti = [...aperteWeb,...notizie.fonti.slice(0,4),...esteso.slice(3),...aperteWiki,...pubblico.fonti].filter(f=>{
    if (visti.has(f.url)) return false;
    visti.add(f.url); return true;
  });
  return {fonti:fonti.slice(0,6), soloWikipedia:!esteso.length&&!notizie.fonti.length, chiaveConfigurata:!!(chiave||riserva),
    esiti:'Web: '+(duck.esito==='errore 202'?'motore bloccato dal server':duck.esito)+'; notizie: '+notizie.esito+'; Wikipedia: '+wiki.esito+'; pagine lette: '+aperte.filter(f=>f.aperta).length+'.'};
}
function fontiPerModello(fonti, senzaTesto=false) {
  return (Array.isArray(fonti) ? fonti : []).slice(0, 6).flatMap(f => {
    try {
      const url = new URL(String(f.url || ''));
      if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.href.length > 420) return [];
      const testo = String(f.testo || '').slice(0, 460);
      if (!testo.trim() && !senzaTesto) return [];
      return [{ titolo: String(f.titolo || '').slice(0, 100), url: url.href, testo }];
    } catch { return []; }
  });
}


function rispostaRicerca(testo, stream) {
  const intestazioni = {'cache-control':'no-store','x-surrexi-personalita':'surrexi2'};
  if (!stream) return Response.json({choices:[{message:{role:'assistant',content:testo}}]},{headers:intestazioni});
  return new Response('data: '+JSON.stringify({choices:[{delta:{content:testo}}]})+'\n\ndata: [DONE]\n\n',
    {headers:{...intestazioni,'content-type':'text/event-stream; charset=utf-8'}});
}


function listaFontiWeb(fonti) {
  return 'Fonti trovate sul web:\n' + fonti.map(f=>'• '+f.url).join('\n') + '\n\n';
}

function fontiPerApp(fonti, query='') {
  return fonti.map(f=>{
    const voce={titolo:String(f.titolo||'').slice(0,140),url:f.url};
    // Il passo che sostiene la risposta, dal testo già letto: l'app lo mostra evidenziato.
    try {
      const p=passoUsato(f.testo,query);
      if(p?.esatto) { voce.passo=p.passo; if(p.parole.length) voce.parole=p.parole; }
    } catch {}
    return voce;
  });
}

function anteponiFonti(res, headers, fonti, strutturate=false, query='') {
  const nota=listaFontiWeb(fonti);
  if ((headers.get('content-type')||'').includes('text/event-stream') && res.body) {
    const reader=res.body.getReader();
    const evento=strutturate ? {fonti:fontiPerApp(fonti,query)} : {choices:[{delta:{content:nota}}]};
    const prefix=new TextEncoder().encode('data: '+JSON.stringify(evento)+'\n\n');
    const stream=new ReadableStream({
      start(controller) { controller.enqueue(prefix); },
      async pull(controller) {
        try {
          const {done,value}=await reader.read();
          if(done)controller.close(); else controller.enqueue(value);
        } catch(e) { controller.error(e); }
      },
      cancel(reason) { return reader.cancel(reason); },
    });
    return new Response(stream,{status:res.status,headers});
  }
  return (async()=>{
    const raw=await res.text();
    try {
      const body=JSON.parse(raw);
      const message=body?.choices?.[0]?.message;
      if(typeof message?.content==='string') {
        if(strutturate) body.fonti=fontiPerApp(fonti,query); else message.content=nota+message.content;
        return new Response(JSON.stringify(body),{status:res.status,headers});
      }
    } catch {}
    return new Response(raw,{status:res.status,headers});
  })();
}

// Ogni 30 minuti (cron): riapre le pagine sorvegliate e avvisa con una notifica push.
async function controllaSorvegliate(env) {
  const voci = await env.CHAT_POD.sorveglia('elenco');
  for (const v of voci) {
    if (Date.now() - (v.stato?.ultimo || 0) < 25 * 60 * 1000) continue;
    try {
      const pagina = await leggiLink(v.url);
      const {stato, avviso} = await valuta(v, pagina.testo);
      await env.CHAT_POD.sorveglia('aggiorna', v.id, stato);
      if (avviso) await env.CHAT_POD.sorveglia('avvisa', avviso.titolo, avviso.corpo);
    } catch(e) {
      await env.CHAT_POD.sorveglia('aggiorna', v.id, {...(v.stato||{}), ultimo: Date.now(), errore: String(e?.message||e).slice(0,120)});
    }
  }
}

export default {
  async scheduled(evento, env, ctx) {
    ctx.waitUntil(controllaSorvegliate(env).catch(() => {}));
    ctx.waitUntil(env.CHAT_POD.speseMacchine('controlla').catch(() => {}));
  },
  async fetch(request, env) {
    const url = new URL(request.url);


    // Memoria per significato di Mira (6/12/2026): solo vettori, nessuna ricerca web e
    // nessun salvataggio. Il telefono confronta i vettori e decide cosa ricordare.
    if (url.pathname === '/api/surrexi/significato-qwen4') {
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare Surrexi 2.0.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Surrexi 2.0 è in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin a Surrexi 2.0.',503);}
      const corpo=await request.text();
      if(corpo.length>128*1024)return errore('Troppo testo.',413);
      let dati;
      try { dati=JSON.parse(corpo); } catch { return errore('Richiesta non valida.',400); }
      if(!Array.isArray(dati?.testi)||!dati.testi.length||dati.testi.length>32||!dati.testi.every(t=>typeof t==='string'&&t.trim()))
        return errore('Servono da 1 a 32 testi.',400);
      try{
        const pod = await env.CHAT_POD.attuale();
        if (!pod) return errore('Le chatbot sono in preparazione.',503);
        const thunder = pod.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id)) return errore('Istanza non valida.',503);
        const host = thunder ? pod.id+'-8000.thundercompute.net' : pod.id+'-'+(pod.legacy?8888:8000)+'.proxy.runpod.net';
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) return errore('Manca la configurazione del modello.',503);
        const res=await fetch('https://'+host+'/v1/surrexi2/significato',{
          method:'POST',redirect:'manual',body:JSON.stringify({testi:dati.testi}),
          headers:{'content-type':'application/json','x-surrexi2-token':token},
          signal:AbortSignal.timeout(35000),
        });
        if(!res.ok)return errore('Memoria per significato non disponibile sul pod.',503);
        return new Response(res.body,{status:200,headers:{'cache-control':'no-store','content-type':'application/json'}});
      }catch(e){return errore('Connessione tra il server e il pod Qwen4 non riuscita.',503);}
    }
    // Navigazione dal telefono (14/12/2026): il telefono chiede prima se cercare e cosa,
    // poi cerca e apre le pagine con la sua connessione e le manda con la chat
    // (campo ricercaTelefono). Qui solo la decisione: nessuna pagina passa dal server.
    if (url.pathname === '/api/surrexi/cerca-qwen4') {
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare Surrexi 2.0.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Surrexi 2.0 è in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin a Surrexi 2.0.',503);}
      const corpo=await request.text();
      if(corpo.length>256*1024)return errore('Troppo testo.',413);
      let dati;
      try { dati=JSON.parse(corpo); } catch { return errore('Richiesta non valida.',400); }
      const messages=Array.isArray(dati?.messages)?dati.messages:[];
      const ultimo=messages.at(-1);
      const testo=ultimo?.role==='user'&&typeof ultimo.content==='string'?ultimo.content.trim():'';
      const no=(motivo)=>Response.json({query:null,motivo},{headers:{'cache-control':'no-store'}});
      if(!testo||testo.includes('Considera questo estratto del file'))return no('niente da cercare');
      const link=linkNelTesto(testo);
      if(link)return Response.json({query:null,link},{headers:{'cache-control':'no-store'}});
      if(testo.length<=220){
        try { if(await datiPratici(testo)) return no('dati pratici dal server'); } catch {}
      }
      if(/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\b.{0,80}\b(?:online|sul web|su internet)\b/i.test(testo)) {
        const q=domandaWeb(testo);
        return q?Response.json({query:q},{headers:{'cache-control':'no-store'}}):no('domanda non adatta');
      }
      if(ovviamenteNo(testo.replace(/\s+/g,' ')))return no('non serve');
      let query=null;
      try{
        const pod = await env.CHAT_POD.attuale();
        const thunder = pod?.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!pod || (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id))) throw new Error('pod');
        const host = thunder ? pod.id+'-8000.thundercompute.net' : pod.id+'-'+(pod.legacy?8888:8000)+'.proxy.runpod.net';
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) throw new Error('token');
        query=await decidiRicerca(testo,messages,(corpo,ms)=>fetch('https://'+host+'/v1/surrexi2/completions',{
          method:'POST',redirect:'manual',body:JSON.stringify(corpo),
          headers:{'content-type':'application/json','x-surrexi2-token':token},signal:AbortSignal.timeout(ms)}));
      }catch{ query=domandaWeb(testo); }
      return query?Response.json({query},{headers:{'cache-control':'no-store'}}):no('non serve');
    }
    // Navigazione autonoma (14/12/2026): un giro alla volta. Il telefono manda il diario
    // (ricerche, risultati, pagine lette e i loro link) e Mira sceglie il passo successivo:
    // aprire pagine, cercare ancora con altre parole o fermarsi. Nessuna pagina passa da qui.
    if (url.pathname === '/api/surrexi/naviga-qwen4') {
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare Surrexi 2.0.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Surrexi 2.0 è in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin a Surrexi 2.0.',503);}
      const corpo=await request.text();
      if(corpo.length>512*1024)return errore('Troppo testo.',413);
      let dati;
      try { dati=JSON.parse(corpo); } catch { return errore('Richiesta non valida.',400); }
      const messages=Array.isArray(dati?.messages)?dati.messages:[];
      const ultimo=messages.at(-1);
      const testo=ultimo?.role==='user'&&typeof ultimo.content==='string'?ultimo.content.trim().slice(0,1500):'';
      const diario=Array.isArray(dati?.diario)?dati.diario:[];
      if(!testo||!diario.length)return errore('Manca la domanda o il diario.',400);
      const giriRimasti=Number.isInteger(dati?.giriRimasti)?dati.giriRimasti:0;
      const ok=(passo)=>Response.json(passo,{headers:{'cache-control':'no-store'}});
      const ricerche=diario.filter(v=>v?.tipo==='ricerca').map(v=>String(v.query||'')).join(' ');
      const contenuto=regolePasso(giriRimasti,new Date().toISOString().slice(0,10))+'\n\n'+
        JSON.stringify({conversazione_precedente:contestoPerDecisione(messages),ultimo_messaggio:testo})+
        '\n\nDiario della ricerca finora:\n'+diarioPerPasso(diario,testo+' '+ricerche);
      try{
        const pod = await env.CHAT_POD.attuale();
        const thunder = pod?.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!pod || (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id))) return errore('Le chatbot sono in preparazione.',503);
        const host = thunder ? pod.id+'-8000.thundercompute.net' : pod.id+'-'+(pod.legacy?8888:8000)+'.proxy.runpod.net';
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) return errore('Manca la configurazione del modello.',503);
        const res=await fetch('https://'+host+'/v1/surrexi2/completions',{
          method:'POST',redirect:'manual',
          body:JSON.stringify({personalita:'surrexi2',model:'surrexi',stream:false,max_tokens:90,temperature:0,
            messages:[{role:'user',content:contenuto}]}),
          headers:{'content-type':'application/json','x-surrexi2-token':token},signal:AbortSignal.timeout(12000)});
        if(!res.ok)return errore('Mira non risponde sul pod.',503);
        const j=await res.json();
        const passo=leggiPasso(j?.choices?.[0]?.message?.content,diario);
        if(!passo)return errore('Scelta di Mira non leggibile.',502);
        // All'ultimo giro una ricerca nuova non avrebbe il tempo di essere letta.
        return ok(passo.azione==='cerca'&&giriRimasti<=0?{azione:'basta'}:passo);
      }catch{ return errore('Connessione tra il server e il pod Qwen4 non riuscita.',503); }
    }
    if (url.pathname === '/api/surrexi/chat-qwen4') {
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare Surrexi 2.0.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Surrexi 2.0 è in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin a Surrexi 2.0.',503);}
      try{
        const reader=request.body?.getReader();
        const decoder=new TextDecoder();
        let n=0,s='';
        if(!reader)return errore('Manca il messaggio.',400);
        while(true){
          const {done,value}=await reader.read();
          if(done)break;
          n+=value.byteLength;
          if(n>3*1024*1024+128*1024){await reader.cancel();return errore('Messaggio o foto troppo grande.',413);}
          s+=decoder.decode(value,{stream:true});
        }
        s+=decoder.decode();
        let domanda;
        try { domanda=JSON.parse(s); } catch { return errore('Messaggio non valido.',400); }
        if(!domanda || typeof domanda!=='object' || Array.isArray(domanda) || domanda.personalita!=='surrexi2' || !Array.isArray(domanda.messages))
          return errore('Messaggio non valido.',400);
        let fontiMostrate=[];
        let queryFonti='';
        delete domanda.ricercaServer;  // Mai accettare fonti o istruzioni dal client.
        delete domanda.decisioneRicerca;
        const ultimo=domanda.messages.at(-1);
        const testo=ultimo?.role==='user' && typeof ultimo.content==='string' ? ultimo.content.trim() : '';
        // Ripasso e interprete (6/12/2026): le risposte e le frasi da tradurre non sono ricerche.
        const modoSpeciale=domanda.ripasso!=null||domanda.interprete!=null;
        const conEstratto=testo.includes('Considera questo estratto del file');
        const esplicitaWeb=!modoSpeciale&&/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\b.{0,80}\b(?:online|sul web|su internet)\b/i.test(testo);
        const webAcceso=request.headers.get('x-surrexi-ricerca')!=='0';
        // Le app nuove ricevono le fonti come evento a parte e le mostrano come link sotto la risposta.
        const fontiStrutturate=request.headers.get('x-surrexi-fonti')==='1';
        if(esplicitaWeb&&!webAcceso)
          return rispostaRicerca('La ricerca web è disattivata. Apri il menu +, attiva Ricerca web e riprova.',domanda.stream===true);
        if(esplicitaWeb&&(conEstratto||testo.length>220))
          return rispostaRicerca('Per cercare sul web, invia una domanda breve, senza estratti di documenti.',domanda.stream===true);
        const pod = await env.CHAT_POD.attuale();
        if (!pod) return errore('Le chatbot sono in preparazione.',503);
        const thunder = pod.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id)) return errore('Istanza non valida.',503);
        const host = thunder ? pod.id+'-8000.thundercompute.net' : pod.id+'-'+(pod.legacy?8888:8000)+'.proxy.runpod.net';
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) return errore('Manca la configurazione del modello.',503);
        const chiamaPod=(corpo,ms)=>fetch('https://'+host+'/v1/surrexi2/completions',{
          method:'POST',redirect:'manual',body:JSON.stringify(corpo),
          headers:{'content-type':'application/json','x-surrexi2-token':token},
          signal:AbortSignal.timeout(ms),
        });
        const link=testo&&!conEstratto&&!modoSpeciale ? linkNelTesto(testo) : null;
        // Pagine già cercate e lette dal telefono con la connessione di chi scrive
        // (14/12/2026): solo testo, nessun cookie. Sono dati non fidati come le altre fonti.
        const telefono=webAcceso&&!conEstratto&&!modoSpeciale ? fontiDalTelefono(domanda.ricercaTelefono) : null;
        delete domanda.ricercaTelefono;
        const usaFonti=(fonti,query,limite='',max=11000)=>{
          fontiMostrate=fonti;
          queryFonti=query||testo;
          domanda.ricercaServer=[istruzioniFonti,limite,fontiNumerate(fonti,query||testo,max)].filter(Boolean).join('\n');
        };
        if(link) {
          const dalTelefono=telefono?.pagine.find(p=>p.url===link||p.aperta);
          if(!webAcceso) {
            domanda.ricercaServer='L’utente ha incollato un link, ma la lettura dei link è spenta insieme a Ricerca web (menu +). Diglielo e non inventare il contenuto della pagina.';
          } else if(dalTelefono) {
            usaFonti([dalTelefono],testo);
          } else {
            try {
              const pagina=await leggiLink(link);
              usaFonti([{titolo:pagina.titolo,url:pagina.url,testo:pagina.testo,aperta:true}],testo);
            } catch(e) {
              const motivo=e instanceof LinkRifiutato ? e.message : e?.name==='TimeoutError'||e?.name==='AbortError' ? 'tempo scaduto' : 'connessione non riuscita';
              domanda.ricercaServer='Il server non è riuscito a leggere il link '+link.slice(0,300)+' ('+motivo+'). Dillo all’utente e non inventare il contenuto della pagina.';
            }
          }
        } else if(webAcceso && testo && !conEstratto && !modoSpeciale) {
          // Meteo (Open-Meteo) e cambi (BCE): dati esatti al posto della ricerca generica.
          let pratico=null;
          if(testo.length<=220) {
            try { pratico=await datiPratici(testo); } catch {}
          }
          if(pratico?.risposta) return rispostaRicerca(pratico.risposta,domanda.stream===true);
          if(pratico) {
            fontiMostrate=pratico.fonti;
            domanda.ricercaServer=pratico.dati;
          }
          let query=null;
          if(!pratico&&telefono?.pagine.length) {
            const lette=telefono.pagine.filter(p=>p.aperta).length;
            usaFonti(telefono.pagine,telefono.query,telefono.ricerche.length>1
              ? 'Hai navigato in autonomia dal telefono di chi scrive: ricerche fatte '+telefono.ricerche.map(q=>'«'+q+'»').join(', ')+'; pagine lette '+lette+'.'
              : 'Le pagine sono state cercate e aperte dal telefono di chi scrive.',telefono.approfondita?22000:11000);
          } else if(!pratico&&telefono?.nessuna) {
            // Il telefono ha già chiesto a Mira se cercare e la risposta era no.
          } else if(!pratico&&telefono?.query) query=telefono.query;
          else if(!pratico&&esplicitaWeb) query=domandaWeb(testo);
          else if(!pratico&&!ovviamenteNo(testo.replace(/\s+/g,' '))) {
            try { query=await decidiRicerca(testo,domanda.messages,chiamaPod); }
            catch { query=domandaWeb(testo); }
          }
          try {
            if(query) {
              const {fonti,soloWikipedia,esiti}=await ricercaChat(query,env,testo);
              if(esplicitaWeb&&!fonti.length)
                return rispostaRicerca('Non ho trovato fonti utilizzabili. '+esiti,domanda.stream===true);
              const limite = soloWikipedia ? 'Dal server la ricerca generale è bloccata: le fonti sono solo da Wikipedia. Dillo se per rispondere servirebbe altro.' : '';
              if(fonti.length) usaFonti(fonti,query,limite);
              else domanda.ricercaServer=[limite,'Nessuna fonte trovata per questa domanda ('+esiti+').'].filter(Boolean).join(' ');
            } else if(esplicitaWeb&&!telefono?.pagine.length) {
              return rispostaRicerca('Non ho avviato la ricerca. Prova con un soggetto preciso e senza dati riservati.',domanda.stream===true);
            }
          } catch {
            if(esplicitaWeb)return rispostaRicerca('La ricerca web non è disponibile al momento. Riprova più tardi.',domanda.stream===true);
          }
        }
        // 60 secondi per la risposta del pod, poi lo streaming continua senza limite:
        // con l'intensità di pensiero alta Mira può ragionare per più di un minuto.
        const attesa=new AbortController();
        const timer=setTimeout(()=>attesa.abort(),60000);
        let res;
        try {
          res=await fetch('https://'+host+'/v1/surrexi2/completions',{
            method:'POST',redirect:'manual',body:JSON.stringify(domanda),
            headers:{'content-type':'application/json','x-surrexi2-token':token},
            signal:attesa.signal,
          });
        } finally { clearTimeout(timer); }
        if(res.ok&&res.headers.get('x-surrexi-personalita')!=='surrexi2')return errore('Il pod non ha confermato il modello Qwen4.',503);
        if(!res.ok&&(res.status>=500||res.status<400||res.status===403))return errore('Qwen4 non è ancora raggiungibile sul pod.',503);
        const headers=new Headers({'cache-control':'no-store','content-type':res.headers.get('content-type')||'application/json'});
        if(res.ok)headers.set('x-surrexi-personalita','surrexi2');
        if(res.ok&&fontiMostrate.length) return anteponiFonti(res,headers,fontiMostrate,fontiStrutturate,queryFonti||testo);
        return new Response(res.body,{status:res.status,headers});
      }catch(e){return errore('Connessione tra il server e il pod Qwen4 non riuscita.',503);}
    }
    // Risposta «ancora in coda» per chi ritira un lavoro (immagine o video) quando la macchina ha un intoppo momentaneo.
    const ancoraInCoda=(lavoro,dopo)=>Response.json({lavoro,stato:'in_coda'},{status:202,headers:{'cache-control':'no-store','retry-after':dopo}});
    if (url.pathname === '/api/surrexi/immagine-qwen4') {
      // Immagini di Mira (FLUX.1 schnell sul pod): stessa prova riservata all'amministratore della chat Qwen4.
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare le immagini di Mira.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Le immagini di Mira sono in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin.',503);}
      let d;
      try{
        const s=await request.text();
        if(s.length>16*1024)return errore('Richiesta troppo lunga.',413);
        d=JSON.parse(s);
      }catch{return errore('Richiesta non valida.',400);}
      const prompt=typeof d?.prompt==='string'?d.prompt.trim():'';
      const lavoro=typeof d?.lavoro==='string'&&/^[0-9a-f]{12}$/.test(d.lavoro)?d.lavoro:null;
      if(!lavoro&&(prompt.length<2||prompt.length>1500))return errore('Scrivi cosa vuoi nell’immagine.',400);
      // Con «lavoro» si ritira un'immagine rimasta in coda sul pod (risposta 202 della prima chiamata).
      const corpo=lavoro?{lavoro}:{prompt};
      for(const k of ['larghezza','altezza','seme'])if(Number.isInteger(d[k]))corpo[k]=d[k];
      if(d.riscrivi===false)corpo.riscrivi=false;
      try{
        const pod = await env.CHAT_POD.attuale();
        if (!pod) return errore('Le chatbot sono in preparazione.',503);
        const thunder = pod.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!thunder && !/^[a-z0-9]{1,40}$/.test(pod.id)) return errore('Istanza non valida.',503);
        const host = thunder ? pod.id+'-8000.thundercompute.net' : pod.id+'-'+(pod.legacy?8888:8000)+'.proxy.runpod.net';
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) return errore('Manca la configurazione del modello.',503);
        const res=await fetch('https://'+host+'/v1/surrexi2/immagini',{
          method:'POST',redirect:'manual',body:JSON.stringify(corpo),
          headers:{'content-type':'application/json','x-surrexi2-token':token},
          signal:AbortSignal.timeout(180000),
        });
        if(res.status===404)return errore('Le immagini non sono ancora attive su questo pod.',503);
        // Intoppo della macchina mentre si aspetta un lavoro già in coda (es. gateway che si riavvia): l'app continua ad aspettare.
        if(lavoro&&res.status>=502&&res.status<=504)return ancoraInCoda(lavoro,'20');
        const headers={'cache-control':'no-store','content-type':res.headers.get('content-type')||'application/json'};
        if(res.status===202)headers['retry-after']=res.headers.get('retry-after')||'20';
        return new Response(res.body,{status:res.status,headers});
      }catch(e){
        if(lavoro)return ancoraInCoda(lavoro,'20');
        return errore('Connessione tra il server e il pod non riuscita.',503);
      }
    }
    if (url.pathname === '/api/surrexi/spese-macchine') {
      // Spese delle macchine con soglia (15/12/2026): solo amministratore.
      const no = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      const admin = request.headers.get('x-surrexi-admin') || '';
      if (!admin || admin.length > 300) return no('Accedi come amministratore.',403);
      try {
        if (!(await env.VERIFICA.chiave(admin))?.admin) return no('Solo per l’amministratore.',403);
      } catch(e) { return no('Impossibile verificare l’accesso admin.',503); }
      try {
        if (request.method === 'GET') return Response.json(await env.CHAT_POD.speseMacchine('leggi'),{headers:{'cache-control':'no-store'}});
        if (request.method !== 'POST') return no('Metodo non consentito.',405);
        const s = await request.text();
        if (s.length > 1000) return no('Richiesta troppo lunga.',413);
        const r = await env.CHAT_POD.speseMacchine('imposta', JSON.parse(s));
        if (r?.errore) return no(r.errore,400);
        return Response.json(r,{headers:{'cache-control':'no-store'}});
      } catch(e) { return no('Server non raggiungibile.',503); }
    }
    if (url.pathname === '/api/surrexi/sorveglia' || url.pathname === '/api/surrexi/sorveglia/togli') {
      // Sorveglia una pagina (15/12/2026): solo amministratore.
      const no = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      const admin = request.headers.get('x-surrexi-admin') || '';
      if (!admin || admin.length > 300) return no('Accedi come amministratore.',403);
      try {
        if (!(await env.VERIFICA.chiave(admin))?.admin) return no('Solo per l’amministratore.',403);
      } catch(e) { return no('Impossibile verificare l’accesso admin.',503); }
      try {
        if (request.method === 'GET') return Response.json({voci: await env.CHAT_POD.sorveglia('elenco')},{headers:{'cache-control':'no-store'}});
        if (request.method !== 'POST') return no('Metodo non consentito.',405);
        const s = await request.text();
        if (s.length > 4096) return no('Richiesta troppo lunga.',413);
        const d = JSON.parse(s);
        if (url.pathname.endsWith('/togli')) { await env.CHAT_POD.sorveglia('togli', String(d?.id || '')); return Response.json({ok:true}); }
        const v = voceValida(d);
        if (!v) return no('Indirizzo o richiesta non validi.',400);
        const vietato = linkConsentito(v.url);
        if (vietato) return no('Non posso sorvegliare questo indirizzo: '+vietato+'.',400);
        // Prima lettura subito: dice cosa vede adesso e fa da punto di partenza.
        let pagina;
        try { pagina = await leggiLink(v.url); }
        catch(e) { return no('Non riesco a leggere la pagina: '+(e instanceof LinkRifiutato ? e.message : 'connessione non riuscita')+'.',400); }
        const {stato} = await valuta(v, pagina.testo);
        const r = await env.CHAT_POD.sorveglia('aggiungi', {...v, nome: d.nome ? v.nome : (pagina.titolo || v.nome).slice(0,80)}, stato);
        if (r.errore) return no(r.errore,400);
        return Response.json({id: r.id, titolo: pagina.titolo, stato},{headers:{'cache-control':'no-store'}});
      } catch(e) { return no('Server non raggiungibile.',503); }
    }
    if (url.pathname.startsWith('/api/surrexi/pc/')) {
      // Mira sul PC (15/12/2026). Dall'app (amministratore): abbina, stato, comando, scollega.
      // Dal programma sul PC (token del PC): collega (con il codice), prossimo, esito.
      const no = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      const si = (o) => Response.json(o,{headers:{'cache-control':'no-store'}});
      const rotta = url.pathname.slice('/api/surrexi/pc/'.length);
      let d = {};
      if (request.method === 'POST') {
        try {
          const s = await request.text();
          if (s.length > 260*1024) return no('Richiesta troppo lunga.',413);
          d = s ? JSON.parse(s) : {};
        } catch { return no('Richiesta non valida.',400); }
        if (!d || typeof d !== 'object' || Array.isArray(d)) return no('Richiesta non valida.',400);
      } else if (request.method !== 'GET') return no('Metodo non consentito.',405);
      try {
        if (rotta === 'collega' && request.method === 'POST') {
          if (typeof d.codice !== 'string' || !/^\d{6}$/.test(d.codice.trim())) return no('Scrivi il codice di 6 cifre.',400);
          const r = await env.CHAT_POD.pc('collega', d.codice, typeof d.nome === 'string' ? d.nome : 'PC');
          return r.errore ? no(r.errore,403) : si(r);
        }
        if (rotta === 'prossimo' || rotta === 'esito') {
          if (request.method !== 'POST') return no('Metodo non consentito.',405);
          const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
          const r = rotta === 'prossimo'
            ? await env.CHAT_POD.pcDalPC(token, 'prossimo')
            : await env.CHAT_POD.pcDalPC(token, 'esito', String(d.id || ''), {stato: d.stato, output: d.output});
          if (!r || r.nonAutorizzato) return no('PC non collegato: abbinalo di nuovo dall’app.',401);
          return si(r);
        }
        const admin = request.headers.get('x-surrexi-admin') || '';
        if (!admin || admin.length > 300) return no('Accedi come amministratore.',403);
        try {
          if (!(await env.VERIFICA.chiave(admin))?.admin) return no('Solo per l’amministratore.',403);
        } catch(e) { return no('Impossibile verificare l’accesso admin.',503); }
        if (rotta === 'abbina' && request.method === 'POST') return si(await env.CHAT_POD.pc('abbina'));
        if (rotta === 'stato') return si(await env.CHAT_POD.pc('stato'));
        if (rotta === 'scollega' && request.method === 'POST') { await env.CHAT_POD.pc('scollega'); return si({ok:true}); }
        if (rotta === 'comando' && request.method === 'POST') {
          const r = await env.CHAT_POD.pc('comando', d);
          return r.errore ? no(r.errore,400) : si(r);
        }
        if (rotta === 'comando' && request.method === 'GET') {
          const r = await env.CHAT_POD.pc('leggiComando', url.searchParams.get('id') || '');
          return r ? si(r) : no('Comando non trovato.',404);
        }
        return no('Rotta non trovata.',404);
      } catch(e) { return no('Server non raggiungibile.',503); }
    }
    if (url.pathname === '/api/surrexi/segui-lavoro') {
      // L'app va in secondo piano con un'immagine o un video in coda (15/12/2026): il server lo segue e
      // manda una notifica quando è pronto. {smetti:true} quando l'app torna aperta e lo riprende da sola.
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Solo per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin.',503);}
      let d;
      try{
        const s=await request.text();
        if(s.length>2048)return errore('Richiesta troppo lunga.',413);
        d=JSON.parse(s);
      }catch{return errore('Richiesta non valida.',400);}
      const lavoro=typeof d?.lavoro==='string'&&/^[0-9a-f]{12}$/.test(d.lavoro)?d.lavoro:null;
      if(!lavoro)return errore('Lavoro non valido.',400);
      try{
        if(d.smetti===true){await env.CHAT_POD.smettiDiSeguire(lavoro);return Response.json({ok:true});}
        const tipo=d.tipo==='video'?'video':'immagine';
        const ok=await env.CHAT_POD.seguiLavoro({tipo,lavoro,testo:typeof d.testo==='string'?d.testo:''});
        return Response.json({ok},{headers:{'cache-control':'no-store'}});
      }catch(e){return errore('Server non raggiungibile.',503);}
    }
    if (url.pathname === '/api/surrexi/video-qwen4') {
      // Video di Mira (LTX-Video 13B sulla macchina Thunder, 6/12/2026): solo amministratore, come le immagini, e solo sulla
      // macchina Thunder con la scheda grande. Su RunPod non si contatta nemmeno il pod.
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare i video di Mira.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('I video di Mira sono in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin.',503);}
      let d;
      try{
        const s=await request.text();
        if(s.length>12*1024*1024)return errore('La foto è troppo grande per il video.',413);
        d=JSON.parse(s);
      }catch{return errore('Richiesta non valida.',400);}
      const prompt=typeof d?.prompt==='string'?d.prompt.trim():'';
      const lavoro=typeof d?.lavoro==='string'&&/^[0-9a-f]{12}$/.test(d.lavoro)?d.lavoro:null;
      if(!lavoro&&(prompt.length<2||prompt.length>1500))return errore('Scrivi cosa vuoi nel video.',400);
      // Con «lavoro» si chiede a che punto è un video già in coda (risposta 202 della prima chiamata).
      const corpo=lavoro?{lavoro}:{prompt};
      if(!lavoro){
        for(const k of ['larghezza','altezza','seme'])if(Number.isInteger(d[k]))corpo[k]=d[k];
        if(typeof d.secondi==='number'&&d.secondi>=1&&d.secondi<=5)corpo.secondi=d.secondi;
        if(typeof d.immagine==='string'&&d.immagine)corpo.immagine=d.immagine;
        if(d.riscrivi===false)corpo.riscrivi=false;
      }
      try{
        const pod = await env.CHAT_POD.attuale();
        if (!pod) return errore('Le chatbot sono in preparazione.',503);
        const thunder = pod.provider === 'thunder' && /^[a-z0-9](?:[a-z0-9-]{4,38}[a-z0-9])$/i.test(pod.id);
        if (!thunder) return errore('I video si possono fare solo quando Mira gira sulla macchina Thunder con la scheda grande. Adesso non sono disponibili.',503);
        if (!pod.token) return errore('Manca la configurazione del modello.',503);
        const res=await fetch('https://'+pod.id+'-8000.thundercompute.net/v1/surrexi2/video',{
          method:'POST',redirect:'manual',body:JSON.stringify(corpo),
          headers:{'content-type':'application/json','x-surrexi2-token':pod.token},
          signal:AbortSignal.timeout(180000),
        });
        if(res.status===404&&!lavoro)return errore('I video non sono ancora attivi su questa macchina.',503);
        // Intoppo della macchina mentre si aspetta un video già in coda (6/12: il gateway si è riavviato e l'app ha
        // rinunciato al primo 502). Il servizio video tiene il lavoro e il file: l'app continua ad aspettare.
        if(lavoro&&res.status>=502&&res.status<=504)return ancoraInCoda(lavoro,'20');
        const headers={'cache-control':'no-store','content-type':res.headers.get('content-type')||'application/json'};
        if(res.status===202)headers['retry-after']=res.headers.get('retry-after')||'30';
        return new Response(res.body,{status:res.status,headers});
      }catch(e){
        if(lavoro)return ancoraInCoda(lavoro,'20');
        return errore('Connessione tra il server e la macchina non riuscita.',503);
      }
    }
    if (url.pathname === '/') {
      return new Response('Surrexi · server', {headers: {'content-type': 'text/plain; charset=utf-8'}});
    }
    url.protocol = 'https:';
    url.host = origine;
    url.pathname = url.pathname.replace(/^\/api\/surrexi(?=\/|$)/, '/api/aehtra');
    const headers = new Headers(request.headers);
    headers.delete('host');
    for (const nome of intestazioni) {
      const nuovo = 'x-surrexi-' + nome;
      if (headers.has(nuovo)) {
        headers.set('x-aehtra-' + nome, headers.get(nuovo));
        headers.delete(nuovo);
      }
    }
    return fetch(new Request(url, {
      method: request.method, headers, body: request.body, duplex: 'half', redirect: 'manual',
    }));
  },
};