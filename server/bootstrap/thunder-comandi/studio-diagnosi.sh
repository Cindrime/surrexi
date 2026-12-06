#!/usr/bin/env bash
# Sola lettura: come girano immagini (8020) e gateway (8000) sulla A100, per aggiornarli senza toccare Mira.
set +e
echo "--- GPU"; nvidia-smi --query-gpu=memory.total,memory.used --format=csv
echo "--- porte"; ss -ltnp | grep -E ':(8000|8020|8021|8086|8092) '
for p in 8000 8020; do
  pid=$(ss -ltnp | sed -n "s/.*:$p .*pid=\([0-9]*\).*/\1/p" | head -1)
  echo "--- $p pid=$pid"; [[ -n $pid ]] || continue
  tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-300; echo
  echo "cwd: $(readlink /proc/$pid/cwd)"
  pp=$(ps -o ppid= -p $pid | tr -d ' '); echo "padre $pp: $(ps -o args= -p $pp | cut -c1-200)"
  grep -a -o -E '(SURREXI|FLUX|HF|U2NET)[A-Z_]*=[^ ]{0,80}' /proc/$pid/environ | tr '\0' '\n' | grep -v -i token | head -20
done
echo "--- flux"; ls /workspace/flux /workspace/flux/app /workspace/flux/modelli 2>&1 | head -30
/workspace/flux/venv/bin/python3 -c 'import rembg, onnxruntime; print("rembg", rembg.__version__ if hasattr(rembg,"__version__") else "ok")' 2>&1 | tail -1
ls -la /workspace/flux/modelli/rembg 2>&1 | head
/workspace/flux/venv/bin/python3 -c 'import diffusers; print("diffusers", diffusers.__version__); from diffusers import FluxImg2ImgPipeline; print("img2img ok")' 2>&1 | tail -2
curl -s -m 5 127.0.0.1:8020/stato; echo
echo "--- gateway file"; for d in /workspace/aehtra/script /var/lib/surrexi/gestione /opt/surrexi; do ls -la $d/surrexi2_proxy_vision.py $d/mira_immagini.py 2>/dev/null; done
grep -c '"base"' /workspace/aehtra/script/surrexi2_proxy_vision.py 2>/dev/null
echo "--- chi rilancia"; systemctl list-units --no-pager | grep -i surrexi; pgrep -af 'archivio|inferenza|immagini_avvia' | cut -c1-200
grep -n -E '8020|immagini_avvia|uvicorn' /var/lib/surrexi/gestione/inferenza.sh 2>/dev/null | head -20
echo "--- log immagini"; tail -n 15 /workspace/flux/log/servizio.log 2>/dev/null | cut -c1-200
