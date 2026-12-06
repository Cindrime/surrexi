#!/bin/bash
# Avvio della voce di Surrexi (Qwen3-TTS), 2/12/2026: separato da avvio.sh perché
# lo usa anche lotto.sh per riaccenderla dopo un addestramento.
# Senza abbastanza memoria video (meno di 20 GB in tutto) la voce non parte:
# la chat ha la precedenza. aehtra_voce.py sceglie da solo il modello grande
# (1.7B, se ci sono più di 9 GB liberi) o quello piccolo (0.6B).
cd /workspace/aehtra/script
MEM=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -1)
[ "${MEM:-0}" -ge 20000 ] || { echo "$(date +%H:%M:%S) voce non avviata: scheda da ${MEM:-0} MB, troppo piccola"; exit 0; }
pgrep -f 'aehtra_voce.py' > /dev/null && { echo "$(date +%H:%M:%S) voce già accesa"; exit 0; }
# Prima si aspetta che Surrexi sia pronta (porta 8000): così l'installazione
# della voce non le ruba banda e CPU mentre scarica e carica il modello.
# Su una macchina solo per Mira Surrexi risulta «disattivata»: si parte subito.
for i in $(seq 1 360); do curl -fs -m 5 http://127.0.0.1:8000/salute | grep -Eq '"(pronto|disattivata)": ?true' && break; sleep 10; done
command -v sox >/dev/null 2>&1 || (apt-get update -qq && apt-get install -y -qq sox libsox-fmt-all) >/dev/null 2>&1
# Prima scelta: faster-qwen3-tts (grafi CUDA, ~5 volte più rapido, 1/12/2026).
V=/workspace/aehtra/venv-voce-veloce
[ -x "$V/bin/python" ] || python3 -m venv "$V"
# transformers 5.15.1: con le versioni nuove il tokenizer va in errore ("upsample ... no setter").
if "$V/bin/python" -c "import faster_qwen3_tts, fastapi, uvicorn, hf_transfer, transformers; assert transformers.__version__ == '5.15.1'" 2>/dev/null \
  || "$V/bin/pip" install -q faster-qwen3-tts "transformers==5.15.1" fastapi uvicorn hf_transfer; then
  exec "$V/bin/python" aehtra_voce.py
fi
# Ripiego: la voce normale (qwen-tts).
V=/workspace/aehtra/venv-voce
[ -x "$V/bin/python" ] || python3 -m venv "$V"
"$V/bin/python" -c "import qwen_tts, fastapi, uvicorn, hf_transfer" 2>/dev/null \
  || "$V/bin/pip" install -q qwen-tts fastapi uvicorn hf_transfer
exec "$V/bin/python" aehtra_voce.py
