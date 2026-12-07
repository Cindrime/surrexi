#!/usr/bin/env bash
exec >>/workspace/a6000.log 2>&1
echo "=== progresso $(date -u)"
b=/opt/mira/llama-src/build
echo "oggetti cuda: $(find $b/ggml/src/ggml-cuda -name '*.o' | wc -l) su $(find /opt/mira/llama-src/ggml/src/ggml-cuda -name '*.cu' | wc -l) file .cu"
pgrep -c nvcc; pgrep -c cicc; uptime
ls -la $b/bin 2>/dev/null | tail -3
