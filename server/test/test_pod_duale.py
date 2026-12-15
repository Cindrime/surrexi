import importlib.util
import hashlib
import hmac
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

POD = Path(__file__).resolve().parents[1] / 'pubblico/pod'
sys.path.insert(0, str(POD))
import surrexi2_proxy_vision as gateway


class PodDuale(unittest.TestCase):
    def test_stesso_pod_servizi_distinti(self):
        spec = importlib.util.spec_from_file_location('server_classico_test', POD/'aehtra_server.py')
        modulo = importlib.util.module_from_spec(spec)
        # Importa la vera app FastAPI senza caricare pesi o attivare il thread GPU.
        with patch.dict(os.environ, {'RUNPOD_POD_ID':'nuovo','SURREXI2_TOKEN':'test'}), patch.dict(
            sys.modules, {'torch':MagicMock(), 'transformers':MagicMock()}
        ), patch('threading.Thread.start'):
            spec.loader.exec_module(modulo)
        with TestClient(modulo.app) as client, patch.dict(os.environ, {'SURREXI2_TOKEN':'test'}):
            body = {'messages':[{'role':'user','content':'ciao'}]}
            # La chat classica del vecchio modello non esiste più.
            self.assertEqual(client.post('/v1/chat/completions',json=body).status_code,404)
            self.assertEqual(client.post('/enigmi/completions',json=body).status_code,404)
            self.assertEqual(client.get('/v1/surrexi2/gateway').json(),{'gateway':'surrexi2'})
            up = MagicMock()
            up.read.return_value = b'{"modello":"Qwen4"}'
            with patch.object(gateway.urllib.request, 'urlopen', return_value=up) as richiesta:
                r = client.post('/v1/surrexi2/completions',json={**body,'personalita':'surrexi2'},
                                headers={'x-surrexi2-token':'test'})
                self.assertEqual(r.json(),{'modello':'Qwen4'})
                self.assertEqual(richiesta.call_args.args[0].full_url,'http://127.0.0.1:8086/v1/chat/completions')

    def test_thunder_verifica_mira_e_il_percorso_privato(self):
        import io
        spec = importlib.util.spec_from_file_location('server_thunder_test', POD/'aehtra_server.py')
        modulo = importlib.util.module_from_spec(spec)
        env = {'SURREXI_DUALE':'1', 'SURREXI2_TOKEN':'seconda', 'SURREXI_THUNDER_PATH':'classica'}
        with patch.dict(os.environ, env):
            with patch.dict(sys.modules, {'torch':MagicMock(), 'transformers':MagicMock()}), patch('threading.Thread.start'):
                spec.loader.exec_module(modulo)
            with TestClient(modulo.app) as client, patch.object(modulo,'_stato_voce',return_value={}):
                self.assertEqual(client.get('/salute').status_code,404)
                self.assertEqual(client.get('/classica/salute').status_code,200)
                self.assertEqual(client.get('/classica/lotto/avvia').status_code,404)
                self.assertEqual(client.post('/classica/v1/chat/completions',json={}).status_code,404)
                url='/v1/surrexi2/pronto'
                self.assertEqual(client.get(url).status_code,403)
                headers={'x-surrexi2-token':'seconda'}
                self.assertEqual(client.get(url,headers=headers).status_code,503)
                # Mira non ancora pronta: 503; pronta: lo dice il server di llama.
                with patch.object(modulo.urllib.request,'urlopen',return_value=io.BytesIO(b'{"data":[{"id":"altro"}]}')):
                    self.assertEqual(client.get(url,headers=headers).status_code,503)
                with patch.object(modulo.urllib.request,'urlopen',return_value=io.BytesIO(b'{"data":[{"id":"Qwen4-35B-A3B"}]}')):
                    self.assertEqual(client.get(url,headers=headers).json(),{'qwen4':True})

    def test_gateway_rifiuta_chiave_di_altro_pod(self):
        app = FastAPI()
        app.include_router(gateway.router)
        body = {'personalita': 'surrexi2', 'messages': [{'role': 'user', 'content': 'ciao'}]}
        with TestClient(app) as client, patch.dict(os.environ, {'AFFINITY_TOKEN':'base','RUNPOD_POD_ID':'nuovo','SURREXI2_TOKEN':''}), patch.object(gateway.urllib.request, 'urlopen', side_effect=OSError) as up:
            for pod, status in [('vecchio',403), ('nuovo',503)]:
                token = hmac.new(b'base', ('surrexi2-pod:'+pod).encode(), hashlib.sha256).hexdigest()
                r = client.post('/v1/surrexi2/completions', json=body, headers={'x-surrexi2-token':token})
                self.assertEqual(r.status_code, status)
            up.assert_called_once()

    def test_strati_gpu_e_programma_gia_compilato(self):
        for modelli, libera, strati in [('mira', '20000', '-ngl 999'), ('mira', '12000', '-ngl 999')]:
            with self.subTest(modelli=modelli, libera=libera), tempfile.TemporaryDirectory() as tmp:
                work = Path(tmp)
                script = work/'surrexi2_avvio.sh'
                shutil.copyfile(POD/script.name, script)
                nomi = [r.split()[2] for r in (POD/'qwen4-files.tsv').read_text().splitlines()]
                (work/'qwen4-files.tsv').write_text(''.join(f'{hashlib.sha256(n.encode()).hexdigest()} {len(n)} {n}\n' for n in nomi))
                def stub(name, text):
                    p = work/name
                    p.write_text('#!/bin/bash\nset -eu\n'+text)
                    p.chmod(0o700)
                stub('curl', '''
if [[ "$*" == *"/salute"* ]]; then echo '{"pronto":true}'; exit 0; fi
url="${!#}"; name="${url##*/}"
while [[ "$1" != -o ]]; do shift; done
printf %s "$name" > "$2"''')
                stub('sleep', '/bin/sleep 0.1')
                stub('git', '''if [[ "$1" == init ]]; then mkdir -p "${!#}/.git"; fi''')
                stub('nvcc', 'exit 0')
                stub('nvidia-smi', 'echo ' + libera)
                stub('cmake', '''
echo "$*" >> "$TEST/cmake.log"
if [[ "$1" == --build ]]; then mkdir -p "$2/bin"; cp "$TEST/finto-motore" "$2/bin/llama-server"; fi''')
                stub('finto-motore', '[[ "${1:-}" == --version ]] && exit 0\necho "$*" >> "$TEST/avvii"; exec /bin/sleep 30')
                env = {**os.environ, 'PATH': str(work)+':'+os.environ['PATH'], 'SURREXI2_DIR': str(work/'modello'),
                       'TEST': str(work), 'SURREXI_MODELLI': modelli}
                for giro in [1, 2]:
                    proc = subprocess.Popen(['bash', script], env=env, start_new_session=True,
                                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    try:
                        for _ in range(200):
                            if (work/'avvii').exists() and len((work/'avvii').read_text().splitlines()) >= giro: break
                            time.sleep(.05)
                        else: self.fail('Il modello non è partito')
                        self.assertIn(strati, (work/'avvii').read_text().splitlines()[-1])
                    finally:
                        os.killpg(proc.pid, signal.SIGTERM)
                    if giro == 1:
                        # Il disco perde i sorgenti (macchina nuova) ma conserva la copia compilata del backup.
                        for d in (work/'modello').glob('runtime-*'): shutil.rmtree(d)
                compilazioni = (work/'cmake.log').read_text().count('--build')
                self.assertEqual(compilazioni, 1, 'la seconda macchina non deve ricompilare')
                self.assertIn('80;86;89;90', (work/'cmake.log').read_text())

    def test_disco_nuovo_ripresa_e_riavvio_senza_download(self):
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            script = work/'surrexi2_avvio.sh'
            shutil.copyfile(POD/script.name,script)
            nomi = [r.split()[2] for r in (POD/'qwen4-files.tsv').read_text().splitlines()]
            # Quattro piccoli file sostituiscono le quattro pesanti risorse reali.
            (work/'qwen4-files.tsv').write_text(''.join(f'{hashlib.sha256(n.encode()).hexdigest()} {len(n)} {n}\n' for n in nomi))
            def stub(name, text):
                p=work/name
                p.write_text('#!/bin/bash\nset -eu\n'+text)
                p.chmod(0o700)
            stub('curl','''
if [[ "$*" == *"/salute"* ]]; then echo '{"pronto":true}'; exit 0; fi
url="${!#}"; name="${url##*/}"; echo "$name" >> "$TEST/downloads"
while [[ "$1" != -o ]]; do shift; done
if [[ ! -e "$TEST/primo" ]]; then touch "$TEST/primo"; echo corrupt > "$2"; else printf %s "$name" > "$2"; fi''')
            stub('sleep','/bin/sleep 0.1')
            stub('git','''if [[ "$1" == init ]]; then mkdir -p "${!#}/.git"; fi''')
            stub('cmake','''
if [[ "$1" == --build ]]; then
  mkdir -p "$2/bin"; cp "$TEST/finto-motore" "$2/bin/llama-server"
fi''')
            stub('finto-motore','[[ "${1:-}" == --version ]] && exit 0\necho "$*" >> "$TEST/avvii"; exec /bin/sleep 30')
            env={**os.environ,'PATH':str(work)+':'+os.environ['PATH'],'SURREXI2_DIR':str(work/'modello'),'TEST':str(work)}
            for target in [1,2]:
                proc=subprocess.Popen(['bash',script],env=env,start_new_session=True,
                                      stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                try:
                    for _ in range(120):
                        if (work/'avvii').exists() and len((work/'avvii').read_text().splitlines())>=target: break
                        time.sleep(.05)
                    else: self.fail('Il modello non è partito')
                    args=(work/'avvii').read_text().splitlines()[-1]
                    self.assertIn('--mmproj '+nomi[-1],args)
                    self.assertIn('--host 127.0.0.1 --port 8086',args)
                    for n in nomi: self.assertEqual((work/'modello'/n).read_text(),n)
                    self.assertEqual((work/'downloads').read_text().splitlines(),[nomi[0],*nomi])
                finally:
                    os.killpg(proc.pid,signal.SIGTERM)
                    proc.wait()


class AdattatoreG9(unittest.TestCase):
    def esegui(self, work, env_extra, curl_ok):
        blocco = (POD/'surrexi2_avvio.sh').read_text()
        blocco = blocco[blocco.index('# INIZIO-ADATTATORE'):blocco.index('# FINE-ADATTATORE')]
        script = work/'blocco.sh'
        script.write_text('set -euo pipefail\nroot="$ROOT"\nargs=(-m x)\n' + blocco + 'echo "ARGS: ${args[*]}"\n')
        curl = work/'curl'
        curl.write_text('#!/bin/bash\n' + ('while [[ "$1" != -o ]]; do shift; done; printf contenuto-g9 > "$2"\n' if curl_ok else 'exit 22\n'))
        curl.chmod(0o700)
        env = {'PATH': str(work)+':'+os.environ['PATH'], 'ROOT': str(work/'radice'), 'HOME': str(work), **env_extra}
        return subprocess.run(['bash', str(script)], env=env, capture_output=True, text=True, cwd=work)

    def prova(self, md5=None, env=None, curl_ok=True):
        md5 = md5 or hashlib.md5(b'contenuto-g9').hexdigest()
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            r = self.esegui(work, {'MIRA_G9_MD5': md5, 'MIRA_G9_DIM': '12', **(env or {})}, curl_ok)
            stato = Path('/workspace/aehtra/mira-adattatore.json')
            return r, (stato.read_text() if stato.exists() else '')

    def test_scarica_g9_con_chiave_e_md5_giusto_senza_stampare_la_chiave(self):
        r, stato = self.prova(env={'HF_TOKEN': 'hf_segretissima'})
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('--lora', r.stdout)
        self.assertIn('mira-lora-g9-megatron8.gguf', r.stdout)
        self.assertNotIn('hf_segretissima', r.stdout + r.stderr + stato)

    def test_senza_chiave_o_con_md5_diverso_parte_mira_base_e_lo_dice(self):
        r, _ = self.prova()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn('--lora', r.stdout)
        self.assertIn('ATTENZIONE', r.stderr)
        r, _ = self.prova(md5='0'*32, env={'HF_TOKEN': 'x'})
        self.assertNotIn('--lora', r.stdout)
        r, _ = self.prova(env={'HF_TOKEN': 'x'}, curl_ok=False)
        self.assertNotIn('--lora', r.stdout)

    def test_adattatore_spento_per_le_prove(self):
        r, _ = self.prova(env={'HF_TOKEN': 'x', 'MIRA_ADATTATORE': 'base'})
        self.assertNotIn('--lora', r.stdout)
