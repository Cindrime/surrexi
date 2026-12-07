#!/usr/bin/env bash
# Allusive in 6 lingue: per ogni lingua prepara vocabolario e vettori compatti del motore
# (strumenti/lingue/prepara_motore_lingua.py di Cindrime/Affinity, rev bfc4d70) da /workspace/allusive/vettori_fasttext.
# Scrive solo in /workspace/allusive/motore_lingue, non cancella nulla, non tocca llama-server.
# La cartella entra nel backup HF col prossimo salvataggio della macchina (tutta /workspace).
set -uo pipefail
exec >>/workspace/allusive-motore-lingue.log 2>&1
echo "inizio $(date -u)"
A=/workspace/allusive; VENV=/root/allusive_ft_venv
curl -fsSL https://raw.githubusercontent.com/Cindrime/Affinity/bfc4d70/strumenti/lingue/prepara_motore_lingua.py -o /tmp/prepara_motore_lingua.py || { echo "download fallito"; exit 1; }
"$VENV/bin/python" -c 'import numpy; print("numpy", numpy.__version__)' || exit 1
mkdir -p $A/motore_lingue
for ln in it en es pt fr de; do
  [[ -s $A/vettori_fasttext/$ln.vec ]] || { echo "$ln: manca $ln.vec"; continue; }
  echo "=== $ln $(date -u)"
  nice -n 19 "$VENV/bin/python" /tmp/prepara_motore_lingua.py $A/vettori_fasttext/$ln.vec $A/motore_lingue/$ln 80000 || echo "$ln: ERRORE"
  ls -la $A/motore_lingue/$ln 2>/dev/null; "$VENV/bin/python" -c "import os,sys; d=sys.argv[1]; n=sum(1 for _ in open(d+\"/vocabolario.txt\")); b=os.path.getsize(d+\"/vettori.bin\"); print(\"parole\", n, \"byte\", b, \"byte per parola\", b\/\/max(n,1))" $A/motore_lingue/$ln
done
for ln in it en es pt fr de; do echo "===== controllo $ln"; cat $A/motore_lingue/$ln/controllo.txt 2>/dev/null; done
du -sh $A/motore_lingue
echo "fine $(date -u)"
