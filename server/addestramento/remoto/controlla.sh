#!/bin/bash
D=/workspace/mira-addestramento
CUDA_VISIBLE_DEVICES="" nice -n 15 $D/venv/bin/python $D/codice/remoto/controlla_etichette.py $D/giri/a100-001/addestra.jsonl 2>&1 | grep "==" | sed 's/token/tk/g' | cut -c1-400
