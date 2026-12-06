#!/usr/bin/env bash
# Video di Mira (LTX-Video 0.9.8 13B distilled, licenza LTXV Open Weights 0.X) in un ambiente separato: /workspace/video.
# SOLO sulla scheda grande di Thunder: inferenza.sh lo lancia con SURREXI_SCHEDA_GRANDE=1 e qui
# si ricontrolla, così su RunPod non si scarica nulla nemmeno lanciandolo a mano.
# Idempotente: ambiente e pesi (circa 38 GB) solo se mancano; i pesi entrano in VRAM alla prima richiesta.
set -euo pipefail
qui=$(cd "$(dirname "$0")" && pwd)
if [[ ${SURREXI_SCHEDA_GRANDE:-0} != 1 || -z ${SURREXI_THUNDER_PATH:-} || -n ${RUNPOD_POD_ID:-} ]]; then
  echo "Video non avviato: serve la scheda grande su Thunder."; exit 0
fi
dir=${VIDEO_DIR:-/workspace/video}
mkdir -p "$dir/app" "$dir/modelli" "$dir/log"
cd "$dir"
renice -n 19 -p $$ >/dev/null 2>&1 || true
ionice -c 3 -p $$ >/dev/null 2>&1 || true
# Prima Mira: si aspetta che llama-server risponda (al massimo 40 minuti).
for _ in $(seq 240); do
  curl -sf -m 2 http://127.0.0.1:${MIRA_LLAMA_PORTA:-8086}/health >/dev/null && break
  sleep 10
done
libero=$(df -Pk "$dir" | awk 'NR==2 {print int($4/1024/1024)}')
# Wan 2.2 è stato tolto il 6/12/2026 (Andrei): i suoi pesi liberano 33 GB.
rm -rf modelli/wan22-ti2v-5b
# Il repository LTX ha per errore una seconda copia completa del modello dentro vae/ (~43 GB): non serve.
rm -rf modelli/ltxv-13b-distilled/vae/{scheduler,text_encoder,tokenizer,transformer,model_index.json}
libero=$(df -Pk "$dir" | awk 'NR==2 {print int($4/1024/1024)}')
if [[ ! -s modelli/ltxv-13b-distilled/model_index.json && $libero -lt 45 ]]; then
  echo "Spazio insufficiente per il video (${libero} GB liberi)"; exit 0
fi
[[ -x venv/bin/python3 ]] || python3 -m venv --system-site-packages venv
venv/bin/python3 -c 'import diffusers, transformers, accelerate, ftfy, imageio_ffmpeg, fastapi, uvicorn; from diffusers import LTXConditionPipeline' 2>/dev/null ||
  venv/bin/pip install -q 'diffusers>=0.35' 'transformers>=4.46' accelerate sentencepiece protobuf ftfy imageio imageio-ffmpeg fastapi uvicorn huggingface_hub pillow
venv/bin/python3 - <<'PY'
from huggingface_hub import snapshot_download
snapshot_download("Lightricks/LTX-Video-0.9.8-13B-distilled", local_dir="/workspace/video/modelli/ltxv-13b-distilled",
                  ignore_patterns=["media/*", "*.gif", "*.mp4", "vae/*/*", "vae/model_index.json"])
PY
cp -f "$qui/mira_video.py" app/mira_video.py
if ! ss -ltn | grep -q ':8021 '; then
  cd app
  # Niente HF_HUB_OFFLINE: transformers scarica la prima volta un kernel (kernels-community/activation).
  nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_video:app --host 127.0.0.1 --port 8021 \
    >> "$dir/log/servizio.log" 2>&1 < /dev/null &
fi
