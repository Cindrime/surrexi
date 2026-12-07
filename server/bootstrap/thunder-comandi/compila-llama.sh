#!/usr/bin/env bash
# Una tantum sulla prima A100 (6/12/2026): installa CUDA e compila llama.cpp per la scheda, nella
# cartella che il nuovo surrexi2_avvio.sh cerca (llama-<runtime>-cuda-smNN). Log in /workspace/compila-llama.log.
set -euo pipefail
exec >>/workspace/compila-llama.log 2>&1
echo "inizio $(date -u)"
# Lo snapshot surrexi-duale-v1 ha lasciato file di sistema vuoti (es. libarchive, librhash): si
# reinstallano i pacchetti che li contengono, altrimenti cmake e altri programmi non partono.
if [[ ! -e /var/lib/surrexi/.riparato ]]; then
vuoti=$(find /usr /lib /etc -xdev -type f -size 0 2>/dev/null || true)
pacchetti=$(for f in $vuoti; do dpkg -S "$f" 2>/dev/null; done | grep -v '^diversion' | sed 's/: .*//' | tr ',' '\n' | tr -d ' ' | sed 's/:amd64$//' | sort -u | grep -E '^[a-z0-9][a-z0-9.+-]+$' || true)
echo "file vuoti: $(echo "$vuoti" | grep -c . || true); pacchetti da reinstallare: $(echo $pacchetti)"
pacchetti="$pacchetti build-essential make gcc g++ cpp binutils libc6-dev libstdc++-12-dev"
if [[ -n $pacchetti ]]; then rm -rf /var/lib/apt/lists/*; apt-get update -qq; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --reinstall -o Dpkg::Options::=--force-confnew $pacchetti; fi
echo "reinstallati: $(date -u)"; touch /var/lib/surrexi/.riparato
fi
root=/workspace/surrexi2-qwen4; runtime=1579b02545274244eb159d204218d8dfab37baf0
v=$(. /etc/os-release && echo "${VERSION_ID//./}")
if [[ ! -f /usr/local/cuda/include/nvml.h ]]; then
  curl -fsSL --retry 3 -o /tmp/cuda-keyring.deb "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu$v/x86_64/cuda-keyring_1.1-1_all.deb"
  dpkg -i /tmp/cuda-keyring.deb; apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq cuda-nvcc-12-8 cuda-cudart-dev-12-8 libcublas-dev-12-8 cuda-nvml-dev-12-8
  ln -sfn /usr/local/cuda-12.8 /usr/local/cuda
fi
export PATH=/usr/local/cuda/bin:$PATH
sm=$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader | head -1 | tr -dc 0-9)
src=$root/runtime-$runtime; build=$src/build-cuda-sm$sm; pronti=$root/llama-$runtime-cuda-sm$sm
rm -rf "$build"
cmake -S "$src" -B "$build" -DCMAKE_BUILD_TYPE=Release -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_OPENSSL=OFF -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=$sm
nice -n 5 cmake --build "$build" --target llama-server -j "$(nproc)"
rm -rf "$pronti.tmp" && cp -a "$build/bin" "$pronti.tmp" && rm -rf "$pronti" && mv "$pronti.tmp" "$pronti"
LD_LIBRARY_PATH=$pronti "$pronti/llama-server" --version
echo "fine $(date -u)"
