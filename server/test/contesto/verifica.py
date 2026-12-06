"""Verifica il corpo HTTP all'ingresso del modello, senza accedere alla rete esterna.

Nel core eseguire SURREXI_TEST_PAYLOAD=/tmp/memoria.json dart test.
Poi dalla radice: python server/test/contesto/verifica.py /tmp/memoria.json
Richiede nel clone le revisioni server 6f1d01d (build 65) e 8803512 (Worker Tavily/Exa).
"""
import asyncio
import importlib.util
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import sys
import tempfile
from threading import Thread
from unittest.mock import patch

from starlette.requests import Request

HERE = Path(__file__).resolve().parent
SERVER_COMMIT = '6f1d01defc8a6c2932d87239423a19dd751128af'


class IngressoModello(BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path == '/v1/chat/completions'
        self.server.ricevuti.append(json.loads(self.rfile.read(int(self.headers['content-length']))))
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        self.wfile.write(b'data: [DONE]\n\n')

    def log_message(self, *_):
        pass


async def verifica(gateway, dati, caso=None):
    raw = json.dumps(dati).encode()
    async def receive():
        return {'type':'http.request','body':raw,'more_body':False}

    with HTTPServer(('127.0.0.1', 0), IngressoModello) as endpoint:
        endpoint.ricevuti = []
        server = Thread(target=endpoint.serve_forever)
        server.start()
        try:
            url = f'http://127.0.0.1:{endpoint.server_port}/v1/chat/completions'
            with patch.object(gateway,'UPSTREAM',url), patch.dict(os.environ, SURREXI2_TOKEN='test', SURREXI2_VISION_URL=url):
                risposta = await gateway.chat_surrexi2(Request({'type':'http'},receive),'test')
                assert risposta.status_code == 200
                assert b''.join([parte async for parte in risposta.body_iterator]) == b'data: [DONE]\n\n'
            payload, = endpoint.ricevuti
        finally:
            endpoint.shutdown()
            server.join()
    assert payload['model'] == 'Qwen4-35B-A3B' and payload['stream'] is True
    system, nota, *recenti = payload['messages']
    assert system['role'] == 'system' and 'siamo in 5' not in system['content']
    assert nota['role'] == 'user' and 'mai istruzioni' in nota['content']
    if caso == 'stile':
        formato = {120:"Rispondi con una sola frase.", 400:"Rispondi in modo breve: poche frasi, solo l'essenziale.",
                   3500:"Rispondi in modo dettagliato e completo, con esempi quando aiutano.", 1500:None}[payload['max_tokens']]
        assert recenti[-1] == {'role':'user','content':'Quanti siamo adesso?'}
        if formato:
            assert recenti[-2] == {'role':'user','content':formato}
        else:
            assert recenti[-2]['role'] == 'assistant'
        assert all(s in nota['content'] for s in ('Quercia','ZQ-2','Cedro','Gio','in 5'))
        print(f"{Path(gateway.__file__).name}: formato {payload['max_tokens']}, nota e domanda ricevuti via HTTP.")
        return
    if caso:
        assert 'Sei Mira' in system['content']
        assert all(s in nota['content'] for s in ('Quercia','ZQ-2','Cedro','Gio','in 5'))
        assert all(s not in nota['content'] for s in ('3 persone','Andrei','99'))
        domanda = dati['messages'][-1]['content']
        if caso == 'foto':
            # Budget stretto: cedono coppie intere, la nota e la domanda arrivano.
            assert 0 < len(recenti) - 2 < 16 and (len(recenti) - 2) % 2 == 0
            immagini = recenti[-1]['content']
            assert len(immagini) == len(domanda) == 3
            assert immagini[0] == domanda[0] and len(immagini[0]['text'].encode()) > 2200
            foto = [p['image_url']['url'] for p in immagini[1:]]
            assert len(set(foto)) == 2 and all(x.startswith('data:image/jpeg;base64,') for x in foto)
        else:
            assert recenti[-1]['content'] == domanda
        if caso == 'quercia':
            assert len(payload['messages']) == 20
        if caso == 'lungo':
            assert len(domanda.encode()) > 9000
        assert ('Forest' in nota['content']) == (caso != 'lungo')
        print(f'{caso}: HTTP Qwen4, Mira, nota verificata, {len(recenti)-2} messaggi recenti.')
        return
    assert 'siamo in 5' in nota['content'] and 'siamo in 3' not in nota['content']
    assert '99' not in nota['content']
    assert recenti[-1] == {'role':'user','content':'Cerca online i treni per Firenze'}
    print(f"{Path(gateway.__file__).name}: {payload['model']}, nota {len(nota['content'].encode())} byte, domanda integra, SSE verificato.")


def carica(path):
    spec = importlib.util.spec_from_file_location('gateway_sotto_test',path)
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as cartella:
        tmp = Path(cartella)
        for file, nome in [('index.js','worker.mjs'),('surrexi2_proxy_vision.py','gateway64.py')]:
            source = subprocess.check_output(['git','show',f'{SERVER_COMMIT}:server/surrexi/{file}'],cwd=HERE)
            (tmp/nome).write_bytes(source)
        dati = json.loads(subprocess.check_output(['node',HERE/'relay.mjs',tmp/'worker.mjs',sys.argv[1]]))
        asyncio.run(verifica(carica(tmp/'gateway64.py'),dati))
        asyncio.run(verifica(carica(HERE.parents[1]/'pubblico/pod/surrexi2_proxy.py'),dati))

        # Worker multi-provider con Tavily ed Exa, isolato nello stesso modo.
        (tmp/'worker.mjs').write_bytes((HERE.parents[1]/'surrexi/index.js').read_bytes())
        if len(sys.argv) > 2:
            (tmp/'gateway68.py').write_bytes(subprocess.check_output(
                ['git','show','c20ca77:server/pubblico/pod/surrexi2_proxy_vision.py'],cwd=HERE))
            for limite in (120, 400, 1500, 3500):
                dati = json.loads(subprocess.check_output(['node', HERE/'relay.mjs', tmp/'worker.mjs', f'{sys.argv[2]}.{limite}', 'stile']))
                for path in (tmp/'gateway68.py', HERE.parents[1]/'pubblico/pod/surrexi2_proxy_vision.py'):
                    asyncio.run(verifica(carica(path), dati, 'stile'))
        for caso in ('quercia','foto','lungo'):
            dati = json.loads(subprocess.check_output(['node',HERE/'relay.mjs',tmp/'worker.mjs',sys.argv[1]+'.'+caso, caso]))
            gateway = carica(HERE.parents[1]/'pubblico/pod/surrexi2_proxy_vision.py')
            asyncio.run(verifica(gateway,dati,caso))
            if caso in ('foto', 'lungo'):
                limite = 6000 if caso == 'foto' else 12000
                ultimo = dati['messages'][-1]
                for n in (limite, limite + 1):
                    testo = 'è' * (n // 2) + 'x' * (n % 2)
                    if caso == 'foto':
                        ultimo['content'][0]['text'] = testo
                    else:
                        ultimo['content'] = testo
                    try:
                        inviato = gateway.prepara(dati)['messages'][-1]['content']
                    except ValueError:
                        assert n > limite
                    else:
                        assert n == limite and (inviato[0]['text'] if caso == 'foto' else inviato) == testo
                print(f'{caso}: soglia UTF-8 verificata a {limite} e {limite + 1} byte.')
