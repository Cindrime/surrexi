// Pagina del programma «Addestra Mira». Parla solo con il programma sul PC (127.0.0.1).
'use strict';
let S = null;              // ultimo /api/stato
let scheda = 'macchina';
let offerte = null, errOfferte = '';
let giri = 1, schedeScelte = 0, partenza = 'giro1', stima = null, valAperta = null, datiVal = null;
const $ = (q, el = document) => el.querySelector(q);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const soldi = x => (x == null ? '—' : (x < 0 ? '-' : '') + '$' + Math.abs(x).toFixed(2).replace('.', ','));
const ora = t => { if (!t) return '—'; const d = new Date(t); if (d.getFullYear() < 2000) return '—'; return d.toLocaleString('it-IT', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }); };
const durata = m => m < 60 ? `${m} min` : `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, '0')}`;

async function api(p, corpo, metodo) {
  const op = { method: metodo || (corpo ? 'POST' : 'GET'), headers: { 'X-Addestra-Mira': '1' } };
  if (corpo instanceof FormData) op.body = corpo;
  else if (corpo) { op.body = JSON.stringify(corpo); op.headers['content-type'] = 'application/json'; }
  const r = await fetch(p, op);
  const j = await r.json().catch(() => ({ errore: 'risposta non valida' }));
  if (!r.ok || j.errore) throw new Error(j.errore || ('errore ' + r.status));
  return j;
}
function avviso(t, errore) {
  const m = $('#messaggio'); m.textContent = t; m.className = errore ? 'errore' : ''; m.hidden = false;
  clearTimeout(avviso.t); avviso.t = setTimeout(() => m.hidden = true, errore ? 9000 : 4500);
}
async function prova(f, ok) { try { const r = await f(); if (ok) avviso(ok); await aggiorna(); return r; } catch (e) { avviso(e.message, true); } }

// ---------- dialoghi (tutte le cancellazioni e gli spegnimenti chiedono conferma qui) ----------
function dialogo(html, bottoni) {
  return new Promise(ris => {
    $('#dialogo').innerHTML = html + '<div class="azioni">' + bottoni.map((b, i) =>
      `<button class="b ${b.cl || ''}" data-i="${i}">${esc(b.t)}</button>`).join('') + '</div>';
    $('#velo').hidden = false;
    $('#dialogo').querySelectorAll('.scelta[data-t]').forEach(el => el.onclick = () => {
      $('#dialogo').querySelectorAll('.scelta[data-t]').forEach(x => x.classList.toggle('si', x === el)); });
    $('#dialogo').querySelectorAll('.azioni button').forEach(el => el.onclick = () => {
      const b = bottoni[+el.dataset.i]; const v = b.v === undefined ? true : (typeof b.v === 'function' ? b.v() : b.v);
      $('#velo').hidden = true; ris(v);
    });
  });
}
const conferma = (titolo, testo, si, rosso) => dialogo(`<h2>${esc(titolo)}</h2><p>${testo}</p>`,
  [{ t: 'Annulla', cl: 'vuoto', v: false }, { t: si, cl: rosso ? 'rosso' : '', v: true }]);

// ---------- stato ----------
async function aggiorna() {
  try { S = await api('/api/stato'); } catch (e) { $('#numerini').innerHTML = `<div class="allarme-box">Il programma non risponde: ${esc(e.message)}</div>`; return; }
  disegna();
}
function prog() { try { return S.vivo && S.vivo.progresso ? S.vivo.progresso : null; } catch { return null; } }

function numerini() {
  const m = S.macchina, v = S.vivo || {};
  let statoM = 'spenta', cl = '';
  if (m) { statoM = v.raggiunta ? (v.pronto ? 'accesa · pronta' : 'accesa · si prepara') : (v.status || 'si accende'); cl = 'acceso'; }
  const credito = S.credito_stimato;
  const n = [
    [statoM, 'Macchina', cl],
    [m ? soldi(m.prezzo_ora) + '/h' : '—', 'Costo l\'ora'],
    [m ? durata(m.minuti) : '—', 'Accesa da'],
    [m ? soldi(m.spesa) : '—', 'Spesa di questa macchina'],
    [credito == null ? 'scrivilo' : soldi(credito), 'Credito Thunder stimato', credito != null && credito < 3 ? 'allarme' : ''],
    [soldi(S.spesa_totale), 'Spesa totale col programma'],
  ];
  $('#numerini').innerHTML = n.map(x => `<div class="num ${x[2] || ''}"><b>${esc(x[0])}</b><span>${esc(x[1])}</span></div>`).join('');
  const a = [];
  if (!S.chiavi.thunder || !S.chiavi.hf) a.push(`<div class="info-box">Prima volta? Metti la chiave di Thunder e il token di Hugging Face in <a href="#" data-vai="impostazioni">Impostazioni</a>. Restano cifrati solo su questo PC.</div>`);
  const p = prog();
  if (m && v.raggiunta && v.pronto && !(p && p.attivo)) a.push(`<div class="allarme-box">La macchina è accesa e non sta lavorando: paghi ${soldi(m.prezzo_ora)} l'ora. Avvia un lavoro oppure salva e spegni.</div>`);
  if (credito != null && credito < 3) a.push(`<div class="allarme-box">Credito Thunder stimato basso (${soldi(credito)}). Salva il lavoro e spegni la macchina.</div>`);
  if (S.backup.da_salvare && m) a.push(`<div class="info-box">C'è lavoro non ancora salvato su Hugging Face. <a href="#" data-vai="backup">Salva</a> prima di spegnere.</div>`);
  if (v.errore && m) a.push(`<div class="info-box">${esc(v.errore)}</div>`);
  $('#avvisi').innerHTML = a.join('');
  $('#avvisi').querySelectorAll('[data-vai]').forEach(el => el.onclick = e => { e.preventDefault(); vai(el.dataset.vai); });
}

function cartaProgresso() {
  const p = prog();
  if (!p) return '';
  const nomi = { prepara: 'Preparazione della macchina', addestra: 'Addestramento', esame: 'Esame', salva: 'Salvataggio su Hugging Face', fermato: 'Lavoro fermato' };
  if (p.attivo) {
    const fatto = Math.max(0, Math.min(100, p.percentuale || 0));
    const trascorsi = (p.quando - p.inizio) / 60;
    let fine = '';
    if (fatto >= 3 && trascorsi > 1) { const tot = trascorsi / (fatto / 100); const resta = Math.max(0, tot - trascorsi); fine = `Fine stimata alle ${new Date(Date.now() + resta * 60000).toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' })} · mancano circa ${Math.round(resta)} min`; }
    const vecchio = Date.now() / 1000 - p.quando > 300;
    return `<div class="carta"><div class="riga" style="justify-content:space-between"><h2 style="margin:0">${esc(nomi[p.lavoro] || p.lavoro)} in corso</h2><span class="perc">${fatto.toFixed(fatto >= 10 ? 0 : 1).replace('.', ',')}%</span></div>
      <div class="barra"><i style="width:${fatto}%"></i></div>
      <div class="nota">Fase ${p.fase_n} di ${p.fasi}: ${esc(p.fase)}${p.dettaglio ? ' · ' + esc(p.dettaglio) : ''}</div>
      ${fine ? `<div class="nota">${fine}</div>` : ''}
      ${vecchio ? '<div class="avviso">Nessun aggiornamento da qualche minuto: la macchina potrebbe essersi fermata.</div>' : ''}
      <div class="nota">Il lavoro continua sulla macchina anche se chiudi questo programma o spegni il PC.</div>
      <button class="t rosso" id="ferma">Ferma questo lavoro</button></div>`;
  }
  const cl = p.esito === 'ok' ? 'esito-promosso' : 'esito-errore';
  return `<div class="carta"><h2>Ultimo lavoro: ${esc(nomi[p.lavoro] || p.lavoro)}</h2><div class="${cl}">${p.esito === 'ok' ? '✓' : '✗'} ${esc(p.messaggio || '')}</div>
    <div class="nota">Concluso alle ${new Date(p.quando * 1000).toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' })}</div></div>`;
}

// ---------- scheda Macchina ----------
function sMacchina() {
  const m = S.macchina, v = S.vivo || {};
  if (!m) {
    if (!offerte && !errOfferte && S.chiavi.thunder && !caricaOfferte.inCorso) caricaOfferte();
    let h = `<div class="carta"><h2>Accendi la macchina</h2><p class="nota">Serve una scheda da 80 GB (Mira si addestra solo lì). Con 2, 4 o 8 schede ognuna tiene una copia di Mira e si divide il lavoro: si finisce prima ma si paga di più all'ora. Disco 250 GB. Si paga a minuti da quando la accendi a quando la spegni. Alla prima accensione il programma prepara la macchina da solo (30-45 minuti: scarica Mira e gli strumenti).</p>`;
    if (!S.chiavi.thunder) h += `<p>Prima metti la chiave di Thunder in <a href="#" data-vai="impostazioni">Impostazioni</a>.</p>`;
    else if (!offerte) h += errOfferte ? `<div class="avviso">${esc(errOfferte)}</div><button class="b vuoto" id="ricOff">Riprova</button>` : '<p class="nota">Leggo i prezzi da Thunder…</p>';
    else if (!offerte.length) h += '<p class="avviso">Thunder adesso non ha schede da 80 GB.</p><button class="b vuoto" id="ricOff">Ricarica</button>';
    else h += offerte.map(o => `<div class="offerta"><div><b>${esc(o.nome)}</b> ${o.consiglio ? '<span class="consiglio">consigliata</span>' : ''}<div class="nota" style="margin:0">${o.schede > 1 ? `<b>${o.schede} schede</b> · ` : '1 scheda · '}${o.vram} GB · ${o.cpu} vCPU · disco ${o.disco} GB · ${o.libera ? 'disponibile' : 'non disponibile ora'}</div></div>
      <div class="riga"><b>${soldi(o.prezzo_ora)}/h</b><button class="b" data-accendi="${esc(o.chiave)}" ${o.libera ? '' : 'disabled'}>Accendi</button></div></div>`).join('') + '<button class="t" id="ricOff">Ricarica i prezzi</button>';
    return h + '</div>';
  }
  const p = prog();
  let h = cartaProgresso();
  h += `<div class="carta"><h2>${esc(m.nome)}${(m.schede || 1) > 1 ? ` · ${m.schede} schede` : ''} · ${soldi(m.prezzo_ora)}/h</h2>
    <table><tr><td>Stato su Thunder</td><td>${esc(v.status || '…')}</td></tr>
    <tr><td>Accesa dalle</td><td>${ora(m.creata)} (${durata(m.minuti)}, ${soldi(m.spesa)})</td></tr>
    <tr><td>Pronta per addestrare</td><td>${v.pronto ? '<span class="giusta">sì</span>' : 'non ancora'}</td></tr>
    <tr><td>${(v.schede || m.schede || 1) > 1 ? `Schede video (${v.schede || m.schede})` : 'Scheda video'}</td><td>${v.gpu ? v.gpu.split(' | ').map((g, i) => `${(v.schede || 1) > 1 ? `${i + 1}: ` : ''}${esc(g)}`).join('<br>') : '—'} <span class="nota">(uso %, memoria usata, memoria totale)</span></td></tr>
    <tr><td>Disco</td><td>${esc(v.disco || '—')}</td></tr>
    <tr><td>Codice macchina</td><td>${esc(m.uuid)}</td></tr></table>
    <div class="riga" style="margin-top:12px">
      ${v.raggiunta && !v.pronto && !(p && p.attivo) ? '<button class="b vuoto" id="prepara">Riprova la preparazione</button>' : ''}
      <button class="b rosso" id="spegni">Spegni la macchina</button></div>
    <p class="nota">Spegnere su Thunder vuol dire cancellare la macchina: il disco si perde. Per questo il programma ti fa salvare prima su Hugging Face. I tuoi file restano su questo PC e si ricaricano da soli sulla prossima macchina.</p></div>`;
  return h;
}

// ---------- scheda File ----------
function sFile() {
  const f = S.file || [];
  const conta = s => f.filter(x => x.stato === s).length;
  let h = `<div class="carta"><h2>File d'addestramento</h2>
    <p class="nota">Carica un .jsonl, .json, .csv o uno .zip con dentro questi. Il programma lo controlla, toglie le righe che non vanno e ti dice perché. Un file entra nell'addestramento solo dopo «Approva». Un file d'esame non si addestra: serve solo a misurare Mira prima e dopo.</p>
    <div class="zona" id="zona">Trascina qui i file (anche .zip) oppure <b>clicca per sceglierli</b></div>
    <input type="file" id="scegli" multiple accept=".jsonl,.json,.csv,.zip" hidden>
    <p class="nota" style="margin-top:10px">${conta('da approvare')} da approvare · ${conta('approvato')} approvati · ${conta('esame')} d'esame · ${conta('addestrato')} già addestrati</p></div>`;
  if (!f.length) return h + '<div class="carta"><p class="nota">Nessun file ancora.</p></div>';
  h += '<div class="carta">' + [...f].reverse().map(x => {
    const r = x.rapporto || {};
    const tolte = Object.values(r.tolte || {}).reduce((a, b) => a + b, 0);
    const sotto = x.tipo === 'esame'
      ? `${x.esempi} domande · ${r.esame_auto || 0} corrette in automatico, ${r.esame_mano || 0} da votare a mano`
      : `${x.esempi} esempi · ${r.con_pensiero || 0} con ragionamento`;
    return `<div class="file"><div class="riga" style="justify-content:space-between"><div><div class="nome">${esc(x.nome)}</div>
      <div class="sotto">${sotto}${tolte ? ` · ${tolte} righe tolte` : ''} · licenza: ${esc(r.licenza || 'non indicata')} · ${esc(lingueTesto(r.lingue))} · caricato ${ora(x.caricato)}</div></div>
      <span class="stato s-${x.stato.replace(' ', '-')}">${esc(x.stato)}</span></div>
      <div class="riga" style="margin-top:6px">
        <button class="t" data-leggi="${x.id}">Leggi il controllo</button>
        ${x.stato === 'da approvare' ? `<button class="b" data-az="approva" data-id="${x.id}">Approva</button><button class="b vuoto" data-az="scarta" data-id="${x.id}">Scarta</button>` : ''}
        ${x.stato === 'approvato' ? `<button class="t" data-az="addestrato" data-id="${x.id}">Segna già addestrato</button>` : ''}
        ${x.stato === 'addestrato' ? `<button class="t" data-az="riapprova" data-id="${x.id}">Addestra di nuovo</button>` : ''}
        <button class="t rosso" data-elimina="${x.id}" data-nome="${esc(x.nome)}">Elimina</button></div></div>`;
  }).join('') + '</div>';
  return h;
}
function lingueTesto(l) {
  if (!l) return '';
  const tot = Object.values(l).reduce((a, b) => a + b, 0) || 1;
  return Object.entries(l).sort((a, b) => b[1] - a[1]).slice(0, 6).map(([k, n]) => `${k} ${Math.round(n * 100 / tot)}%`).join(' ');
}
function htmlRapporto(nome, r, tipo) {
  let h = `<h3 style="color:var(--oro)">${esc(nome)}</h3>`;
  if (r.errore) return h + `<div class="tolte">${esc(r.errore)}</div>`;
  h += `<div>Righe nel file: ${r.righe} · tenute: <b>${r.valide}</b></div>`;
  for (const [k, n] of Object.entries(r.tolte || {})) h += `<div class="tolte">✗ ${n} tolte: ${esc(k)}</div>`;
  for (const [k, n] of Object.entries(r.avvisi || {})) h += `<div class="avviso">⚠ ${n}: ${esc(k)}</div>`;
  if (r.lingue) h += `<div class="nota">Lingue: ${esc(lingueTesto(r.lingue))}</div>`;
  if (tipo === 'esame') h += `<div class="nota">${r.esame_auto || 0} domande con risposta attesa (punteggio automatico), ${r.esame_mano || 0} senza (le voti tu leggendo le risposte).</div>`;
  if ((r.campioni || []).length) {
    h += `<div class="nota">Esempi presi a caso, da rileggere prima di approvare:</div>`;
    h += r.campioni.map(c => `<div class="campione"><b>D:</b> ${esc(c.domanda)}\n<b>${tipo === 'esame' ? 'Attesa' : 'R'}:</b> ${esc(c.risposta || (tipo === 'esame' ? '(nessuna: voto a mano)' : ''))}${c.ragionamento ? '\n<span class="nota">con ragionamento</span>' : ''}</div>`).join('');
  }
  return h;
}

async function caricaFile(lista) {
  if (!lista.length) return;
  let tipo = 'addestramento', lic = '';
  const scelto = await dialogo(`<h2>${lista.length === 1 ? 'Che file è?' : `Che file sono? (${lista.length})`}</h2>
    <div class="scelte"><div class="scelta si" data-t="addestramento"><b>Per addestrare Mira</b><span>Esempi domanda → risposta da imparare</span></div>
    <div class="scelta" data-t="esame"><b>È un esame (non si addestra)</b><span>Domande con la risposta attesa, usate solo per misurare Mira prima e dopo</span></div></div>
    <label>Licenza o provenienza (se nel file non c'è già)</label>
    <select id="lic"><option value="">Già scritta nel file o nello zip</option><option>Miei (scritti da me)</option><option>CC BY 4.0</option><option>CC0</option><option>MIT</option><option>Apache-2.0</option><option>ODC-BY</option><option>OFL</option><option>CC BY-SA</option><option>CC BY-NC</option></select>
    <p class="nota">Regola: solo materiale che chiede solo la citazione nei Crediti (CC BY, CC0, MIT, Apache, OFL, ODC-BY) o scritto da te. Le altre licenze vengono rifiutate.</p>`,
    [{ t: 'Annulla', cl: 'vuoto', v: false }, { t: 'Carica e controlla', v: () => { lic = $('#lic').value; tipo = $('.scelta.si').dataset.t; return true; } }]);
  if (!scelto) return;
  const fd = new FormData();
  for (const f of lista) fd.append('file', f);
  fd.append('tipo', tipo); fd.append('licenza', lic);
  avviso('Controllo dei file in corso…');
  try {
    const r = await api('/api/carica', fd);
    await aggiorna();
    await dialogo(`<h2>Controllo dei file</h2>${r.rapporti.map(x => htmlRapporto(x.nome, x.rapporto || { errore: x.errore }, tipo)).join('')}
      <p class="nota">I file caricati restano «da approvare»: rileggili e premi Approva nell'elenco.</p>`, [{ t: 'OK' }]);
  } catch (e) { avviso(e.message, true); }
}

// ---------- scheda Addestra ----------
function sAddestra() {
  const p = prog();
  let h = cartaProgresso();
  const appr = (S.file || []).filter(x => x.stato === 'approvato');
  const es = (S.file || []).filter(x => x.stato === 'esame');
  h += `<div class="carta"><h2>Addestra Mira</h2>
    <p class="nota">${appr.length} file approvati, ${es.length} file d'esame. Prima e dopo l'addestramento Mira fa l'esame con le domande dei tuoi file d'esame. Se dopo fa meno risposte giuste di prima, l'adattatore nuovo non diventa quello di partenza.</p>
    <label>Da dove parte</label>
    <div class="scelte">
      <div class="scelta ${partenza === 'giro1' ? 'si' : ''}" data-part="giro1"><b>Giro 1 del 13/12</b><span>Il migliore verificato finora (consigliato)</span></div>
      <div class="scelta ${partenza === 'ultimo' ? 'si' : ''}" data-part="ultimo"><b>Ultimo promosso</b><span>L'ultimo adattatore che ha passato l'esame con questo programma</span></div>
      <div class="scelta ${partenza === 'nuovo' ? 'si' : ''}" data-part="nuovo"><b>Da zero</b><span>Adattatore nuovo sopra la Mira di oggi</span></div></div>
    <label>Quanti giri sugli stessi file</label>
    <div class="riga"><button class="b ${giri === 1 ? '' : 'vuoto'}" data-giri="1">1 giro</button><button class="b ${giri === 2 ? '' : 'vuoto'}" data-giri="2">2 giri</button></div>
    ${htmlSchede()}
    <div id="stima" style="margin-top:12px">${htmlStima()}</div>
    <div class="riga" style="margin-top:14px"><button class="b grande" id="addestra" ${appr.length && !(p && p.attivo) ? '' : 'disabled'}>Addestra adesso</button></div></div>`;
  h += `<div class="carta"><h2>Fai solo l'esame</h2><p class="nota">Risponde alle domande dei tuoi file d'esame senza addestrare: prima senza adattatore, poi con quello che scegli. L'adattatore non si tocca.</p>
    <div class="riga"><select id="adEsame"><option value="ultimo">Ultimo promosso</option><option value="giro1">Giro 1 del 13/12</option><option value="nuovo">Solo Mira senza adattatore</option></select>
    <button class="b vuoto" id="soloEsame" ${es.length && !(p && p.attivo) ? '' : 'disabled'}>Fai solo l'esame</button></div></div>`;
  return h;
}
function schedeMacchina() { return Math.max(1, (S.vivo && S.vivo.schede) || (S.macchina && S.macchina.schede) || 1); }
function htmlSchede() {
  const n = schedeMacchina();
  if (n < 2) return '';
  const scelte = [1, 2, 4, 8].filter(x => x <= n);
  if (!scelte.includes(n)) scelte.push(n);
  const att = schedeScelte || n;
  return `<label>Quante schede usare</label>
    <div class="riga">${scelte.map(x => `<button class="b ${att === x ? '' : 'vuoto'}" data-schede="${x}">${x === 1 ? '1 scheda' : x + ' schede'}${x === n ? ' (tutte)' : ''}</button>`).join('')}</div>
    <p class="nota">La macchina si paga intera anche se usi meno schede: di solito conviene usarle tutte.</p>`;
}
function htmlStima() {
  if (!stima) return '<p class="nota">Calcolo tempo e costo…</p>';
  let h = `<div class="info-box">${stima.esempi} esempi${stima.senza_pensiero ? ` (${stima.senza_pensiero} senza ragionamento: lo aggiunge prima la Mira di base)` : ''} · ${stima.domande} domande d'esame${stima.tolte_esame ? ` · ${stima.tolte_esame} esempi tolti perché uguali a domande d'esame` : ''}<br>
    Durata stimata${stima.schede > 1 ? ` con ${stima.schede} schede` : ''}: <b>circa ${durata(stima.minuti)}</b> · costo stimato <b>${soldi(stima.costo)}</b> (a ${soldi(stima.prezzo_ora)}/h)</div>`;
  h += (stima.avvisi || []).map(a => `<div class="avviso">⚠ ${esc(a)}</div>`).join('');
  return h;
}
async function caricaStima() { try { stima = await api('/api/stima?giri=' + giri + '&schede=' + (schedeScelte || schedeMacchina())); } catch (e) { stima = null; } if (scheda === 'addestra') { const el = $('#stima'); if (el) el.innerHTML = htmlStima(); } }

// ---------- scheda Com'è andata ----------
function sAndata() {
  const vs = S.valutazioni || [];
  if (!vs.length) return '<div class="carta"><h2>Com\'è andata</h2><p class="nota">Ancora nessun addestramento o esame.</p></div>';
  let h = '<div class="carta"><h2>Com\'è andata</h2><table><tr><th>Quando</th><th>Cosa</th><th>Esame</th><th>Esito</th><th></th></tr>';
  for (const v of vs) {
    const cosa = v.tipo === 'esame' ? 'Solo esame' : `${v.giri} ${v.giri === 1 ? 'giro' : 'giri'} · ${v.esempi} esempi${v.schede > 1 ? ` · ${v.schede} schede` : ''} · da ${nomePart(v.partenza)}`;
    const es = v.stato === 'in corso' ? '<span class="davotare">in corso</span>' : v.stato !== 'finito' ? `<span class="esito-errore">${esc(v.stato)}</span>` : `<span class="esito-${(v.esito || '').replace(' ', '-')}">${esc(testoEsito(v))}</span>`;
    h += `<tr><td>${ora(v.quando)}</td><td>${esc(cosa)}</td><td>${esc(v.riassunto || (v.prima ? `${v.prima.giuste} su ${v.prima.totale}` : '—'))}</td><td>${es}</td>
      <td>${v.stato !== 'in corso' ? `<button class="t" data-val="${esc(v.id)}">Apri</button>` : ''}</td></tr>`;
  }
  h += '</table></div>';
  if (datiVal) h += htmlValutazione();
  return h;
}
const nomePart = p => ({ giro1: 'giro 1 del 13/12', ultimo: 'ultimo promosso', nuovo: 'zero' }[p] || p);
function testoEsito(v) {
  return { promosso: 'Promosso: diventa la nuova partenza', peggiorato: 'Peggiorato: adattatore NON usato', 'senza esame': 'Senza esame: decidi tu', esame: 'Solo esame' }[v.esito] || v.esito || '';
}
function htmlValutazione() {
  const { valutazione: v, voti } = datiVal;
  const lati = v.tipo === 'esame' ? ['senza adattatore', 'con adattatore'] : ['prima', 'dopo'];
  let h = `<div class="carta"><h2>${v.tipo === 'esame' ? 'Esame' : 'Addestramento'} del ${ora(v.quando)}</h2>`;
  if (v.messaggio) h += `<div class="nota">${esc(v.messaggio)}</div>`;
  h += `<div class="esito-${(v.esito || '').replace(' ', '-')}" style="font-weight:700;font-size:16px">${esc(testoEsito(v))}${v.promosso ? ' ✓ promosso' : ''}</div>`;
  if (v.prima || v.dopo) {
    const P = v.prima, D = v.dopo;
    h += `<h3>Punteggio</h3><div style="font-size:18px"><b>${P ? `${P.giuste} su ${P.totale}` : '—'}</b> ${lati[0]} → <b>${D ? `${D.giuste} su ${D.totale}` : '—'}</b> ${lati[1]}${P && D ? ` <span class="${D.giuste >= P.giuste ? 'giusta' : 'sbagliata'}">(${D.giuste - P.giuste >= 0 ? '+' : ''}${D.giuste - P.giuste})</span>` : ''}</div>`;
    const daV = (P ? P.da_votare : 0) + (D ? D.da_votare : 0);
    if (daV) h += `<div class="davotare">${daV} risposte da votare a mano (sotto).</div>`;
    const materie = new Set([...Object.keys((P || {}).materie || {}), ...Object.keys((D || {}).materie || {})]);
    if (materie.size) {
      h += '<table><tr><th>Materia</th><th>' + esc(lati[0]) + '</th><th>' + esc(lati[1]) + '</th></tr>';
      for (const m of [...materie].sort()) {
        const a = ((P || {}).materie || {})[m], b = ((D || {}).materie || {})[m];
        const c = a && b ? (b[0] > a[0] ? 'giusta' : b[0] < a[0] ? 'sbagliata' : '') : '';
        h += `<tr><td>${esc(m)}</td><td>${a ? `${a[0]} / ${a[1]}` : '—'}</td><td class="${c}">${b ? `${b[0]} / ${b[1]}` : '—'}</td></tr>`;
      }
      h += '</table>';
    }
  }
  if ((v.perdita || []).length) h += `<h3>Perdita durante l'addestramento (deve scendere)</h3>${grafico(v.perdita)}<div class="nota">da ${v.perdita[0][1].toFixed(2).replace('.', ',')} a ${v.perdita[v.perdita.length - 1][1].toFixed(2).replace('.', ',')} in ${v.perdita.length} passi</div>`;
  if (v.tipo === 'addestramento' && v.stato === 'finito' && !v.promosso && v.adattatore) h += `<div class="riga" style="margin-top:10px"><button class="b vuoto" id="promuovi" data-val="${esc(v.id)}">Usalo comunque come partenza</button></div>`;
  if ((v.domande || []).length) {
    h += `<h3>Domande (${v.domande.length})</h3>`;
    for (const d of v.domande) {
      h += `<div class="file"><div class="nome">${esc(d.domanda.slice(0, 600))}</div><div class="sotto">${esc(d.materia || '')}${d.attese && d.attese.length ? ' · attesa: ' + esc(d.attese.join(' | ').slice(0, 300)) : ' · nessuna risposta attesa: voto a mano'}</div>
        <div class="affiancate" style="margin-top:6px">${['prima', 'dopo'].map((lato, i) => cella(v, d, d[lato], lato, lati[i], voti)).join('')}</div></div>`;
    }
  }
  return h + '</div>';
}
function cella(v, d, r, lato, nome, voti) {
  if (!r) return `<div><div class="nota">${esc(nome)}</div><div class="risp nota">—</div></div>`;
  let giud = '';
  if (r.auto) giud = r.giusta ? '<span class="giusta">✓ giusta</span>' : '<span class="sbagliata">✗ sbagliata</span>';
  else {
    const k = d.id + '|' + lato, vv = voti[k];
    giud = `${vv === true ? '<span class="giusta">✓ giusta (tuo voto)</span>' : vv === false ? '<span class="sbagliata">✗ sbagliata (tuo voto)</span>' : '<span class="davotare">da votare</span>'}
      <button class="t" data-voto="1" data-dom="${esc(d.id)}" data-lato="${lato}" data-v="${esc(v.id)}">✓ Giusta</button><button class="t rosso" data-voto="0" data-dom="${esc(d.id)}" data-lato="${lato}" data-v="${esc(v.id)}">✗ Sbagliata</button>`;
  }
  const extra = r.fine && r.fine !== 'stop' ? ` <span class="avviso">(${r.fine === 'length' ? 'troncata: troppo lunga' : esc(r.fine)})</span>` : '';
  return `<div><div class="nota">${esc(nome)} · ${giud}${extra}</div><div class="risp">${esc(r.testo || '(risposta vuota)')}</div></div>`;
}
function grafico(pt) {
  const W = 600, H = 150, xs = pt.map(p => p[0]), ys = pt.map(p => p[1]);
  const x0 = Math.min(...xs), x1 = Math.max(...xs) || 1, y0 = Math.min(...ys), y1 = Math.max(...ys);
  const X = x => 30 + (x - x0) / ((x1 - x0) || 1) * (W - 40), Y = y => 10 + (1 - (y - y0) / ((y1 - y0) || 1)) * (H - 30);
  const d = pt.map((p, i) => (i ? 'L' : 'M') + X(p[0]).toFixed(1) + ' ' + Y(p[1]).toFixed(1)).join(' ');
  return `<svg class="grafico" viewBox="0 0 ${W} ${H}" preserveAspectRatio="none"><path d="${d}" fill="none" stroke="#9B7BFF" stroke-width="2"/>
    <text x="4" y="16" fill="#aaa" font-size="11">${y1.toFixed(2)}</text><text x="4" y="${H - 18}" fill="#aaa" font-size="11">${y0.toFixed(2)}</text></svg>`;
}

// ---------- scheda Backup ----------
function sBackup() {
  const p = prog(), b = S.backup;
  return cartaProgresso() + `<div class="carta"><h2>Backup su Hugging Face</h2>
    <p class="nota">Carica nel tuo archivio privato (Kokkob/surrexi-macchine, cartella mira-addestramento/pc-andrei) gli adattatori, gli esami, i dati e i registri della macchina. Poi rilegge l'elenco da Hugging Face e confronta ogni file per impronta: è «verificato» solo se sono tutti uguali.</p>
    <table><tr><td>Ultimo backup verificato</td><td>${b.quando && new Date(b.quando).getFullYear() > 2000 ? ora(b.quando) : 'mai'}</td></tr>
    <tr><td>Dove</td><td>${b.dove ? `<a href="https://huggingface.co/datasets/Kokkob/surrexi-macchine/tree/main/${esc(b.dove)}" target="_blank">${esc(b.dove)}</a>` : '—'}</td></tr>
    <tr><td>Lavoro non ancora salvato</td><td>${b.da_salvare ? '<span class="davotare">sì</span>' : 'no'}</td></tr></table>
    <div class="riga" style="margin-top:12px"><button class="b" id="salva" ${S.macchina && S.vivo && S.vivo.raggiunta && !(p && p.attivo) ? '' : 'disabled'}>Salva su Hugging Face adesso</button></div>
    <label style="margin-top:14px"><input type="checkbox" id="spegniSola" ${S.spegni_da_sola ? 'checked' : ''}> Dopo un backup verificato, se non c'è altro lavoro da salvare, spegni la macchina da sola</label></div>`;
}

// ---------- scheda Impostazioni ----------
function sImpostazioni() {
  return `<div class="carta"><h2>Chiavi</h2><p class="nota">Le scrivi una volta sola qui, mai in chat. Il programma le tiene cifrate su questo PC (cifratura di Windows legata al tuo utente) e non te le rimostra.</p>
    <label>Chiave API di Thunder ${S.chiavi.thunder ? '<span class="giusta">✓ salvata</span>' : ''}</label>
    <div class="riga"><input type="password" id="kThunder" placeholder="${S.chiavi.thunder ? 'già salvata: scrivi solo per cambiarla' : 'incolla la chiave'}"> <a href="https://console.thundercompute.com/settings/tokens" target="_blank">Crea la chiave su Thunder</a></div>
    <label>Token di Hugging Face (tipo «Write») ${S.chiavi.hf ? '<span class="giusta">✓ salvato</span>' : ''}</label>
    <div class="riga"><input type="password" id="kHF" placeholder="${S.chiavi.hf ? 'già salvato: scrivi solo per cambiarlo' : 'hf_…'}"> <a href="https://huggingface.co/settings/tokens/new?tokenType=write" target="_blank">Crea il token su Hugging Face</a></div>
    <div class="riga" style="margin-top:12px"><button class="b" id="salvaChiavi">Salva le chiavi</button></div></div>
    <div class="carta"><h2>Credito Thunder</h2><p class="nota">Thunder non fa leggere il credito ai programmi. Scrivi quello che vedi nella <a href="https://console.thundercompute.com/settings/billing" target="_blank">pagina Fatturazione di Thunder</a>: da lì il programma toglie da solo quello che spendi.</p>
    <div class="riga"><input type="number" id="credito" step="0.01" min="0" placeholder="es. 25,00" style="min-width:140px"> <span>$</span> <button class="b vuoto" id="salvaCredito">Salva</button></div>
    ${S.credito_quando ? `<p class="nota">Ultimo valore: ${soldi(S.credito)} scritto il ${ora(S.credito_quando)}.</p>` : ''}</div>
    <div class="carta"><h2>Programma</h2><p class="nota">Chiudere il programma non spegne la macchina e non ferma l'addestramento. Riaprendolo, ritrova tutto.</p><button class="b vuoto" id="chiudi">Chiudi il programma</button></div>`;
}

// ---------- disegno e azioni ----------
function vai(s) { scheda = s; document.querySelectorAll('#schede button').forEach(b => b.classList.toggle('attiva', b.dataset.s === s));
  document.querySelectorAll('main section').forEach(x => x.hidden = x.id !== 's-' + s);
  if (s === 'macchina' && !offerte && S && !S.macchina) caricaOfferte();
  if (s === 'addestra') caricaStima();
  disegna(); }

let sospendi = false;
function disegna() {
  if (!S) return;
  numerini();
  if (sospendi) return;
  const el = $('#s-' + scheda);
  if (document.activeElement && el.contains(document.activeElement) && document.activeElement.tagName === 'INPUT') return; // non cancello quello che stai scrivendo
  const y = window.scrollY;
  el.innerHTML = { macchina: sMacchina, file: sFile, addestra: sAddestra, andata: sAndata, backup: sBackup, impostazioni: sImpostazioni }[scheda]();
  collega(el);
  window.scrollTo(0, y);
}

async function caricaOfferte() {
  if (caricaOfferte.inCorso) return;
  caricaOfferte.inCorso = true; errOfferte = '';
  try { offerte = await api('/api/offerte'); } catch (e) { offerte = null; errOfferte = e.message; }
  caricaOfferte.inCorso = false;
  disegna();
}

function collega(el) {
  el.querySelectorAll('[data-vai]').forEach(x => x.onclick = e => { e.preventDefault(); vai(x.dataset.vai); });
  const on = (q, f) => { const x = el.querySelector(q); if (x) x.onclick = f; };
  on('#ricOff', () => { offerte = null; disegna(); caricaOfferte(); });
  el.querySelectorAll('[data-accendi]').forEach(b => b.onclick = async () => {
    const o = offerte.find(x => x.chiave === b.dataset.accendi);
    if (!await conferma('Accendere la macchina?', `${esc(o.nome)}${o.schede > 1 ? ` (${o.schede} schede)` : ''} a <b>${soldi(o.prezzo_ora)} l'ora</b>, si paga a minuti finché non la spegni.<br>Poi si prepara da sola (30-45 minuti, circa ${soldi(o.prezzo_ora * 0.7)}).`, 'Accendi')) return;
    await prova(() => api('/api/accendi', { chiave: o.chiave }), 'Macchina accesa: si sta avviando');
  });
  on('#prepara', () => prova(() => api('/api/prepara', {}), 'Preparazione avviata'));
  on('#ferma', async () => { if (await conferma('Fermare il lavoro?', 'Il lavoro in corso si interrompe. Quello che è già salvato sulla macchina resta.', 'Ferma', true)) prova(() => api('/api/ferma', { conferma: true }), 'Fermato'); });
  on('#spegni', async () => {
    const m = S.macchina;
    if (!await conferma('Spegnere la macchina?', `Su Thunder spegnere vuol dire <b>cancellare</b> la macchina e il suo disco. Finora è costata ${soldi(m.spesa)}.`, 'Spegni e cancella', true)) return;
    try { const r = await api('/api/spegni', { conferma: true }); avviso(`Macchina spenta. Spesa: ${soldi(r.spesa)}`); offerte = null; await aggiorna(); }
    catch (e) {
      if (/non ancora salvato/.test(e.message) && await conferma('Lavoro non salvato', 'C\'è lavoro che non è ancora su Hugging Face. Se spegni adesso <b>lo perdi</b>. Vuoi davvero spegnere lo stesso?', 'Spegni e perdi il lavoro', true)) {
        await prova(() => api('/api/spegni', { conferma: true, senza_backup: true }), 'Macchina spenta');
      } else avviso(e.message, true);
    }
  });
  // file
  const zona = el.querySelector('#zona'), sc = el.querySelector('#scegli');
  if (zona) {
    zona.onclick = () => sc.click();
    sc.onchange = () => { caricaFile([...sc.files]); sc.value = ''; };
    zona.ondragover = e => { e.preventDefault(); zona.classList.add('sopra'); };
    zona.ondragleave = () => zona.classList.remove('sopra');
    zona.ondrop = e => { e.preventDefault(); zona.classList.remove('sopra'); caricaFile([...e.dataTransfer.files]); };
  }
  el.querySelectorAll('[data-az]').forEach(b => b.onclick = () => prova(() => api('/api/file', { id: b.dataset.id, azione: b.dataset.az })).then(() => { stima = null; caricaStima(); }));
  el.querySelectorAll('[data-elimina]').forEach(b => b.onclick = async () => {
    if (await conferma('Eliminare il file?', `«${esc(b.dataset.nome)}» verrà cancellato da questo PC. Non si può annullare.`, 'Elimina', true))
      prova(() => api('/api/file', { id: b.dataset.elimina, azione: 'elimina' }), 'File eliminato');
  });
  el.querySelectorAll('[data-leggi]').forEach(b => b.onclick = async () => {
    const f = S.file.find(x => x.id === b.dataset.leggi);
    await dialogo(`<h2>Controllo</h2>${htmlRapporto(f.nome, f.rapporto, f.tipo)}`, [{ t: 'Chiudi' }]);
  });
  // addestra
  el.querySelectorAll('[data-part]').forEach(b => b.onclick = () => { partenza = b.dataset.part; disegna(); });
  el.querySelectorAll('[data-schede]').forEach(b => b.onclick = () => { schedeScelte = +b.dataset.schede; stima = null; disegna(); caricaStima(); });
  el.querySelectorAll('[data-giri]').forEach(b => b.onclick = () => { giri = +b.dataset.giri; stima = null; disegna(); caricaStima(); });
  on('#addestra', async () => {
    await caricaStima();
    if (!stima) return;
    if (!await conferma('Addestrare adesso?', `${stima.esempi} esempi, ${giri} ${giri === 1 ? 'giro' : 'giri'}${stima.schede > 1 ? `, ${stima.schede} schede` : ''}, partenza: ${nomePart(partenza)}.<br>Durata stimata: circa ${durata(stima.minuti)} · costo stimato ${soldi(stima.costo)}.<br>${(stima.avvisi || []).map(esc).join('<br>')}<br>Se Mira peggiora all'esame, l'adattatore nuovo non diventa quello di partenza.`, 'Addestra')) return;
    await prova(() => api('/api/addestra', { giri, partenza, schede: schedeScelte || schedeMacchina() }), 'Addestramento partito');
  });
  on('#soloEsame', async () => {
    const a = $('#adEsame').value;
    if (!await conferma('Fare solo l\'esame?', 'Mira risponde alle domande dei tuoi file d\'esame così com\'è adesso: niente addestramento, l\'adattatore non si tocca.', 'Fai l\'esame')) return;
    await prova(() => api('/api/esame', { adattatore: a }), 'Esame partito');
  });
  // com'è andata
  el.querySelectorAll('[data-val]').forEach(b => { if (b.id === 'promuovi') return; b.onclick = () => apriVal(b.dataset.val); });
  on('#promuovi', async () => { if (await conferma('Usarlo come partenza?', 'I prossimi addestramenti «da ultimo promosso» partiranno da questo adattatore.', 'Sì')) { await prova(() => api('/api/promuovi', { val: datiVal.valutazione.id }), 'Fatto'); apriVal(datiVal.valutazione.id); } });
  el.querySelectorAll('[data-voto]').forEach(b => b.onclick = async () => {
    const k = b.dataset.dom + '|' + b.dataset.lato, giusta = b.dataset.voto === '1';
    const gia = datiVal.voti[k];
    try { await api('/api/voto', { val: b.dataset.v, dom: b.dataset.dom, lato: b.dataset.lato, giusta: gia === giusta ? null : giusta }); await apriVal(b.dataset.v); } catch (e) { avviso(e.message, true); }
  });
  // backup
  on('#salva', () => prova(() => api('/api/salva', {}), 'Salvataggio partito'));
  const sp = el.querySelector('#spegniSola'); if (sp) sp.onchange = () => prova(() => api('/api/chiavi', { spegni_da_sola: sp.checked }), 'Salvato');
  // impostazioni
  on('#salvaChiavi', () => prova(() => api('/api/chiavi', { thunder: $('#kThunder').value, hf: $('#kHF').value }), 'Chiavi salvate e cifrate').then(() => { offerte = null; }));
  on('#salvaCredito', () => { const v = parseFloat(String($('#credito').value).replace(',', '.')); if (isNaN(v)) return avviso('Scrivi un numero', true); prova(() => api('/api/chiavi', { credito: v }), 'Credito salvato'); });
  on('#chiudi', async () => { if (await conferma('Chiudere il programma?', 'La macchina resta accesa e il lavoro continua. Riaprendo il programma ritrovi tutto.', 'Chiudi')) { await api('/api/chiudi', {}); document.body.innerHTML = '<main><h2 style="color:#E9CF93">Programma chiuso. Puoi chiudere questa pagina.</h2></main>'; } });
}

async function apriVal(id) {
  try { datiVal = await api('/api/valutazione?id=' + encodeURIComponent(id)); disegna(); } catch (e) { avviso(e.message, true); }
}

document.querySelectorAll('#schede button').forEach(b => b.onclick = () => vai(b.dataset.s));
aggiorna().then(() => vai(S && S.chiavi && !S.chiavi.thunder ? 'impostazioni' : 'macchina'));
setInterval(aggiorna, 5000);
