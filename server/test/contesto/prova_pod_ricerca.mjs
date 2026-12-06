// Prova sul pod (rete reale): esegue il vero Worker di server/surrexi con il
// gateway Mira raggiungibile su POD_URL (es. http://127.0.0.1:8097) e misura
// i tempi. Uso: SURREXI2_TOKEN=… POD_URL=… node prova_pod_ricerca.mjs worker.js "domanda" [...]
import {pathToFileURL} from 'node:url';
const [workerPath, ...domande] = process.argv.slice(2);
const worker = (await import(pathToFileURL(workerPath))).default;
const vero = globalThis.fetch;
const tempi = [];
globalThis.fetch = async (target, opt) => {
  const url = new URL(target instanceof Request ? target.url : target);
  const t0 = Date.now();
  if (url.pathname === '/v1/surrexi2/completions') {
    const corpo = JSON.parse(opt.body);
    const r = await vero(process.env.POD_URL + url.pathname, {...opt, redirect:'manual'});
    const etichetta = corpo.decisioneRicerca ? 'decisione' : 'risposta';
    if (corpo.decisioneRicerca) {
      const testo = await r.clone().text();
      tempi.push([etichetta, Date.now()-t0, testo.slice(0,300)]);
    } else tempi.push([etichetta+' (intestazioni)', Date.now()-t0]);
    return r;
  }
  const r = await vero(target, opt);
  tempi.push([url.host+url.pathname.slice(0,40), Date.now()-t0, r.status]);
  return r;
};
const env = {VERIFICA:{chiave:async()=>({admin:true})}, CHAT_POD:{attuale:async()=>({id:'podprova',token:process.env.SURREXI2_TOKEN})},
  TAVILY_API_KEY:process.env.TAVILY_API_KEY, EXA_API_KEY:process.env.EXA_API_KEY};
for (const d of domande) {
  tempi.length = 0;
  const t0 = Date.now();
  const r = await worker.fetch(new Request('https://x.test/api/surrexi/chat-qwen4', {method:'POST',
    headers:{'x-surrexi-admin':'a','x-surrexi-fonti':'1'},
    body:JSON.stringify({personalita:'surrexi2',stream:true,max_tokens:220,messages:[{role:'user',content:d}]})}), env);
  let primo = null, testo = '', fonti = null;
  const lettore = r.body.getReader(); const dec = new TextDecoder(); let buf = '';
  for (;;) {
    const {done, value} = await lettore.read(); if (done) break;
    buf += dec.decode(value, {stream:true});
    let i; while ((i = buf.indexOf('\n\n')) >= 0) {
      const ev = buf.slice(0, i).replace(/^data: ?/, ''); buf = buf.slice(i+2);
      if (ev === '[DONE]') continue;
      try { const j = JSON.parse(ev); if (j.fonti) fonti = j.fonti;
        const c = j.choices?.[0]?.delta?.content; if (c) { primo ??= Date.now()-t0; testo += c; } } catch {}
    }
  }
  console.log(JSON.stringify({domanda:d, stato:r.status, primaParolaMs:primo, totaleMs:Date.now()-t0, fonti, passi:tempi, risposta:testo.slice(0,400)}, null, 1));
}
