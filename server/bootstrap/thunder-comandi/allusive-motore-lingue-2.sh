#!/usr/bin/env bash
# Allusive, motore lingue (rev 7613dde di Cindrime/Affinity): per ogni lingua due giri, N=80000
#  (1) dal .vec  -> /workspace/allusive/motore_lingue/<xx>        (vettori completi, per il confronto)
#  (2) dal .bin  -> /workspace/allusive/motore_lingue_senza/<xx>  (solo il vettore proprio, senza sottoparole)
# Non tocca llama-server né altre cartelle. Log: /workspace/allusive-motore-lingue-2.log
set -uo pipefail
exec >>/workspace/allusive-motore-lingue-2.log 2>&1
echo "inizio $(date -u)"
A=/workspace/allusive; V=$A/vettori_fasttext; VENV=/root/allusive_ft_venv; S=/tmp/prepara_motore_lingua_2.py
curl -fsSL https://raw.githubusercontent.com/Cindrime/Affinity/7613dde/strumenti/lingue/prepara_motore_lingua.py -o $S || { echo "download fallito"; exit 1; }
"$VENV/bin/python" -c 'import numpy, fasttext; print("numpy e fasttext ok")' || exit 1
for ln in it en es pt fr de; do
  echo "=== $ln vec $(date -u)"
  nice -n 19 "$VENV/bin/python" $S $V/$ln.vec $A/motore_lingue/$ln 80000 || echo "$ln vec: ERRORE"
  echo "=== $ln bin $(date -u)"
  nice -n 19 "$VENV/bin/python" $S $V/$ln.bin $A/motore_lingue_senza/$ln 80000 || echo "$ln bin: ERRORE"
done
for ln in it en es pt fr de; do
  for t in motore_lingue motore_lingue_senza; do echo "===== $t/$ln"; cat $A/$t/$ln/controllo.txt 2>/dev/null; done
done > /tmp/motore-controllo-2.txt
cp /tmp/motore-controllo-2.txt /workspace/allusive-motore-controllo-2.txt
echo "fine $(date -u)"
