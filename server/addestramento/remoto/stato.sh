#!/bin/bash
# Sola lettura: a che punto sono preparazione e addestramento.
D=/workspace/mira-addestramento
for f in $D/*.log; do [ -f "$f" ] && { echo "--- $f"; tail -25 "$f"; }; done
du -sh /workspace/cache-huggingface/qwen4-35b-a3b-fp8 2>/dev/null; df -h /workspace | tail -1
nvidia-smi --query-gpu=index,memory.used,memory.total,utilization.gpu --format=csv,noheader
echo "--- fermati"; cat $D/fermati.txt 2>/dev/null; free -g | head -2
ls -la $D/giri 2>/dev/null | tail -10
