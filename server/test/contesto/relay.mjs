// Esegue il vero Worker del ramo server #64 con tutti gli accessi esterni intercettati.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
const [workerPath, requestPath] = process.argv.slice(2);
const worker = (await import(pathToFileURL(workerPath))).default;
const caso = process.argv[4];
const raw = readFileSync(requestPath,'utf8');
const searches = [];
let pod;
globalThis.fetch = async (target, options) => {
  const url = new URL(target);
  if (url.pathname === '/v1/surrexi2/completions') {
    pod = JSON.parse(options.body);
    return Response.json({}, {headers:{'x-surrexi-personalita':'surrexi2'}});
  }
  searches.push([url.href,options?.body || '']);
  if (caso && url.host !== 'it.wikipedia.org') {
    assert.ok(['api.tavily.com','api.exa.ai'].includes(url.host));
    return Response.json({results:[]});
  }
  assert.equal(url.host,'it.wikipedia.org');
  return Response.json({query:{pages:[{title:'Treni',fullurl:'https://example.test/treni',extract:'Fonte sintetica di prova'}]}});
};
const request = new Request('https://worker.test/api/surrexi/chat-qwen4',{
  method:'POST',headers:{'x-surrexi-admin':'test'},body:raw,
});
const result = await worker.fetch(request,{VERIFICA:{chiave:async()=>({admin:true})},SURREXI2_TOKEN:'test', ...(caso ? {TAVILY_API_KEY:'test',EXA_API_KEY:'test',CHAT_POD:{attuale:async()=>({id:'test',token:'test'})}} : {})});
assert.equal(result.status,200);
if (caso === 'quercia') {
  assert.equal(searches.length,3);
  for (const [url,body] of searches) {
    const query = body ? JSON.parse(body).query : new URL(url).searchParams.get('gsrsearch');
    assert.equal(query,'attività per mio zio');
    assert.doesNotMatch(url+body,/Forest|Quercia|ZQ-2|Andrei|Cedro|voci_personali/i);
  }
} else if (caso) {
  assert.equal(searches.length,0);
} else {
assert.equal(searches.length,1);
assert.equal(new URL(searches[0][0]).searchParams.get('gsrsearch'),'i treni per Firenze');
assert.doesNotMatch(JSON.stringify(searches),/siamo|450|latticini|citazioni|Dati storici/i);
assert.match(pod.ricercaServer,/Fonte sintetica/);
}
process.stdout.write(JSON.stringify(pod));
