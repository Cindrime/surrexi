import asyncio, json, os, sys, unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "pubblico" / "pod"))
import surrexi2_proxy_vision as gw


class Richiesta:
    def __init__(self, corpo):
        self._corpo = corpo if isinstance(corpo, bytes) else json.dumps(corpo).encode()

    async def body(self):
        return self._corpo


def chiama(corpo, token="giusto"):
    return asyncio.run(gw.immagine_surrexi2(Richiesta(corpo), token))


@mock.patch.dict(os.environ, {"SURREXI2_TOKEN": "giusto"})
class ImmaginiTest(unittest.TestCase):
    def test_token_sbagliato(self):
        self.assertEqual(chiama({"prompt": "un gatto"}, token="no").status_code, 403)

    def test_prompt_vuoto_o_json_rotto(self):
        self.assertEqual(chiama({"prompt": " "}).status_code, 400)
        self.assertEqual(chiama(b"{rotto").status_code, 400)

    def test_servizio_spento_risponde_503(self):
        with mock.patch.object(gw, "IMMAGINI", "http://127.0.0.1:9"):
            r = chiama({"prompt": "un gatto", "riscrivi": False})
        self.assertEqual(r.status_code, 503)

    def test_lavoro_con_id_non_valido(self):
        self.assertEqual(chiama({"lavoro": "../stato"}).status_code, 400)

    def test_riscrittura_senza_qwen_usa_il_testo(self):
        with mock.patch.object(gw, "UPSTREAM", "http://127.0.0.1:9/v1/chat/completions"):
            self.assertEqual(gw._prompt_inglese("un gatto sul tetto"), "un gatto sul tetto")


if __name__ == "__main__":
    unittest.main()
