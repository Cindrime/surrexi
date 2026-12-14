#!/bin/bash
# Prova di velocità dell'addestramento di Mira su una macchina Thunder nuova (H100). HF_TOKEN arriva da stdin.
# Fa: preparazione minima (venv + pesi FP8 + codice e dati del giro 1), misure, salvataggio verificato su HF.
# Scrive FASE_* nel registro; l'ultima riga utile è SALVATAGGIO_OK oppure un errore.
read -r HF_TOKEN; export HF_TOKEN
set -x
SCADENZA=$(( $(date +%s) + ${MINUTI:-36} * 60 ))   # oltre questa ora si salta alle misure/salvataggio
sudo mkdir -p /workspace && sudo chown "$USER" /workspace
R=/workspace/r; O=$R/prova-h100; mkdir -p $R/codice $O; cd $R
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv | tee $O/gpu.txt
echo FASE_PREPARA $(date -u +%T)
sudo apt-get update -q >/dev/null; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q python3-venv ca-certificates >/dev/null
python3 -m venv venv && venv/bin/pip install -q -U pip "huggingface_hub[hf_xet]"
H=venv/bin/hf; B=mira-addestramento/rammendo-20261213
# pesi FP8 (60 GB) in parallelo all'installazione di PyTorch
( $H download Qwen/Qwen4-35B-A3B-FP8 --local-dir /workspace/fp8 --max-workers 16 >$O/scarica.log 2>&1; echo $? > $O/scarica.fatto ) &
venv/bin/pip install -q torch "transformers==5.26.0" "peft==0.22.0" accelerate safetensors sentencepiece tiktoken numpy kernels > $O/pip.log 2>&1
$H download Kokkob/surrexi-macchine --repo-type dataset --include "$B/finale/codice/*" "$B/giro1/giro1-finale.jsonl" --local-dir /workspace/backup >/dev/null
cp /workspace/backup/$B/finale/codice/*.py $R/codice/ && cp /workspace/backup/$B/giro1/giro1-finale.jsonl $R/dati.jsonl
cp /tmp/misura.py $R/codice/
venv/bin/python -c "import torch,transformers;print('torch',torch.__version__,'cuda',torch.version.cuda,'gpu',torch.cuda.is_available(),'tf',transformers.__version__)" | tee $O/versioni.txt
wait
echo "scaricamento: $(cat $O/scarica.fatto) $(du -sh /workspace/fp8 | cut -f1)"
echo FASE_PREPARATO $(date -u +%T)
export MODELLO=/workspace/fp8 DATI=$R/dati.jsonl PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True RANGO=16
if [ "${NGPU:-1}" -gt 1 ]; then
  # più schede A100: prima 1 scheda (riferimento nello stesso test), poi tutte insieme con torchrun
  CUDA_VISIBLE_DEVICES=0 CONFIG="una-scheda:4096:4096:2" SECONDI=90 USCITA_JSON=$O/una.json \
    timeout 600 venv/bin/python codice/misura.py > $O/una.log 2>&1
  echo FASE_UNA_FATTA $(date -u +%T) $?
  cp /tmp/misura_ddp.py $R/codice/
  LOTTO_TOKEN=4096 ACC=2 PASSI_MAX=12 USCITA_JSON=$O/multi-$NGPU.json NCCL_DEBUG=WARN \
    timeout 900 venv/bin/torchrun --standalone --nproc_per_node $NGPU codice/misura_ddp.py > $O/multi.log 2>&1
  echo FASE_MULTI_FATTA $(date -u +%T) $?
  nvidia-smi --query-gpu=index,memory.used --format=csv >> $O/gpu.txt
else
# 1) stesso metodo della A100 (patch FP8): lotto come la A100 Thunder (4096x2) e novità lotto grande (8192x1)
resto=$(( SCADENZA - $(date +%s) )); [ $resto -lt 300 ] && resto=300
CONFIG="come-a100:4096:4096:2,lotto-grande:4096:8192:1" SECONDI=100 USCITA_JSON=$O/patch.json \
  timeout $resto venv/bin/python codice/misura.py > $O/patch.log 2>&1
echo FASE_PATCH_FATTA $(date -u +%T) $?
nvidia-smi --query-gpu=memory.used --format=csv >> $O/gpu.txt
# 2) novità: FP8 nativo di Hopper (nessuna de-quantizzazione nostra), solo se resta tempo
resto=$(( SCADENZA - $(date +%s) ))
if [ $resto -gt 240 ]; then
  CONFIG="fp8-nativo:4096:4096:2" SECONDI=90 NATIVO=1 USCITA_JSON=$O/nativo.json \
    timeout $(( resto < 480 ? resto : 480 )) venv/bin/python codice/misura.py > $O/nativo.log 2>&1
  echo FASE_NATIVO_FATTA $(date -u +%T) $?
else
  echo "FP8 nativo saltato: tempo finito" > $O/nativo.log
fi
fi
# 3) salvataggio su Hugging Face con riscaricamento e confronto impronte
cat > $R/salva.py <<'PY'
import os, sys, hashlib
from huggingface_hub import HfApi, hf_hub_download
repo = 'Kokkob/surrexi-macchine'; loc, dest = sys.argv[1], sys.argv[2]
api = HfApi(token=os.environ['HF_TOKEN'])
api.upload_folder(repo_id=repo, repo_type='dataset', folder_path=loc, path_in_repo=dest, commit_message='Prova velocità H100: ' + dest)
ok = True
for d, _, fs in os.walk(loc):
    for f in fs:
        p = os.path.join(d, f); rel = os.path.relpath(p, loc)
        h1 = hashlib.sha256(open(p, 'rb').read()).hexdigest()
        q = hf_hub_download(repo, dest + '/' + rel, repo_type='dataset', token=os.environ['HF_TOKEN'], cache_dir='/tmp/verifica-hf', force_download=True)
        h2 = hashlib.sha256(open(q, 'rb').read()).hexdigest()
        print(rel, 'OK' if h1 == h2 else 'DIVERSO'); ok &= h1 == h2
print('BACKUP_VERIFICATO' if ok else 'BACKUP_ERRATO')
PY
grep -v -i token $O/pip.log > $O/pip.txt 2>/dev/null; rm -f $O/pip.log
venv/bin/python $R/salva.py $O mira-addestramento/prova-velocita-20261214/${NOME_PROVA:-h100} 2>&1 | tail -20
echo FASE_FINE $(date -u +%T)
