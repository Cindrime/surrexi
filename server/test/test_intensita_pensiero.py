import sys, unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "pubblico" / "pod"))
from surrexi2_proxy_vision import prepara, PENSIERO, TOKEN_TOTALI


def domanda(**extra):
    return {"personalita": "surrexi2", "stream": True, "max_tokens": 1500,
            "messages": [{"role": "user", "content": "Quanto fa 17 per 23?"}], **extra}


class IntensitaPensieroTest(unittest.TestCase):
    def test_senza_livello_ragionamento_spento(self):
        p = prepara(domanda())
        self.assertEqual(p["chat_template_kwargs"], {"enable_thinking": False})
        self.assertNotIn("thinking_budget_tokens", p)
        self.assertEqual(p["max_tokens"], 1500)

    def test_livello_sconosciuto_ignorato(self):
        p = prepara(domanda(intensita="estremo"))
        self.assertEqual(p["chat_template_kwargs"], {"enable_thinking": False})

    def test_ogni_livello_cambia_sforzo_e_budget(self):
        budget_precedente = 0
        for nome in ("basso", "medio", "alto", "max"):
            with self.subTest(livello=nome):
                p = prepara(domanda(intensita=nome))
                sforzo, budget, guida = PENSIERO[nome]
                self.assertEqual(p["chat_template_kwargs"], {"reasoning_effort": sforzo})
                self.assertEqual(p["thinking_budget_tokens"], budget)
                self.assertGreater(budget, budget_precedente)
                budget_precedente = budget
                self.assertIn(guida, p["messages"][0]["content"])
                self.assertEqual(p["max_tokens"], min(TOKEN_TOTALI, 1500 + budget))
                self.assertLessEqual(p["max_tokens"], TOKEN_TOTALI)

    def test_solo_in_streaming(self):
        p = prepara(domanda(intensita="max", stream=False))
        self.assertEqual(p["chat_template_kwargs"], {"enable_thinking": False})
        self.assertNotIn("thinking_budget_tokens", p)


if __name__ == "__main__":
    unittest.main()
