#!/bin/bash
# Preparazione SENZA fermare nulla: ambiente Python separato e pesi FP8 ufficiali in cache (esclusa dal backup,
# si riscaricano). Non tocca llama-server né le produzioni. Lanciare con «sfondo».
set -u
D=/workspace/mira-addestramento; BASE=/workspace/cache-huggingface/qwen4-35b-a3b-fp8
mkdir -p $D $BASE
echo "== $(date -u) inizio preparazione"
df -h /workspace | tail -1
if [ ! -x $D/venv/bin/python ]; then
  python3 -m venv --system-site-packages $D/venv
  $D/venv/bin/pip install -q "transformers==5.26.0" "peft==0.22.0" accelerate "huggingface_hub[hf_transfer]" safetensors sentencepiece tiktoken gguf
fi
$D/venv/bin/python -c "import torch,transformers,peft,accelerate;print('ambiente ok',torch.__version__,transformers.__version__,peft.__version__,accelerate.__version__)"
libero=$(df -BG --output=avail /workspace | tail -1 | tr -dc 0-9)
if (( libero < 75 )); then echo "STOP: solo ${libero} GB liberi, servono 60 GB + margine: non scarico"; exit 1; fi
HF_HUB_ENABLE_HF_TRANSFER=1 nice -n 10 $D/venv/bin/python - <<'PY'
import time
from huggingface_hub import snapshot_download
t=time.time()
p=snapshot_download("Qwen/Qwen4-35B-A3B-FP8", local_dir="/workspace/cache-huggingface/qwen4-35b-a3b-fp8", max_workers=8)
print("scaricato in", round(time.time()-t), "s:", p)
PY
du -sh $BASE; df -h /workspace | tail -1
echo "== $(date -u) fine preparazione"
