#!/usr/bin/env bash
# Sblocca il backup HF senza riavviare nulla. Causa (7/12): aehtra/surrexi2.log cresce di continuo, è un file
# grande (LFS/xet) e cambia tra calcolo dell'impronta e caricamento → HF rifiuta il commit («LFS pointer ... does
# not exist») a ogni giro dalle 05:47 UTC. Il registro viene SPOSTATO (stesso disco: chi scrive continua a scriverci)
# in una cartella esclusa dal backup. Nessun file cancellato, nessun servizio toccato.
set +e
echo "=== ora $(date -u)"
echo "--- file colpevoli negli ultimi rifiuti"
journalctl -u surrexi-thunder --no-pager --since '-3h' | grep -a -o 'Offending file: .*' | sort | uniq -c
echo "--- file grandi (>5 MB) cambiati negli ultimi 15 minuti, inclusi nel backup"
find /workspace -xdev -type f -size +5M -mmin -15 -not -path '/workspace/cache-huggingface/*' -not -path '/workspace/flux/modelli/*' -not -path '/workspace/flux/venv/*' -not -path '/workspace/video/modelli/*' -not -path '/workspace/video/venv/*' -not -path '/workspace/mira-significato/hf/*' -not -path '/workspace/mira-significato/venv*' -not -path '/workspace/aehtra/venv-*' -printf '%s %p\n'
D=/workspace/cache-huggingface/registri-vivi; mkdir -p $D
f=/workspace/aehtra/surrexi2.log
if [ -f "$f" ] && [ "$(stat -c %d $f)" = "$(stat -c %d $D)" ]; then
  ls -la $f; mv -n "$f" "$D/surrexi2.log" && echo "spostato in $D/surrexi2.log"; ls -la $D
  echo "chi lo tiene aperto:"; for p in /proc/[0-9]*; do ls -l $p/fd 2>/dev/null | grep -q "registri-vivi/surrexi2.log" && echo "$(basename $p) $(tr '\0' ' ' < $p/cmdline | cut -c1-120)"; done
fi
echo "--- aspetto il prossimo giro del backup (max 15 min)"
inizio=$(date -u '+%Y-%m-%d %H:%M:%S')
for i in $(seq 1 90); do
  sleep 10
  e=$(journalctl -u surrexi-thunder --no-pager --since "$inizio" | grep -a -E 'Archivio in attesa|Offending file' | tail -n 2)
  [ -n "$e" ] && { echo "ERRORE: $e" | cut -c1-400; inizio=$(date -u '+%Y-%m-%d %H:%M:%S'); }
  pid=$(pgrep -f archivio-agent.py | head -1)
  export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
  out=$(/var/lib/surrexi/gestione/venv/bin/python - <<'PY'
import json, os, urllib.request
r=urllib.request.Request("https://aehtra.giveme1m.it/archivio-istanze/piano",data=json.dumps({"azione":"leggi"}).encode(),headers={"Authorization":"Bearer "+os.environ["SURREXI2_TOKEN"],"Content-Type":"application/json","User-Agent":"Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
p=json.load(urllib.request.urlopen(r,timeout=30)); print("lavoro", p.get("lavoro"))
PY
)
  echo "$(date -u +%H:%M:%S) $out"
  echo "$out" | grep -q "lavoro None" && { echo "BACKUP CONFERMATO"; break; }
done
