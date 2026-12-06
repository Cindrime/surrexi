"""Profili della macchina (6/12/2026): le aggiunte per la scheda grande restano solo su Thunder."""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

QUI = Path(__file__).resolve().parent
INFERENZA = (QUI.parent / "bootstrap" / "inferenza.sh").read_text()
AVVIO = (QUI.parent / "pubblico" / "pod" / "surrexi2_avvio.sh").read_text()


def _profilo(mb, **env):
    blocco = INFERENZA[INFERENZA.index("profilo() {"):INFERENZA.index("# Ubuntu può proteggere")]
    with tempfile.TemporaryDirectory() as d:
        finto = Path(d) / "nvidia-smi"
        finto.write_text(f"#!/bin/sh\necho {mb}\n" if mb else "#!/bin/sh\nexit 1\n")
        finto.chmod(0o755)
        script = blocco + '\necho "$SURREXI_PROFILO $SURREXI_SCHEDA_GRANDE ${SURREXI_MODELLI:-} ${MIRA_IMMAGINI:-} ${MIRA_VIDEO:-}"'
        base = {"PATH": d + ":" + os.environ["PATH"]}
        return subprocess.run(["bash", "-c", script], env={**base, **env}, capture_output=True, text=True, check=True).stdout.split()


def test_runpod_resta_com_era():
    assert _profilo(81920, RUNPOD_POD_ID="abc") == ["normale", "0"]
    assert _profilo(81920) == ["normale", "0"]


def test_thunder_a100_tutto_acceso():
    assert _profilo(81920, SURREXI_THUNDER_PATH="x") == ["grande", "1"]


def test_thunder_a6000_solo_mira():
    assert _profilo(49140, SURREXI_THUNDER_PATH="x") == ["lavori", "0", "mira", "0", "0"]


def test_forzare_normale_e_scheda_illeggibile():
    assert _profilo(81920, SURREXI_THUNDER_PATH="x", SURREXI_PROFILO="normale") == ["normale", "0"]
    assert _profilo(None, SURREXI_THUNDER_PATH="x") == ["normale", "0"]


def _posti(profilo):
    blocco = AVVIO[AVVIO.index("posti=1; contesto=16384"):AVVIO.index("args=(")]
    out = subprocess.run(["bash", "-c", blocco + 'echo "$posti $contesto"'], env={"SURREXI_PROFILO": profilo, "PATH": os.environ["PATH"]},
                         capture_output=True, text=True, check=True).stdout.split()
    return [int(x) for x in out]


def test_posti_di_llama_server():
    assert _posti("normale") == [1, 16384]
    assert _posti("grande") == [4, 4 * 32768]
    assert _posti("lavori") == [3, 3 * 16384]


def test_video_solo_sul_profilo_grande():
    assert re.search(r'SURREXI_SCHEDA_GRANDE == 1 && \$\{MIRA_VIDEO:-1\} == 1 \]\]; then bash video_avvia.sh', INFERENZA)
    video = (QUI.parent / "pubblico" / "pod" / "video_avvia.sh").read_text()
    esito = subprocess.run(["bash", "-c", video], env={"SURREXI_SCHEDA_GRANDE": "1", "RUNPOD_POD_ID": "p", "SURREXI_THUNDER_PATH": "x",
                                                       "PATH": os.environ["PATH"]}, capture_output=True, text=True)
    assert esito.returncode == 0 and "Video non avviato" in esito.stdout


def test_video_misure_e_fotogrammi():
    os.environ["VIDEO_SENZA_CONTROLLO"] = "1"
    try:
        import torch  # noqa: F401
    except ImportError:
        import pytest
        pytest.skip("torch non installato")
    sys.path.insert(0, str(QUI.parent / "pubblico" / "pod"))
    import mira_video
    assert mira_video.fotogrammi(5) == 121
    assert mira_video.misura(1280, 720) == (1280, 704)
    assert mira_video.mira_occupata("http://127.0.0.1:1/slots") is False
