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

    def test_prompt_video_manda_la_foto_e_usa_le_istruzioni_video(self):
        visto = {}

        class Risposta:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return json.dumps({"choices": [{"message": {"content": "A cat walks slowly across a sunny rooftop, "
                                                                          "its tail swaying as the camera follows."}}]}).encode()

        def apri(r, timeout=None):
            visto["corpo"] = json.loads(r.data)
            return Risposta()
        with mock.patch.object(gw.urllib.request, "urlopen", apri):
            p = gw._prompt_video("fai muovere il gatto", "iVBORw0KGgo=")
        self.assertTrue(p.startswith("A cat walks"))
        msg = visto["corpo"]["messages"]
        self.assertIn("LTX", msg[0]["content"])
        self.assertTrue(msg[1]["content"][1]["image_url"]["url"].startswith("data:image/png;base64,"))

    def test_prompt_video_senza_qwen_usa_il_testo(self):
        with mock.patch.object(gw, "UPSTREAM", "http://127.0.0.1:9/v1/chat/completions"):
            self.assertEqual(gw._prompt_video("un faro di notte"), "un faro di notte")

    def test_premi_allusive_passano_trasparente_e_immagine_di_partenza(self):
        visti = []

        class Risposta:
            status = 200
            headers = {"x-mira-ms": "900", "x-mira-seme": "3"}
            def __enter__(self): return self
            def __exit__(self, *a): pass
            def read(self): return b"\x89PNGfinta"

        def apri(r, timeout=0):
            visti.append(json.loads(r.data))
            return Risposta()

        base = "A" * 40000  # più di 16 KB: ammesso solo con «base»
        with mock.patch.object(gw.urllib.request, "urlopen", apri):
            r = chiama({"prompt": "a cup", "riscrivi": False, "trasparente": True, "base": base, "forza": 5})
        self.assertEqual(r.status_code, 200)
        self.assertEqual(visti[0]["trasparente"], True)
        self.assertEqual(visti[0]["base"], base)
        self.assertEqual(visti[0]["forza"], 0.95)
        self.assertEqual(chiama({"prompt": "x" * 20000, "riscrivi": False}).status_code, 413)


if __name__ == "__main__":
    unittest.main()
