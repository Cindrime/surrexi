#!/usr/bin/env bash
# Motore di inferenza per testo e foto. Non avvia processi di addestramento.
set -euo pipefail
script_dir=$(cd "$(dirname "$0")" && pwd)
root=${SURREXI2_DIR:-/workspace/surrexi2-qwen4}
mkdir -p "$root"
cd "$root"
exec 9>.avvio-duale.lock
flock -n 9 || exit 0

# Lascia caricare il primo modello e il suo adattatore prima di occupare disco e GPU
# (su una macchina solo per Mira, Surrexi risulta «disattivata» e si parte subito).
until curl --fail --silent --max-time 5 http://127.0.0.1:8000/salute |
  python3 -c 'import json,sys; j=json.load(sys.stdin); sys.exit(not (j.get("pronto") is True or j.get("disattivata") is True))' 2>/dev/null; do
  sleep 10
done

# Strati di Mira sulla GPU: tutti se c'è posto (solo Mira, oppure almeno 30 GB liberi
# dopo che Surrexi si è caricata), altrimenti 10 come prima per lasciare memoria a Surrexi.
strati_gpu() {
  if [[ ${SURREXI_MODELLI:-entrambe} == mira ]]; then echo 999; return; fi
  local libera
  libera=$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -dc 0-9)
  if [[ -n $libera ]] && (( libera >= 30000 )); then echo 999; else echo 10; fi
}

revision=06c1bf24df22f0045948928730f4ac8169a81f30
runtime=1579b02545274244eb159d204218d8dfab37baf0
base="https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/$revision"
verifica() { printf '%s  %s\n' "$1" "$2" | sha256sum --status -c -; }
prepara() {
  local sha size nome partial needed=0 free
  local missing=()
  while read -r sha size nome; do
    if [[ -f "$nome" ]] && verifica "$sha" "$nome"; then continue; fi
    partial=$(stat -c %s -- "$nome.part" 2>/dev/null || echo 0)
    if ((partial > size)); then rm -f -- "$nome.part"; partial=0; fi
    needed=$((needed + size - partial))
    missing+=("$sha $nome")
  done < "$script_dir/qwen4-files.tsv"
  free=$(df -B1 --output=avail . | tail -1)
  if ((needed > free)); then
    echo "Spazio insufficiente per Qwen4: servono altri $((needed - free)) byte." >&2
    return 1
  fi
  local file
  for file in "${missing[@]}"; do
    read -r sha nome <<< "$file"
    if ! curl -fL --connect-timeout 20 --retry 3 -C - -o "$nome.part" "$base/$nome"; then
      # Alcuni mirror non accettano Range (o il parziale era già completo).
      if [[ -f "$nome.part" ]] && verifica "$sha" "$nome.part"; then
        mv -- "$nome.part" "$nome" || return 1
        continue
      fi
      curl -fL --connect-timeout 20 --retry 2 -o "$nome.part" "$base/$nome" || return 1
    fi
    if ! verifica "$sha" "$nome.part"; then
      rm -f -- "$nome.part"
      return 1
    fi
    mv -- "$nome.part" "$nome" || return 1
  done
  # Directory distinte da quelle usate da eventuali installazioni manuali.
  local src="$root/runtime-$runtime"
  if [[ ! -d "$src/.git" ]]; then git init -q "$src" || return 1; fi
  if [[ "$(git -C "$src" rev-parse --verify HEAD 2>/dev/null)" != "$runtime" ]]; then
    git -C "$src" fetch --depth 1 https://github.com/ggml-org/llama.cpp.git "$runtime" &&
      git -C "$src" checkout --detach FETCH_HEAD || return 1
  fi
  export PATH="/usr/local/cuda/bin:$PATH"
  if ! command -v cmake >/dev/null; then
    local tools="$root/build-tools"
    [[ -x "$tools/bin/cmake" ]] || {
      python3 -m venv "$tools" && "$tools/bin/pip" install 'cmake>=3.24,<4' || return 1
    }
    export PATH="$tools/bin:$PATH"
  fi
  local backends=(cpu)
  if command -v nvcc >/dev/null && command -v nvidia-smi >/dev/null; then backends=(cuda cpu); fi
  local backend build
  for backend in "${backends[@]}"; do
    build="$src/build-$backend"
    # Copia dei programmi già compilati fuori dai sorgenti: entra nel backup su Hugging Face,
    # così una macchina nuova la ripristina e non ricompila (20-40 minuti).
    local pronti="$root/llama-$runtime-$backend"
    if [[ -x "$pronti/llama-server" ]] && LD_LIBRARY_PATH="$pronti" timeout 20 "$pronti/llama-server" --version >/dev/null 2>&1; then
      bin="$pronti/llama-server"; export LD_LIBRARY_PATH="$pronti${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      layers=0; [[ "$backend" == cuda ]] && layers=$(strati_gpu)
      return 0
    fi
    local opts=(-DGGML_CUDA=OFF)
    # Architetture delle GPU usate (A100, A6000/A40/3090, L4/4090, H100): la copia vale su tutte.
    if [[ "$backend" == cuda ]]; then opts=(-DGGML_CUDA=ON "-DCMAKE_CUDA_ARCHITECTURES=80;86;89;90"); fi
    if [[ ! -x "$build/bin/llama-server" ]]; then
      cmake -S "$src" -B "$build" -DCMAKE_BUILD_TYPE=Release -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_OPENSSL=OFF "${opts[@]}" &&
        cmake --build "$build" --target llama-server -j "$(nproc)" || continue
    fi
    rm -rf "$pronti.tmp" && cp -a "$build/bin" "$pronti.tmp" && rm -rf "$pronti" && mv "$pronti.tmp" "$pronti" || true
    bin="$build/bin/llama-server"
    layers=0
    if [[ "$backend" == cuda ]]; then layers=$(strati_gpu); fi
    return 0
  done
  return 1
}
until prepara; do echo "Preparazione Qwen4 incompleta. Riprovo tra 60 secondi." >&2; sleep 60; done

args=(-m Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf --mmproj mmproj-Qwen4-35B-A3B-Q8_0.gguf
      --host 127.0.0.1 --port 8086 --alias Qwen4-35B-A3B -c 16384 -t 6 --parallel 1)
# Una sola istanza per testo e visione, per lasciare memoria a Surrexi.
while true; do
  if (( layers > 0 )); then
    "$bin" "${args[@]}" -ngl "$layers" || layers=0
  else
    "$bin" "${args[@]}" -ngl 0 --no-mmproj-offload || true
  fi
  sleep 15
done
