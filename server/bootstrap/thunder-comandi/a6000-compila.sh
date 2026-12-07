#!/usr/bin/env bash
# A6000 solo enigmi (7/12/2026): il llama-server copiato dalla A100 dà «Illegal instruction» (compilato per
# la CPU della A100). Ferma il vecchio avvio, compila llama.cpp qui (solo scheda sm86, senza istruzioni
# specifiche della CPU) e rilancia a6000-enigmi.sh aggiornato. Log: /workspace/a6000.log
exec >>/workspace/a6000.log 2>&1
echo "=== compila $(date -u)"
for p in $(ps -eo pid,args | awk '$2=="bash" && $3=="/opt/mira/a6000-enigmi.sh" {print $1}'); do kill "$p"; done
sleep 2
for p in $(ps -eo pid,args | awk '$2 ~ /llama-server$/ {print $1}'); do kill "$p"; done
for p in $(ps -eo pid,args | awk '$2=="python3" && ($3=="enigmi_v2.py" || $3=="rifai_enigmi.py") {print $1}'); do kill "$p"; done
export DEBIAN_FRONTEND=noninteractive
t0=$(date +%s)
if ! command -v nvcc >/dev/null && [ ! -x /usr/local/cuda/bin/nvcc ]; then
  curl -fsSL -o /tmp/keyring.deb https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/cuda-keyring_1.1-1_all.deb && dpkg -i /tmp/keyring.deb
  apt-get update -qq
  apt-get install -y -qq cuda-nvcc-12-8 cuda-cudart-dev-12-8 libcublas-dev-12-8 cmake git build-essential >/dev/null || echo "installazione CUDA fallita"
  ln -sfn /usr/local/cuda-12.8 /usr/local/cuda
fi
apt-get install -y -qq cuda-nvml-dev-12-8 >/dev/null || echo "nvml non installata"  # ggml-cuda.cu vuole nvml.h
echo "CUDA pronta in $(( $(date +%s) - t0 )) s"; /usr/local/cuda/bin/nvcc --version | tail -2
RT=1579b02545274244eb159d204218d8dfab37baf0
src=/opt/mira/llama-src
if [ ! -d $src/.git ]; then git init -q $src && git -C $src fetch -q --depth 1 https://github.com/ggml-org/llama.cpp.git $RT && git -C $src checkout -q --detach FETCH_HEAD; fi
export PATH=/usr/local/cuda/bin:$PATH
cmake -S $src -B $src/build -DCMAKE_BUILD_TYPE=Release -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_CURL=OFF \
  -DGGML_NATIVE=OFF -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=86 >/dev/null && cmake --build $src/build --target llama-server -j "$(nproc)" 2>&1 | tail -3
rm -rf /opt/mira/llama-sm86 && cp -a $src/build/bin /opt/mira/llama-sm86
echo "compilato in $(( $(date +%s) - t0 )) s"
LD_LIBRARY_PATH=/opt/mira/llama-sm86:/usr/local/cuda/lib64 /opt/mira/llama-sm86/llama-server --version 2>&1 | tail -2
curl -fsSL -o /opt/mira/a6000-enigmi.sh https://raw.githubusercontent.com/Cindrime/surrexi/claude/project-thread-49oyw6/server/bootstrap/a6000/a6000-enigmi.sh
nohup setsid bash /opt/mira/a6000-enigmi.sh "84-90 90-95 95-101 101-106" "153-160 160-167 167-173 173-179" >/dev/null 2>&1 < /dev/null &
echo "rilanciato $(date -u)"
