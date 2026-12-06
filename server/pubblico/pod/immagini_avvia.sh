#!/usr/bin/env bash
# Immagini di Mira (FLUX.1 schnell fp8) in un ambiente separato: /workspace/flux.
# Idempotente: crea l'ambiente e scarica i pesi solo se mancano, poi avvia il servizio
# su 127.0.0.1:8020 se non è già in ascolto. I pesi entrano in VRAM solo alla prima immagine.
# Non tocca /workspace/allusive né l'ambiente di Mira.
set -euo pipefail
qui=$(cd "$(dirname "$0")" && pwd)
dir=${FLUX_DIR:-/workspace/flux}
mkdir -p "$dir/app" "$dir/modelli" "$dir/log"
cd "$dir"
# Servono circa 22 GB: se il disco non basta, niente immagini (la chat continua).
libero=$(df -Pk "$dir" | awk 'NR==2 {print int($4/1024/1024)}')
if [[ ! -s modelli/kijai/flux1-schnell-fp8-e4m3fn.safetensors && $libero -lt 30 ]]; then
  echo "Spazio insufficiente per FLUX (${libero} GB liberi)"; exit 0
fi
[[ -x venv/bin/python3 ]] || python3 -m venv --system-site-packages venv
venv/bin/python3 -c 'import diffusers, transformers, accelerate, sentencepiece, fastapi, uvicorn' 2>/dev/null ||
  venv/bin/pip install -q 'diffusers>=0.33' 'transformers>=4.46' accelerate sentencepiece protobuf fastapi uvicorn huggingface_hub pillow
venv/bin/python3 - <<'PY'
from huggingface_hub import hf_hub_download, snapshot_download
# Transformer già in fp8 (11,9 GB). Il resto da una copia non soggetta a richiesta d'accesso
# dei file ufficiali di black-forest-labs/FLUX.1-schnell (stessa licenza Apache 2.0).
hf_hub_download("Kijai/flux-fp8", "flux1-schnell-fp8-e4m3fn.safetensors", local_dir="/workspace/flux/modelli/kijai")
snapshot_download("unsloth/FLUX.1-schnell", local_dir="/workspace/flux/modelli/schnell",
                  allow_patterns=["model_index.json", "scheduler/*", "text_encoder/*", "text_encoder_2/*",
                                  "tokenizer/*", "tokenizer_2/*", "vae/*", "transformer/config.json"])
PY
cp -f "$qui/mira_immagini.py" app/mira_immagini.py
if ! ss -ltn | grep -q ':8020 '; then
  cd app
  # Priorità bassa e pochi thread: la CPU serve prima a Mira.
  HF_HUB_OFFLINE=1 OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 nohup setsid nice -n 15 ../venv/bin/python3 -m uvicorn mira_immagini:app --host 127.0.0.1 --port 8020 \
    >> "$dir/log/servizio.log" 2>&1 < /dev/null &
fi
