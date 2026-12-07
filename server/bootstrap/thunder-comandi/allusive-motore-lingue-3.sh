#!/usr/bin/env bash
# Allusive, motore lingue (rev 58caee9 di Cindrime/Affinity) dal .bin con due pesi dei pezzi di parola, N=80000:
#  PESO_PEZZI=0.25 -> /workspace/allusive/motore_lingue_p25/<xx>;  PESO_PEZZI=0.5 -> /workspace/allusive/motore_lingue_p50/<xx>
# Non tocca llama-server né altre cartelle. Log: /workspace/allusive-motore-lingue-3.log
set -uo pipefail
exec >>/workspace/allusive-motore-lingue-3.log 2>&1
echo "inizio $(date -u)"
A=/workspace/allusive; V=$A/vettori_fasttext; VENV=/root/allusive_ft_venv; S=/tmp/prepara_motore_lingua_3.py
curl -fsSL https://raw.githubusercontent.com/Cindrime/Affinity/58caee9/strumenti/lingue/prepara_motore_lingua.py -o $S || { echo "download fallito"; exit 1; }
for ln in it en es pt fr de; do
  for p in 25 50; do
    echo "=== $ln p$p $(date -u)"
    PESO_PEZZI=0.$p nice -n 19 "$VENV/bin/python" $S $V/$ln.bin $A/motore_lingue_p$p/$ln 80000 || echo "$ln p$p: ERRORE"
  done
done
for ln in it en es pt fr de; do
  for p in 25 50; do echo "===== motore_lingue_p$p/$ln"; cat $A/motore_lingue_p$p/$ln/controllo.txt 2>/dev/null; done
done > /workspace/allusive-motore-controllo-3.txt
echo "fine $(date -u)"
