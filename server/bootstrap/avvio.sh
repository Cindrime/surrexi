#!/usr/bin/env bash
# Il supervisore vive fuori dal disco applicativo: può ripristinarlo prima dell'inferenza.
set -euo pipefail
export SURREXI_DUALE=1
base=https://aehtra.giveme1m.it/bootstrap-duale/v1
bin=/var/lib/surrexi/gestione
mkdir -p "$bin" /workspace
for f in archivio-agent.py inferenza.sh; do
  curl -fsSL --retry 5 --connect-timeout 20 "$base/$f" -o "$bin/$f.tmp"
  test -s "$bin/$f.tmp" && mv "$bin/$f.tmp" "$bin/$f"
done
# Backup su Hugging Face: libreria ufficiale in un ambiente separato dal disco /workspace.
if [[ ! -x "$bin/venv/bin/python3" ]]; then python3 -m venv "$bin/venv"; fi
"$bin/venv/bin/python3" -c 'import huggingface_hub' 2>/dev/null ||
  "$bin/venv/bin/python3" -m pip install --quiet 'huggingface_hub>=0.30,<1'
export HF_HOME=/workspace/cache-huggingface
# Le immagini RunPod accendono HF_HUB_ENABLE_HF_TRANSFER=1 senza il pacchetto hf_transfer:
# il ripristino falliva a ogni giro e la macchina nuova restava vuota.
export HF_HUB_ENABLE_HF_TRANSFER=0
exec "$bin/venv/bin/python3" "$bin/archivio-agent.py"
