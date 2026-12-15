import hashlib
import hmac
import importlib.util
import io
import os
import sys
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import MagicMock, patch

AGENTE = Path(__file__).resolve().parents[1] / 'bootstrap/archivio-agent.py'


def carica(env):
    spec = importlib.util.spec_from_file_location('agente_test', AGENTE)
    modulo = importlib.util.module_from_spec(spec)
    with patch.dict(os.environ, env, clear=False):
        os.environ.pop('SURREXI2_TOKEN', None) if 'SURREXI2_TOKEN' not in env else None
        spec.loader.exec_module(modulo)
    return modulo


class PodAdottato(unittest.TestCase):
    def test_senza_surrexi2_token_la_chiave_si_ricava_dall_id_del_pod(self):
        m = carica({'AFFINITY_TOKEN': 'base', 'RUNPOD_POD_ID': 'abc123'})
        atteso = hmac.new(b'base', b'surrexi2-pod:abc123', hashlib.sha256).hexdigest()
        self.assertEqual(m.TOKEN, atteso)

    def test_con_surrexi2_token_resta_quello(self):
        m = carica({'SURREXI2_TOKEN': 'dato', 'AFFINITY_TOKEN': 'base', 'RUNPOD_POD_ID': 'abc'})
        self.assertEqual(m.TOKEN, 'dato')

    def test_pod_non_registrato_avvia_mira_senza_archivio_e_non_la_rilancia_se_gira(self):
        m = carica({'AFFINITY_TOKEN': 'base', 'RUNPOD_POD_ID': 'abc123'})
        errore = urllib.error.HTTPError('u', 403, 'no', {}, io.BytesIO(b''))
        vivo = MagicMock(); vivo.poll.return_value = None
        with patch.object(m, 'piano', side_effect=errore), patch.object(m, 'avvia', return_value=vivo) as avvia:
            stato = {}
            self.assertIs(m.giro(stato), vivo)
            avvia.assert_called_once_with({})
            m.giro(stato)
            avvia.assert_called_once()

    def test_altri_errori_non_si_nascondono(self):
        m = carica({'AFFINITY_TOKEN': 'base', 'RUNPOD_POD_ID': 'abc123'})
        errore = urllib.error.HTTPError('u', 500, 'no', {}, io.BytesIO(b''))
        with patch.object(m, 'piano', side_effect=errore):
            with self.assertRaises(urllib.error.HTTPError):
                m.giro({})


if __name__ == '__main__':
    unittest.main()
