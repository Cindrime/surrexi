#!/bin/bash
D=/workspace/mira-addestramento
for p in $(pgrep -f "remoto/ciclo.sh"); do tr '\0' '\n' < /proc/$p/environ | grep -E "MAX_TOKEN|MACCHINA|DATASET"; done
$D/venv/bin/pip install -q pyarrow 2>&1 | grep -v notice; $D/venv/bin/python -c "import pyarrow; print('pyarrow', pyarrow.__version__)"
for g in $D/giri/*; do echo "--- $g"; cat $g/dati.log | grep -vE "^\s*$" | tail -12 | cut -c1-200; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
