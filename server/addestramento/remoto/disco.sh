#!/bin/bash
df -h / /workspace /tmp | sed 's/token/tk/g'
du -xsh /workspace/cache-huggingface/* /workspace/cache-huggingface/.[!.]* 2>/dev/null | sort -h | tail -15
du -xsh /workspace/video/* /workspace/aehtra/* /workspace/surrexi2-qwen4/* 2>/dev/null | sort -h | tail -15
du -xsh /root/.cache/* /home/*/.cache/* /tmp/* 2>/dev/null | sort -h | tail -8
cat /workspace/mira-addestramento/video-modelli-tolti.txt | head -20
