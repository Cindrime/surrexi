import test from 'node:test';
import assert from 'node:assert/strict';
import {verificaCopia} from '../archivio-hf.js';

const sha='42b175785241970c238e31d732ced9b03f6add2f';
const env={HF_ARCHIVIO_REPO:'kokkob/surrexi-macchine',HF_ARCHIVIO_TOKEN:'hf_x'};

test('verificaCopia segue il reindirizzamento di HF per le maiuscole del repo', async () => {
  const viste=[];
  globalThis.fetch=async (url,o)=>{
    viste.push([url,o.headers.authorization]);
    if (url.includes('/kokkob/')) return new Response('Temporary Redirect',{status:307,headers:{location:'/api/datasets/Kokkob/surrexi-macchine/commits/'+sha+'?limit=1'}});
    return Response.json([{id:sha,title:'surrexi job abc host p'}]);
  };
  assert.equal(await verificaCopia(env,sha,'abc'),true);
  assert.equal(viste[1][0],'https://huggingface.co/api/datasets/Kokkob/surrexi-macchine/commits/'+sha+'?limit=1');
  assert.equal(viste[1][1],'Bearer hf_x');
  assert.equal(await verificaCopia(env,sha,'altro'),false);
});

test('verificaCopia non segue reindirizzamenti fuori da huggingface.co', async () => {
  globalThis.fetch=async ()=>new Response('',{status:302,headers:{location:'https://evil.example/x'}});
  assert.equal(await verificaCopia(env,sha,'abc'),false);
});
