"""Backup e ripristino delle macchine su Hugging Face con una libreria simulata.

La libreria finta conserva ogni commit in una cartella locale: si verifica il
percorso completo salva → conferma → ripristino su una macchina nuova, senza rete.
"""
import fnmatch
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import types
import unittest
from unittest import mock

AGENTE = Path(__file__).resolve().parents[1] / "bootstrap" / "archivio-agent.py"


class HubFinto:
    def __init__(self, radice):
        self.radice = Path(radice)
        self.commit = {}
        self.messaggi = {}
        self.creati = []

    def modulo(self):
        hub = self

        class HfApi:
            def __init__(self, token=None):
                assert token == "hf_macchine"

            def create_repo(self, repo, repo_type, private, exist_ok):
                assert repo_type == "dataset" and private and exist_ok
                hub.creati.append(repo)

            def upload_folder(self, repo_id, repo_type, folder_path, path_in_repo, ignore_patterns,
                              delete_patterns, commit_message):
                precedente = max(hub.commit, key=lambda k: hub.commit[k][0], default=None)
                albero = {} if precedente is None else dict(hub.commit[precedente][1])
                albero = {k: v for k, v in albero.items() if not k.startswith(path_in_repo + "/")}
                for f in Path(folder_path).rglob("*"):
                    rel = f.relative_to(folder_path).as_posix()
                    if f.is_file() and not any(fnmatch.fnmatch(rel, p) for p in ignore_patterns):
                        albero[path_in_repo + "/" + rel] = f.read_bytes()
                sha = hashlib.sha1(commit_message.encode() + str(len(hub.commit)).encode()).hexdigest()
                hub.commit[sha] = (len(hub.commit), albero)
                hub.messaggi[sha] = commit_message
                return types.SimpleNamespace(oid=sha)

        def snapshot_download(repo_id, repo_type, revision, token, allow_patterns, local_dir):
            assert token == "hf_macchine" and repo_type == "dataset"
            for nome, dati in hub.commit[revision][1].items():
                if any(fnmatch.fnmatch(nome, p) for p in allow_patterns):
                    destinazione = Path(local_dir) / nome
                    destinazione.parent.mkdir(parents=True, exist_ok=True)
                    destinazione.write_bytes(dati)

        return types.SimpleNamespace(HfApi=HfApi, snapshot_download=snapshot_download)


def carica_agente(volume):
    with mock.patch.dict(os.environ, {"SURREXI2_TOKEN": "t", "SURREXI_VOLUME": str(volume)}):
        spec = importlib.util.spec_from_file_location("agente_" + Path(volume).name, AGENTE)
        modulo = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(modulo)
    return modulo


class ArchivioHF(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.hub = HubFinto(self.tmp / "hub")
        sys.modules["huggingface_hub"] = self.hub.modulo()

    def tearDown(self):
        sys.modules.pop("huggingface_hub", None)
        shutil.rmtree(self.tmp)

    def piano(self, cartella, **extra):
        return {"id": "m", "snapshot": None, "copiaCartella": None, "pronto": True, "fermo": False,
                "attendi": False, "modelli": "entrambe", "lavoro": {"id": "job-1", "tipo": "periodico"},
                "hf": {"repo": "cindrime/surrexi-macchine", "token": "hf_macchine", "cartella": cartella}, **extra}

    def test_backup_e_ripristino_su_macchina_nuova(self):
        prima, dopo = self.tmp / "prima", self.tmp / "dopo"
        prima.mkdir(); dopo.mkdir()
        (prima / "aehtra" / "adattatore").mkdir(parents=True)
        binario = os.urandom(2 ** 20 + 37)
        (prima / "aehtra" / "adattatore" / "pesi.bin").write_bytes(binario)
        (prima / ".nascosto").write_bytes(b"dato")
        (prima / "cache-huggingface" / "x").mkdir(parents=True)
        (prima / "cache-huggingface" / "x" / "grande").write_bytes(b"cache")
        (prima / "surrexi2-qwen4").mkdir()
        (prima / "surrexi2-qwen4" / "modello.gguf").write_bytes(b"si riscarica")
        (prima / "download.part").write_bytes(b"parziale")
        (prima / ".cache" / "pip" / "http-v2").mkdir(parents=True)
        (prima / ".cache" / "pip" / "http-v2" / "x").write_bytes(b"pip")
        (prima / "aehtra" / ".cache").mkdir()
        (prima / "aehtra" / ".cache" / "y").write_bytes(b"cache")
        a = carica_agente(prima)
        sha = a.salva(self.piano("macchine/runpod-prima"))
        self.assertEqual(self.hub.creati, ["cindrime/surrexi-macchine"])
        self.assertIn("surrexi job job-1 host m", self.hub.messaggi[sha])
        salvati = set(self.hub.commit[sha][1])
        self.assertEqual(salvati, {"macchine/runpod-prima/aehtra/adattatore/pesi.bin", "macchine/runpod-prima/.nascosto"})

        b = carica_agente(dopo)
        b.ripristina(self.piano("macchine/thunder-dopo", snapshot=sha, copiaCartella="macchine/runpod-prima"))
        self.assertEqual((dopo / "aehtra" / "adattatore" / "pesi.bin").read_bytes(), binario)
        self.assertEqual((dopo / ".nascosto").read_bytes(), b"dato")
        self.assertEqual(json.loads((dopo / ".surrexi-volume.json").read_text())["snapshot"], sha)

        # Un file cancellato sulla macchina sparisce anche dal backup successivo.
        (prima / ".nascosto").unlink()
        sha2 = a.salva(self.piano("macchine/runpod-prima", lavoro={"id": "job-2"}))
        self.assertNotIn("macchine/runpod-prima/.nascosto", self.hub.commit[sha2][1])

    def test_giro_salva_conferma_e_avvia_i_modelli_scelti(self):
        volume = self.tmp / "v"; volume.mkdir()
        (volume / "file").write_text("x")
        a = carica_agente(volume)
        chiamate, avvii = [], []
        p = self.piano("macchine/runpod-v", modelli="mira")
        def piano(azione, **dati):
            chiamate.append((azione, dati))
            return p if azione == "leggi" else {"ok": True}
        class Processo:
            def poll(self):
                return None
        def popen(cmd, start_new_session, env):
            avvii.append(env["SURREXI_MODELLI"])
            return Processo()
        with mock.patch.object(a, "piano", piano), mock.patch.object(a.subprocess, "Popen", popen):
            a.giro({})
        self.assertEqual(avvii, ["mira"])
        conferma = [d for az, d in chiamate if az == "conferma"]
        self.assertEqual(len(conferma), 1)
        self.assertEqual(conferma[0]["job"], "job-1")
        self.assertIn(conferma[0]["snapshot"], self.hub.commit)


class PianoSenzaLavoro(unittest.TestCase):
    def test_giro_non_riavvia_il_server_se_manca_il_campo_lavoro(self):
        volume = Path(tempfile.mkdtemp())
        try:
            (volume / ".surrexi-volume.json").write_text(json.dumps({"id": "m", "snapshot": None}))
            a = carica_agente(volume)
            avvii = []
            class Processo:
                def poll(self):
                    return None
            def popen(cmd, start_new_session, env):
                avvii.append(1)
                return Processo()
            p = {"id": "m", "attendi": False, "snapshot": None, "pronto": True, "fermo": False, "modelli": "mira", "hf": {}}
            with mock.patch.object(a, "piano", lambda azione, **d: p), mock.patch.object(a.subprocess, "Popen", popen):
                stato = {}
                a.giro(stato)
                a.giro(stato)
                a.giro(stato)
            self.assertEqual(len(avvii), 1)
        finally:
            shutil.rmtree(volume)


class BackupRifiutato(unittest.TestCase):
    def test_commit_rifiutato_non_rilancia_inferenza_e_salta_solo_i_registri(self):
        # 7/12/2026: un registro grande che cresceva faceva rifiutare ogni commit; a ogni giro fallito
        # l'agente perdeva il processo e rilanciava inferenza.sh («address already in use»).
        volume = Path(tempfile.mkdtemp())
        try:
            (volume / ".surrexi-volume.json").write_text(json.dumps({"id": "m", "snapshot": None}))
            a = carica_agente(volume)
            avvii, ignorati = [], []
            class Processo:
                def poll(self):
                    return None
            def popen(cmd, start_new_session, env):
                avvii.append(1)
                return Processo()
            class Api:
                def create_repo(self, *x, **k):
                    pass
                def upload_folder(self, **k):
                    ignorati.append(list(k["ignore_patterns"]))
                    raise RuntimeError("Bad request for commit endpoint:\nYour push was rejected because an LFS pointer "
                                       "pointed to a file that does not exist. Offending file: - macchine/thunder-m/allusive/grande.bin")
            p = {"id": "m", "attendi": False, "snapshot": None, "pronto": True, "fermo": False, "modelli": "mira",
                 "hf": {"repo": "u/r", "cartella": "macchine/thunder-m", "token": "x"}, "lavoro": {"id": "j"}}
            with mock.patch.object(a, "piano", lambda azione, **d: p), mock.patch.object(a.subprocess, "Popen", popen), \
                    mock.patch.object(a, "_api", lambda p: Api()):
                stato = {}
                for _ in range(3):
                    with self.assertRaises(RuntimeError):
                        a.giro(stato)
            self.assertEqual(len(avvii), 1)
            # Un file di dati non viene mai saltato: il backup resta fallito, non «riuscito» senza il file.
            self.assertTrue(all("allusive/grande.bin" not in i for i in ignorati))
            self.assertIn("aehtra/*.log", ignorati[0])
            a.INSTABILI.clear()
            ignorati.clear()
            Api.upload_folder = lambda self, **k: (ignorati.append(list(k["ignore_patterns"])), (_ for _ in ()).throw(
                RuntimeError("Offending file: - macchine/thunder-m/allusive/registro.log")))[1]
            with mock.patch.object(a, "piano", lambda azione, **d: p), mock.patch.object(a.subprocess, "Popen", popen), \
                    mock.patch.object(a, "_api", lambda p: Api()):
                for _ in range(3):
                    with self.assertRaises(RuntimeError):
                        a.giro(stato)
            self.assertNotIn("allusive/registro.log", ignorati[0])
            self.assertEqual(ignorati[2].count("allusive/registro.log"), 1)
        finally:
            shutil.rmtree(volume)


class Intestazioni(unittest.TestCase):
    def test_piano_non_usa_lo_user_agent_bloccato_da_cloudflare(self):
        volume = Path(tempfile.mkdtemp())
        try:
            a = carica_agente(volume)
            inviate = []
            class Risposta:
                def __enter__(self): return self
                def __exit__(self, *e): return False
                def read(self, *a): return b'{"ok": true}'
            def urlopen(req, timeout):
                inviate.append(req)
                return Risposta()
            with mock.patch.object(a.urllib.request, "urlopen", urlopen):
                self.assertEqual(a.piano("leggi"), {"ok": True})
            ua = inviate[0].get_header("User-agent")
            self.assertTrue(ua and "Python-urllib" not in ua)
        finally:
            shutil.rmtree(volume)


if __name__ == "__main__":
    unittest.main()
