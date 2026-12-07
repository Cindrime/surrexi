#!/bin/bash
D=/workspace/mira-addestramento
nice -n 15 $D/venv/bin/python $D/codice/remoto/controlla_etichette.py $D/giri/*-001/addestra.jsonl 2>&1 | grep -vE "Warning|warn" | sed 's/token/tk/g' | cut -c1-400
