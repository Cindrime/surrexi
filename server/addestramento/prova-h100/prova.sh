#!/bin/bash
# Prova di velocità dell'addestramento di Mira su una macchina Thunder nuova (H100 o più A100).
# Fa: preparazione minima (venv + pesi FP8 pubblici + esempi pubblici), misure. Nessun adattatore salvato.
# Scrive FASE_* nel registro; i numeri stanno in /workspace/r/prova-h100/*.json e li stampa il workflow.
unset HF_TOKEN   # nessuna chiave: tutto quello che si scarica è pubblico
set -x
SCADENZA=${SCADENZA:-$(( $(date +%s) + ${MINUTI:-36} * 60 ))}   # oltre questa ora si salta alle misure/salvataggio
sudo mkdir -p /workspace && sudo chown "$USER" /workspace
R=/workspace/r; O=$R/prova-h100; mkdir -p $R/codice $O; cd $R
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv | tee $O/gpu.txt
echo FASE_PREPARA $(date -u +%T)
if [ -f $R/PRONTO ]; then
  # macchina nata dallo snapshot: pesi, venv ed esempi ci sono già; controllo che nessun file sia vuoto o diverso
  cd / && find workspace/fp8 workspace/r/dati.jsonl -type f -not -path '*/.cache/*' -printf '%s %p\n' | sort -k2 > /tmp/dimensioni.txt; cd $R
  if diff -q $R/dimensioni.txt /tmp/dimensioni.txt >/dev/null; then echo "snapshot: file uguali al manifesto ($(wc -l < /tmp/dimensioni.txt) file)"; else echo "SNAPSHOT DIVERSO DAL MANIFESTO"; diff $R/dimensioni.txt /tmp/dimensioni.txt | head; fi
  cp /tmp/codice/*.py $R/codice/
else
sudo apt-get update -q >/dev/null; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q python3-venv ca-certificates jq >/dev/null
python3 -m venv venv && venv/bin/pip install -q -U pip "huggingface_hub[hf_xet]"
H=venv/bin/hf
# pesi FP8 (60 GB) in parallelo all'installazione di PyTorch
( $H download Qwen/Qwen4-35B-A3B-FP8 --local-dir /workspace/fp8 --max-workers 16 >$O/scarica.log 2>&1; echo $? > $O/scarica.fatto ) &
venv/bin/pip install -q torch "transformers==5.26.0" "peft==0.22.0" accelerate safetensors sentencepiece tiktoken numpy kernels torchvision pillow regex jinja2 > $O/pip.log 2>&1
cp /tmp/codice/*.py $R/codice/
$H download HuggingFaceTB/smoltalk --repo-type dataset --include "data/numina-cot-100k/test-*" --local-dir /workspace/pubblici >/dev/null
venv/bin/pip install -q pyarrow && venv/bin/python /tmp/codice/prepara_dati.py /workspace/pubblici/data/numina-cot-100k/test-00000-of-00001.parquet $R/dati.jsonl | tee $O/dati.txt
venv/bin/python -c "import torch,transformers;print('torch',torch.__version__,'cuda',torch.version.cuda,'gpu',torch.cuda.is_available(),'tf',transformers.__version__)" | tee $O/versioni.txt
wait
echo "scaricamento: $(cat $O/scarica.fatto) $(du -sh /workspace/fp8 | cut -f1)"
fi
echo FASE_PREPARATO $(date -u +%T)
if [ "${PREPARA_SOLO:-0}" = 1 ]; then
  # macchina economica per lo snapshot: prova che il codice parta, manifesto delle dimensioni, scrittura su disco
  MODELLO=/workspace/fp8 DATI=$R/dati.jsonl MAX_TOKEN=4096 LOTTO_TOKEN=4096 venv/bin/python -c "import sys; sys.path.insert(0,'$R/codice'); import addestra_mira as A; print('lotti di prova:', sum(1 for _ in A.lotti())); print('LOTTI_OK')" > $O/lotti.log 2>&1
  sed 's/^/PROVA_LOTTI: /' $O/lotti.log | grep -v -i 'hf_' | tail -25
  cd / && find workspace/fp8 workspace/r/dati.jsonl -type f -not -path '*/.cache/*' -printf '%s %p\n' | sort -k2 > $R/dimensioni.txt; cd $R
  echo "manifesto: $(wc -l < $R/dimensioni.txt) file, zero byte: $(awk '$1==0' $R/dimensioni.txt | wc -l)"
  touch $R/PRONTO; sync; sleep 5; sync
  echo FASE_FINE $(date -u +%T); exit 0
fi
export MODELLO=/workspace/fp8 DATI=$R/dati.jsonl PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True RANGO=16
if [ "${NGPU:-1}" -eq 2 ]; then
  # 2 schede: prima 1 scheda da sola (riferimento A100 sugli stessi esempi della H100), poi 2 insieme con torchrun
  resto=$(( SCADENZA - $(date +%s) ))
  CUDA_VISIBLE_DEVICES=0 CONFIG="una-scheda:4096:4096:2" SECONDI=40 PASSI_MIN=8 USCITA_JSON=$O/una.json \
    timeout $(( resto / 2 )) venv/bin/python codice/misura.py > $O/una.log 2>&1
  echo FASE_UNA_FATTA $(date -u +%T) $?
  resto=$(( SCADENZA - $(date +%s) )); [ $resto -lt 240 ] && resto=240
  nvidia-smi --query-gpu=index,utilization.gpu,memory.used --format=csv,noheader,nounits -l 3 > $O/uso.csv 2>/dev/null &
  SMI=$!
  LOTTO_TOKEN=4096 ACC=2 PASSI_MAX=10 USCITA_JSON=$O/multi-2.json NCCL_DEBUG=WARN \
    timeout $resto venv/bin/torchrun --standalone --nproc_per_node 2 codice/misura_ddp.py > $O/multi-2.log 2>&1
  echo FASE_MULTI_2_FATTA $(date -u +%T) $?
  kill $SMI
  awk -F', ' '{t[$1]++} $3>20000 {u[$1]+=$2; n[$1]++} END {for (g in t) printf "USO_SCHEDA scheda %s uso medio %.0f%% su %d letture col modello, %d senza\n", g, (n[g]?u[g]/n[g]:0), n[g], t[g]-n[g]}' $O/uso.csv | sort
elif [ "${NGPU:-1}" -gt 2 ]; then
  # più schede A100 IN CONTEMPORANEA (un solo caricamento, costa meno): l'ultima scheda lavora da sola (riferimento
  # 1 scheda), le altre N-1 insieme con torchrun. nvidia-smi registra ogni 3 s uso e memoria di ogni scheda.
  N=$((NGPU - 1)); UNA=$N; INSIEME=$(seq -s, 0 $((N - 1)))
  resto=$(( SCADENZA - $(date +%s) )); [ $resto -lt 300 ] && resto=300
  nvidia-smi --query-gpu=index,utilization.gpu,memory.used --format=csv,noheader,nounits -l 3 > $O/uso.csv 2>/dev/null &
  SMI=$!
  CUDA_VISIBLE_DEVICES=$UNA CONFIG="una-scheda:4096:4096:2" SECONDI=60 PASSI_MIN=10 USCITA_JSON=$O/una.json \
    timeout $resto venv/bin/python codice/misura.py > $O/una.log 2>&1 &
  P1=$!
  CUDA_VISIBLE_DEVICES=$INSIEME LOTTO_TOKEN=4096 ACC=2 PASSI_MAX=10 USCITA_JSON=$O/multi-$N.json NCCL_DEBUG=WARN \
    timeout $resto venv/bin/torchrun --standalone --nproc_per_node $N codice/misura_ddp.py > $O/multi-$N.log 2>&1
  echo FASE_MULTI_${N}_FATTA $(date -u +%T) $?
  wait $P1; echo FASE_UNA_FATTA $(date -u +%T) $?
  kill $SMI
  # per ogni scheda: uso medio mentre aveva il modello caricato (memoria > 20 GB), e quante letture senza modello
  awk -F', ' '{t[$1]++} $3>20000 {u[$1]+=$2; n[$1]++} END {for (g in t) printf "USO_SCHEDA scheda %s uso medio %.0f%% su %d letture col modello, %d senza\n", g, (n[g]?u[g]/n[g]:0), n[g], t[g]-n[g]}' $O/uso.csv | sort
else
# 1) stesso metodo della A100 (patch FP8): lotto come la A100 Thunder (4096x2) e novità lotto grande (8192x1)
resto=$(( SCADENZA - $(date +%s) )); [ $resto -lt 300 ] && resto=300
CONFIG="come-a100:4096:4096:2" SECONDI=40 PASSI_MIN=8 USCITA_JSON=$O/patch.json \
  timeout $resto venv/bin/python codice/misura.py > $O/patch.log 2>&1
echo FASE_PATCH_FATTA $(date -u +%T) $?
nvidia-smi --query-gpu=memory.used --format=csv >> $O/gpu.txt
# 2) novità: FP8 nativo di Hopper (nessuna de-quantizzazione nostra), solo se resta tempo
resto=$(( SCADENZA - $(date +%s) ))
if [ $resto -gt 240 ]; then
  CONFIG="fp8-nativo:4096:4096:2" SECONDI=40 PASSI_MIN=8 NATIVO=1 USCITA_JSON=$O/nativo.json \
    timeout $(( resto < 540 ? resto : 540 )) venv/bin/python codice/misura.py > $O/nativo.log 2>&1
  echo FASE_NATIVO_FATTA $(date -u +%T) $?
else
  echo "FP8 nativo saltato: tempo finito" > $O/nativo.log
fi
fi
echo FASE_FINE $(date -u +%T)
