// Il dominio precedente serve ancora i client installati e lo stesso archivio.
const origine = 'aehtra.giveme1m.it';
const intestazioni = ['admin', 'sessione', 'utente', 'dispositivo', 'ricerca', 'nome'];



function domandaWeb(t) {
  const q = t.replace(/\s+/g,' ').trim();
  if (q.length < 8 || q.length > 220 ||
      /\b(?:password|token segreto|chiave api|codice fiscale|iban)\b|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i.test(q)) return null;
  if (/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\b/i.test(q)) {
    const tema = q.replace(/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)\s*(?:(?:online|sul web|su internet)\b)?[\s:,-]*/i, '').trim();
    return tema.length >= 2 ? tema : null;
  }
  if (/\b(?:enigm\w*|indizi|partit\w*|gioc\w*|pod|feedback|surrexi|allusive|aehtra|tu|tuo|tua|grazie|ciao)\b/i.test(q)) return null;
  return /\?\s*$/.test(q) || /^(chi|cosa|che cos|quando|dove|qual|quant|perch|spiegami|parlami di)\b/i.test(q) ? q : null;
}
async function ricercaPubblica(q) {
  const query = q.replace(/^(?:cerca(?:mi)?|trova(?:mi)?|verifica)(?:\s+(?:online|sul web|su internet))?(?:\s+(?:chi|cosa|dove|quando|qual è))?\s*[:,-]?\s*/i,'').trim() || q;
  const url = new URL('https://it.wikipedia.org/w/api.php');
  url.search = new URLSearchParams({action:'query',generator:'search',gsrsearch:query,gsrnamespace:'0',gsrlimit:'3',prop:'extracts|info',exintro:'1',explaintext:'1',exchars:'520',inprop:'url',format:'json',formatversion:'2'});
  const r = await fetch(url,{headers:{'user-agent':'Surrexi/1.0 (ricerca web, surrexi.giveme1m.it)'},signal:AbortSignal.timeout(6000)});
  if (!r.ok) throw Error('Fonte non disponibile');
  const j = await r.json();
  return (j?.query?.pages || []).sort((a,b)=>(a.index||0)-(b.index||0)).map(p=>({titolo:p.title,url:p.fullurl,testo:p.extract}));
}

function fontiPerModello(fonti) {
  return (Array.isArray(fonti) ? fonti : []).slice(0, 3).flatMap(f => {
    try {
      const url = new URL(String(f.url || ''));
      if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.href.length > 420) return [];
      const testo = String(f.testo || '').slice(0, 460);
      if (!testo.trim()) return [];
      return [{ titolo: String(f.titolo || '').slice(0, 100), url: url.href, testo }];
    } catch { return []; }
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);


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
        delete domanda.ricercaServer;  // Mai accettare fonti o istruzioni dal client.
        const ultimo=domanda.messages.at(-1);
        if(request.headers.get('x-surrexi-ricerca')!=='0' && ultimo?.role==='user' &&
            typeof ultimo.content==='string' && ultimo.content.length<=220 &&
            !ultimo.content.includes('Considera questo estratto del file')) {
          try {
            const query=domandaWeb(ultimo.content);
            if(query) {
              const fonti=fontiPerModello(await ricercaPubblica(query));
              domanda.ricercaServer=fonti.length?JSON.stringify(fonti):'Nessuna fonte trovata per questa domanda.';
            }
          } catch {
            if(/\b(?:cerc\w*|trov\w*|verific\w*)\b.{0,80}\b(?:online|sul web|su internet)\b/i.test(ultimo.content))
              domanda.ricercaServer='La ricerca web non è disponibile al momento.';
          }
        }
        const pod = await env.CHAT_POD.attuale();
        if (!pod || !/^[a-z0-9]{1,40}$/.test(pod.id))
          return errore('Il pod selezionato per Surrexi non è pronto.',503);
        const token = pod.legacy ? env.SURREXI2_TOKEN : pod.token;
        if (!token) return errore('Surrexi 2.0 non è configurata sul pod selezionato.',503);
        const porta = pod.legacy ? 8888 : 8000;
        const res=await fetch(`https://${pod.id}-${porta}.proxy.runpod.net/v1/surrexi2/completions`,{
          method:'POST',redirect:'manual',body:JSON.stringify(domanda),
          headers:{'content-type':'application/json','x-surrexi2-token':token},
          signal:AbortSignal.timeout(60000),
        });
        if(res.ok&&res.headers.get('x-surrexi-personalita')!=='surrexi2')return errore('Il pod non ha confermato il modello Qwen4.',503);
        if(!res.ok&&(res.status>=500||res.status<400||res.status===403))return errore('Qwen4 non è ancora raggiungibile sul pod.',503);
        const headers=new Headers({'cache-control':'no-store','content-type':res.headers.get('content-type')||'application/json'});
        if(res.ok)headers.set('x-surrexi-personalita','surrexi2');
        return new Response(res.body,{status:res.status,headers});
      }catch(e){return errore('Connessione tra il server e il pod Qwen4 non riuscita.',503);}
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
