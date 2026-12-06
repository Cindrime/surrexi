"""Verifica end-to-end dei payload di Mira prodotti dai test di accettazione.

Nel core: MIRA_TEST_PAYLOAD=/tmp/mira dart test test/memoria_mira_accettazione_test.dart
Poi dalla radice: python server/test/contesto/verifica_mira.py /tmp/mira

Ogni payload passa dal Worker (server/surrexi/index.js, ricerca Tavily/Exa
simulata) e dal gateway surrexi2_proxy_vision.py fino a un modello finto in
HTTP locale. Nessuna rete esterna, nessun pod reale.
"""
import asyncio
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from verifica import IngressoModello, carica  # noqa: E402
from http.server import HTTPServer  # noqa: E402
from threading import Thread  # noqa: E402
from unittest.mock import patch  # noqa: E402
import os  # noqa: E402
from starlette.requests import Request  # noqa: E402

ATTESI = {
    'presentazione_neri': ('Mi chiamo neri', 'Lavoro come cuoco'),
    'presentazione_Ottavia': ('Mi chiamo Ottavia', 'Lavoro come restauratrice'),
    'presentazione_Jean-Luc': ('Mi chiamo Jean-Luc', 'Lavoro come idraulico'),
    'presentazione_Zaira': ('Mi chiamo Zaira', 'Lavoro come veterinaria'),
    'quercia': ('Quercia', 'ZQ-2', 'Cedro', 'Gio', 'in 5'),
}


async def al_modello(gateway, dati):
    raw = json.dumps(dati).encode()

    async def receive():
        return {'type': 'http.request', 'body': raw, 'more_body': False}

    server = HTTPServer(('127.0.0.1', 0), IngressoModello)
    server.ricevuti = []
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        url = f'http://127.0.0.1:{server.server_port}/v1/chat/completions'
        with patch.object(gateway, 'UPSTREAM', url), patch.dict(os.environ, SURREXI2_TOKEN='test', SURREXI2_VISION_URL=url):
            risposta = await gateway.chat_surrexi2(Request({'type': 'http'}, receive), 'test')
            assert risposta.status_code == 200, risposta.status_code
            if hasattr(risposta, 'body_iterator'):
                [_ async for _ in risposta.body_iterator]
    finally:
        server.shutdown()
    return server.ricevuti[-1]


def main(cartella):
    gateway = carica(HERE.parents[1] / 'pubblico/pod/surrexi2_proxy_vision.py')
    worker = HERE.parents[1] / 'surrexi/index.js'
    for nome, attesi in ATTESI.items():
        file = Path(cartella) / f'{nome}.json'
        # caso 'mira': il relay accetta solo Tavily/Exa e conta le ricerche.
        dati = json.loads(subprocess.check_output(['node', HERE / 'relay.mjs', worker, file, 'mira']))
        payload = asyncio.run(al_modello(gateway, dati))
        system, nota, ricevuta, *resto = payload['messages']
        assert system['role'] == 'system' and 'Sei Mira' in system['content']
        assert 'foto' not in system['content'], 'riferimento a foto in un messaggio di solo testo'
        assert nota['role'] == 'user' and nota['content'].startswith('Dati storici')
        assert ricevuta == {'role': 'assistant', 'content': 'Contesto ricevuto.'}
        for dato in attesi:
            assert dato in nota['content'], (nome, dato)
        assert resto[-1] == json.loads(file.read_text())['messages'][-1]
        assert all(dato not in system['content'] for dato in attesi)
        print(f'{nome}: Worker -> gateway -> modello, {len(payload["messages"])} messaggi, dati presenti nella nota.')


if __name__ == '__main__':
    main(sys.argv[1])
