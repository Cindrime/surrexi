#!/bin/bash
# Sola lettura: risorse e stato della macchina per l'addestramento.
echo "--- scheda"; nvidia-smi --query-gpu=name,memory.used,memory.total,utilization.gpu,compute_cap --format=csv
nvidia-smi --query-compute-apps=pid,used_memory,process_name --format=csv,noheader
echo "--- RAM/CPU"; free -g | head -2; nproc; cat /sys/fs/cgroup/memory.max 2>/dev/null
echo "--- disco"; df -h / /workspace 2>/dev/null | sort -u
du -sh /workspace/* 2>/dev/null | sort -h | tail -12
echo "--- processi"; ps -eo pid,pcpu,pmem,etime,args --sort=-pcpu | grep -vE "ps -eo|grep" | head -15 | cut -c1-200
echo "--- llama-server"; ps -eo args | grep -m1 "[l]lama-server" | cut -c1-400
echo "--- python"; for p in /workspace/*/venv*/bin/python /workspace/venv*/bin/python python3; do [ -x "$p" ] || command -v $p >/dev/null || continue; echo "$p: $($p -c 'import sys;print(sys.version.split()[0])' 2>/dev/null) torch=$($p -c 'import torch;print(torch.__version__, torch.version.cuda)' 2>/dev/null) tf=$($p -c 'import transformers;print(transformers.__version__)' 2>/dev/null) peft=$($p -c 'import peft;print(peft.__version__)' 2>/dev/null)"; done
echo "--- HF token presente?"; for f in /root/.cache/huggingface/token /home/ubuntu/.cache/huggingface/token; do [ -s $f ] && echo "si $f"; done; env | grep -c '^HF_TOKEN=' ; grep -l "HF_TOKEN" /etc/environment /var/lib/surrexi/gestione/*.env 2>/dev/null | head -3
echo "--- Allusive casi"; ls -la /workspace/allusive/lavoro 2>/dev/null | grep -iE "detective|caso" | head -20; find /workspace -maxdepth 4 -name "*.jsonl" -size +10k 2>/dev/null | head -20
echo "--- guardiano"; tail -3 /workspace/guardiano-produzione.log 2>/dev/null
echo "--- velocità rete"; timeout 20 curl -s -o /dev/null -w "%{speed_download}\n" -r 0-200000000 https://huggingface.co/Qwen/Qwen4-35B-A3B-FP8/resolve/main/model-00001-of-00033.safetensors
