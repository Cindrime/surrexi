import importlib.util, json, sys, unittest
from pathlib import Path

P = Path(__file__).resolve().parents[1] / "pubblico/pod/surrexi2_proxy_vision.py"
spec = importlib.util.spec_from_file_location("gv", P); gv = importlib.util.module_from_spec(spec); spec.loader.exec_module(gv)


class SoloLatino(unittest.TestCase):
    def test_toglie_caratteri_non_latini(self):
        self.assertEqual(gv.solo_latino("Il clima è mite 温和 in primavera。"), "Il clima è mite in primavera. ")  # lo spazio serve se lo streaming continua
        self.assertEqual(gv.solo_latino("Ciao привет, come stai？"), "Ciao, come stai? ")
        self.assertEqual(gv.solo_latino("Testo normale, π e 😀 restano."), "Testo normale, π e 😀 restano.")
        self.assertEqual(gv.solo_latino("    codice  indentato"), "    codice  indentato")

    def test_vale_solo_se_chi_scrive_usa_l_alfabeto_latino(self):
        self.assertTrue(gv.scrittura_latina([{"role": "user", "content": "Dimmi qualcosa su Roma"}]))
        self.assertFalse(gv.scrittura_latina([{"role": "user", "content": "Come si dice 你好?"}]))
        p = gv.prepara({"personalita": "surrexi2", "messages": [{"role": "user", "content": "ciao"}]})
        self.assertIn("alfabeto latino", p["messages"][0]["content"])
        p = gv.prepara({"personalita": "surrexi2", "messages": [{"role": "user", "content": "Traduci 谢谢"}]})
        self.assertNotIn("alfabeto latino", p["messages"][0]["content"])

    def test_streaming(self):
        riga = b'data: {"choices":[{"delta":{"content":"bello \xe7\xbe\x8e\xe4\xb8\xbd"}}]}\n'
        fuori = json.loads(gv._pulisci_evento(riga)[5:])
        self.assertEqual(fuori["choices"][0]["delta"]["content"], "bello ")
        self.assertEqual(gv._pulisci_evento(b"data: [DONE]\n"), b"data: [DONE]\n")
        self.assertEqual(gv._pulisci_evento(b": ping\n"), b": ping\n")


if __name__ == "__main__":
    unittest.main()
