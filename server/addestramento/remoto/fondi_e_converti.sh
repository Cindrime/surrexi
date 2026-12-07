#!/bin/bash
# Fonde gli ultimi adattatori PROMOSSI delle due macchine e prepara il file per llama-server.
# Uso: fondi_e_converti.sh [cartella_adattatore_a6000]   (quello della A6000 va copiato prima sulla A100)
# Uscita: /workspace/mira-addestramento/fuso/<data>/{adapter_*, mira-lora.gguf}. NON tocca llama-server:
# l'attivazione (copia in attivo/ e riavvio) si fa solo dopo il backup verificato e l'avviso ad Andrei.
set -eu
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python; BASE=/workspace/cache-huggingface/qwen4-35b-a3b-fp8
L=$D/llama.cpp; REV=1579b02545274244eb159d204218d8dfab37baf0
if [ ! -f $L/convert_lora_to_gguf.py ]; then
  git init -q $L && git -C $L fetch -q --depth 1 https://github.com/ggml-org/llama.cpp.git $REV && git -C $L checkout -q FETCH_HEAD
fi
ingressi=()
A=$(grep -l '"promosso": true' $D/giri/a100-*/valutazione.json 2>/dev/null | tail -1 | xargs -r dirname)
[ -n "$A" ] && ingressi+=("$A/adattatore")
B=${1:-$(grep -l '"promosso": true' $D/da-xzhedmzm/giri/a6000-*/valutazione.json 2>/dev/null | tail -1 | xargs -r dirname)}
[ -n "$B" ] && { [ -d "$B/adattatore" ] && B=$B/adattatore; ingressi+=("$B"); }
echo "fondo: ${ingressi[*]}"
[ ${#ingressi[@]} -gt 0 ] || { echo "nessun adattatore promosso"; exit 1; }
F=$D/fuso/$(date -u +%Y%m%d-%H%M); mkdir -p $F
nice -n 15 $PY $C/fondi_adattatori.py $F "${ingressi[@]}"
CUDA_VISIBLE_DEVICES="" PYTHONPATH=$L/gguf-py nice -n 15 $PY $L/convert_lora_to_gguf.py $F --base $BASE --outfile $F/separato.gguf --outtype f16
PYTHONPATH=$L/gguf-py $PY $C/unisci_qkv_gate_lora.py $F/separato.gguf $F/mira-lora.gguf && rm -f $F/separato.gguf
sha256sum $F/mira-lora.gguf | tee $F/mira-lora.sha256
ls -la $F
