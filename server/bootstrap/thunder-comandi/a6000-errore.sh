#!/usr/bin/env bash
exec >>/workspace/a6000.log 2>&1
echo "=== errore compilazione $(date -u)"
export PATH=/usr/local/cuda/bin:$PATH
cmake --build /opt/mira/llama-src/build --target llama-server -j 2 2>&1 | grep -E "error|Error|fatal" | head -20 | cut -c1-300
ls /usr/local/cuda/lib64 | head -30 | tr '\n' ' '; echo
