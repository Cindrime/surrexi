#!/usr/bin/env bash
# Avvio delle due chat senza registrazione prematura né riaddestramento.
set -euo pipefail
export SURREXI_DUALE=1
base=https://aehtra.giveme1m.it/bootstrap-duale/v1
mkdir -p /workspace/aehtra/script
cd /workspace/aehtra/script
for f in aehtra_server.py aehtra_adattatore.py surrexi2_proxy_vision.py surrexi2_calcolo.py surrexi2_significato.py surrexi2_significato.sh surrexi2_avvio.sh qwen4-files.tsv voce_avvia.sh aehtra_voce.py mira_immagini.py immagini_avvia.sh; do
  curl -fsSL --retry 5 --connect-timeout 20 "$base/$f" -o "$f.tmp"
  test -s "$f.tmp"
  mv "$f.tmp" "$f"
done
# Ubuntu può proteggere il Python di sistema. Sul template Thunder si usa un
# ambiente isolato che può riutilizzare PyTorch già installato nell'immagine.
if [[ -n ${SURREXI_THUNDER_PATH:-} ]]; then
  runtime=/workspace/aehtra/venv-inferenza
  [[ -x "$runtime/bin/python3" ]] || python3 -m venv --system-site-packages "$runtime"
  export PATH="$runtime/bin:$PATH"
fi
python3 -c 'import torch, fastapi, uvicorn, transformers, accelerate, bitsandbytes, peft, sentencepiece, PIL' 2>/dev/null ||
  python3 -m pip install torch fastapi uvicorn transformers accelerate bitsandbytes peft sentencepiece pillow
if [[ ${SURREXI_MODELLI:-entrambe} != mira ]]; then
  python3 aehtra_adattatore.py scarica
  ADATTATORE=/workspace/aehtra/adattatori/affinity ADATTATORE_C=affinity python3 aehtra_adattatore.py scarica
fi
if [[ ${AEHTRA_VOCE:-1} == 1 && ${SURREXI_MODELLI:-entrambe} != mira ]]; then bash voce_avvia.sh >>/workspace/aehtra/voce.log 2>&1 & fi
# Modelli scelti all'acquisto: surrexi, mira oppure entrambe.
modelli=${SURREXI_MODELLI:-entrambe}
if [[ $modelli == mira ]]; then export AEHTRA_SENZA_MODELLO=1; fi
if [[ $modelli != surrexi ]]; then bash surrexi2_avvio.sh >>/workspace/aehtra/surrexi2.log 2>&1 & fi
# Immagini di Mira (FLUX.1 schnell): processo separato, pesi in VRAM solo quando servono.
# Accese per default ma a priorità minima (nice 19, 2 core) e solo dopo che Mira risponde:
# con pochi core rallentavano Mira (6/12/2026). Si spengono con MIRA_IMMAGINI=0.
if [[ $modelli != surrexi && ${MIRA_IMMAGINI:-1} == 1 ]]; then bash immagini_avvia.sh >>/workspace/aehtra/immagini.log 2>&1 & fi
exec python3 -m uvicorn aehtra_server:app --host 0.0.0.0 --port 8000
