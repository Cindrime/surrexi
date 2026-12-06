#!/usr/bin/env bash
# Memoria per significato di Mira: prepara una volta l'ambiente (torch CPU,
# sentence-transformers, modello BAAI/bge-m3, circa 2,5 GB in tutto) in una cartella
# propria e tiene acceso il servizio su 127.0.0.1:8092. Non usa la GPU.
set -uo pipefail
# Tutto a priorità minima, anche l'installazione: la CPU serve prima a Mira.
renice -n 19 $$ >/dev/null 2>&1 || true
script_dir=$(cd "$(dirname "$0")" && pwd)
dir=${MIRA_SIGNIFICATO_DIR:-/workspace/mira-significato}
mkdir -p "$dir"
exec 8>"$dir/.servizio.lock"
flock -n 8 || exit 0
log="$dir/servizio.log"
venv="$dir/venv"
# Scheda grande di Thunder (inferenza.sh): il modello va sulla GPU, in un ambiente a parte che
# riusa il PyTorch con CUDA dell'immagine. Su RunPod resta tutto su CPU come prima.
gpu=0
if [[ ${SURREXI_SCHEDA_GRANDE:-0} == 1 ]]; then gpu=1; venv="$dir/venv-gpu"; export MIRA_SIGNIFICATO_DEVICE=cuda; fi
export OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 TOKENIZERS_PARALLELISM=false
export HF_HOME="$dir/hf" HF_HUB_ENABLE_HF_TRANSFER=0 MIRA_SIGNIFICATO_DIR="$dir"

prepara() {
  "$venv/bin/python3" -c 'import sentence_transformers, fastapi, uvicorn' 2>/dev/null && return 0
  if ((gpu)); then
    [[ -x "$venv/bin/python3" ]] || python3 -m venv --system-site-packages "$venv" || return 1
    "$venv/bin/python3" -c 'import torch; assert torch.cuda.is_available()' 2>/dev/null ||
      "$venv/bin/pip" install -q torch || return 1
    "$venv/bin/pip" install -q sentence-transformers fastapi uvicorn
    return
  fi
  [[ -x "$venv/bin/python3" ]] || python3 -m venv "$venv" || return 1
  "$venv/bin/pip" install -q torch --index-url https://download.pytorch.org/whl/cpu &&
    "$venv/bin/pip" install -q sentence-transformers fastapi uvicorn
}
until prepara >>"$log" 2>&1; do echo "Ambiente della memoria per significato incompleto. Riprovo tra 120 secondi." >>"$log"; sleep 120; done

cp -f "$script_dir/surrexi2_significato.py" "$dir/surrexi2_significato.py"
cd "$dir"
while true; do
  "$venv/bin/python3" -m uvicorn surrexi2_significato:app --host 127.0.0.1 --port 8092 --no-access-log >>"$log" 2>&1
  sleep 15
done
