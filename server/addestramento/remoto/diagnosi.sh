#!/bin/bash
D=/workspace/mira-addestramento
$D/venv/bin/pip install -q py-spy 2>&1 | grep -v notice
for p in $(pgrep -f "codice/addestra_mira.py" | tail -1); do
  echo "pid $p cpu: $(ps -o pcpu=,etime= -p $p)"; tr '\0' '\n' < /proc/$p/environ | grep -E "^MAX_TOKEN|^DATI|^PROVA"
  timeout 60 $D/venv/bin/py-spy dump --pid $p 2>&1 | grep -vE "^\s*$" | head -45 | cut -c1-200
done
for f in $(ls -t $D/giri/*/addestra.log $D/prova/grezzo-*.log 2>/dev/null | head -2); do echo "=== $f $(stat -c %y $f)"; grep -vE "Fetching|^\s*$|FP8 quantized|use_cache|warn" $f | tail -6 | cut -c1-250; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader; uptime
