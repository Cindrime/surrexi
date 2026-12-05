import base64, io, sys, unittest
from pathlib import Path
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"pubblico"/"pod"))
from surrexi2_proxy import prepara
from surrexi2_proxy_vision import prepara as prepara_vision

class VisionTest(unittest.TestCase):
    def body(self,url):
        return {"personalita":"surrexi2","messages":[{"role":"user","content":[
            {"type":"text","text":"Cosa vedi?"},
            {"type":"image_url","image_url":{"url":url}}]}]}
    def test_jpeg_and_no_remote(self):
        for url in ("https://example.org/a.jpg","file:///tmp/a","data:image/png;base64,AAAA"):
            with self.assertRaises(ValueError):
                prepara(self.body(url))
        b=io.BytesIO()
        Image.new("RGB",(150,80),"blue").save(b,format="JPEG")
        url="data:image/jpeg;base64,"+base64.b64encode(b.getvalue()).decode()
        self.assertEqual(prepara(self.body(url))["messages"][-1]["content"][1]["image_url"]["url"],url)
    def test_istruzioni_foto_solo_con_allegato_validato(self):
        image = io.BytesIO()
        Image.new("RGB", (4, 4)).save(image, format="JPEG")
        url = "data:image/jpeg;base64," + base64.b64encode(image.getvalue()).decode()
        for gateway in (prepara, prepara_vision):
            with self.subTest(gateway=gateway.__module__):
                foto = self.body(url)
                self.assertIn("foto", gateway(foto)["messages"][0]["content"])
                testo = "Ciao, mi presento."
                foto["messages"][-1]["content"] = testo
                messaggi = gateway(foto)["messages"]
                self.assertNotIn("foto", messaggi[0]["content"])
                self.assertEqual(messaggi[-1], {"role": "user", "content": testo})

    def test_una_frase_dal_selettore(self):
        scelta = "Rispondi con una sola frase."
        domanda = {"role": "user", "content": "Spiega il ciclo dell’acqua."}
        for gateway in (prepara, prepara_vision):
            for stile in (scelta, scelta + " Usa un tono formale."):
                with self.subTest(gateway=gateway.__module__, stile=stile):
                    dati = {"personalita": "surrexi2", "stream": True, "max_tokens": 120,
                            "messages": [{"role": "system", "content": stile}, domanda]}
                    payload = gateway(dati)
                    self.assertIn(scelta, payload["messages"][0]["content"])
                    self.assertNotIn("Usa un tono formale.", payload["messages"][0]["content"])
                    self.assertEqual(payload["messages"][-1], domanda)
                    self.assertEqual(payload["max_tokens"], 120)
                    self.assertTrue(payload["stream"])
            neutro = gateway({"personalita": "surrexi2", "max_tokens": 120, "messages": [
                {"role": "user", "content": scelta}, {"role": "assistant", "content": "Va bene."}, domanda]})
            self.assertNotIn(scelta, neutro["messages"][0]["content"])

    def test_text_trims_old_turns(self):
        result=prepara({"personalita":"surrexi2","messages":[{"role":"user","content":"x"*4400},{"role":"assistant","content":"y"*4400},{"role":"user","content":"z"*4400}]})
        self.assertEqual(len(result["messages"]),2)
        self.assertEqual(result["messages"][-1]["content"],"z"*4400)
