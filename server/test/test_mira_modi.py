"""Ripasso e interprete di Mira (6/12/2026): campi validati e istruzioni sul pod."""
import importlib.util, unittest
from pathlib import Path

P = Path(__file__).resolve().parents[1] / "pubblico/pod/surrexi2_proxy_vision.py"
spec = importlib.util.spec_from_file_location("gv", P); gv = importlib.util.module_from_spec(spec); spec.loader.exec_module(gv)


def corpo(**extra):
    return {"personalita": "surrexi2", "messages": [
        {"role": "system", "content": "Rispondi con una sola frase."},
        {"role": "user", "content": "Buongiorno, dov'è la stazione?"}], "ricercaServer": "fonti", **extra}


class ModiMira(unittest.TestCase):
    def test_interprete_lingua_latina(self):
        p = gv.prepara(corpo(interprete={"lingua": "en"}))
        sistema = p["messages"][0]["content"]
        self.assertIn("interprete professionista tra italiano e inglese", sistema)
        self.assertEqual(p["messages"][1:], [{"role": "user", "content": "Traduci in inglese:\nBuongiorno, dov'è la stazione?"}])
        self.assertEqual(p["temperature"], 0.2)
        self.assertNotIn("sola frase", sistema)
        self.assertNotIn("ricerca web", sistema)
        self.assertTrue(p["_latino"])

    def test_interprete_lingua_non_latina_spegne_il_filtro(self):
        p = gv.prepara(corpo(interprete={"lingua": "ja"}))
        self.assertFalse(p["_latino"])
        self.assertNotIn("alfabeto latino", p["messages"][0]["content"])

    def test_interprete_verso(self):
        def destinazione(testo, lingua, verso=None):
            d = {"lingua": lingua, **({"verso": verso} if verso else {})}
            p = gv.prepara({"personalita": "surrexi2", "messages": [
                {"role": "user", "content": "frase vecchia"}, {"role": "assistant", "content": "old"},
                {"role": "user", "content": testo}], "interprete": d})
            self.assertEqual(len(p["messages"]), 2)  # la cronologia non serve
            return p["messages"][1]["content"].split(":")[0]
        self.assertEqual(destinazione("Che ore sono?", "fr"), "Traduci in francese")
        self.assertEqual(destinazione("Where is the station, please?", "en"), "Traduci in italiano")
        self.assertEqual(destinazione("Большое спасибо", "ru"), "Traduci in italiano")
        self.assertEqual(destinazione("Ciao", "ro"), "Traduci in rumeno")
        self.assertEqual(destinazione("Ciao", "en", "italiano"), "Traduci in italiano")
        self.assertEqual(destinazione("Dove posso comprare un biglietto?", "zh"), "Traduci in cinese")
        p = gv.prepara({"personalita": "surrexi2", "messages": [{"role": "user", "content": "Grazie"}], "interprete": {"lingua": "zh", "verso": "straniero"}})
        self.assertIn("mai in pinyin", p["messages"][0]["content"])

    def test_ripasso(self):
        p = gv.prepara(corpo(ripasso={"nome": "storia.pdf", "testo": "La battaglia di Waterloo fu nel 1815."}))
        sistema = p["messages"][0]["content"]
        self.assertIn("modalità ripasso", sistema)
        self.assertIn("Waterloo fu nel 1815", sistema)
        self.assertIn("UNA sola domanda", sistema)
        self.assertNotIn("sola frase", sistema)

    def test_campi_non_validi(self):
        for extra in ({"interprete": {"lingua": "xx"}}, {"interprete": "en"}, {"interprete": {"lingua": "en", "verso": "su"}},
                      {"ripasso": {"nome": "a", "testo": ""}}, {"ripasso": {"nome": "a", "testo": "x" * 9001}},
                      {"ripasso": {"nome": "a", "testo": "b"}, "interprete": {"lingua": "en"}}):
            with self.assertRaises(ValueError):
                gv.prepara(corpo(**extra))

    def test_senza_modo_resta_come_prima(self):
        p = gv.prepara(corpo())
        self.assertIn("sola frase", p["messages"][0]["content"])
        self.assertIn("fonti", p["messages"][0]["content"])


if __name__ == "__main__":
    unittest.main()


class RottaMira(unittest.TestCase):
    def test_il_campo_interno_non_arriva_al_modello(self):
        import io, json, os
        from unittest import mock
        from fastapi import FastAPI
        from fastapi.testclient import TestClient
        inviati = []

        class Risposta(io.BytesIO):
            headers = mock.Mock(get_content_type=lambda: "application/json")

        def finto(req, timeout=None):
            inviati.append(json.loads(req.data))
            return Risposta(json.dumps({"choices": [{"message": {"content": "この切符はいくらですか？"}}]}).encode())

        app = FastAPI(); app.include_router(gv.router)
        with mock.patch.dict(os.environ, {"SURREXI2_TOKEN": "t"}), mock.patch.object(gv.urllib.request, "urlopen", finto):
            r = TestClient(app).post("/v1/surrexi2/completions", headers={"x-surrexi2-token": "t"},
                                     json={"personalita": "surrexi2", "messages": [{"role": "user", "content": "Quanto costa?"}], "interprete": {"lingua": "ja"}})
        self.assertEqual(r.status_code, 200)
        self.assertNotIn("_latino", inviati[0])
        # giapponese: il filtro degli alfabeti non latini resta spento
        self.assertEqual(r.json()["choices"][0]["message"]["content"], "この切符はいくらですか？")
