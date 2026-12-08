#!/bin/bash
cd / && du -xsch --exclude=workspace/modello --exclude=workspace/cache-huggingface --exclude=workspace/mira-addestramento/venv --exclude='*.gguf' --exclude='optimizer*' workspace $(ls -d opt/mira 2>/dev/null) | tail -3
D=/workspace/mira-addestramento; tail -n1 $D/giri/a100-022/passi.jsonl 2>/dev/null | sed 's/token/tk/g'; tail -n3 $D/rifai-022.sh.log 2>/dev/null; df -h /workspace | tail -1
