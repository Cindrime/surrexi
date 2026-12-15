#!/usr/bin/env bash
# Motore di inferenza per testo e foto. Non avvia processi di addestramento.
set -euo pipefail
script_dir=$(cd "$(dirname "$0")" && pwd)
root=${SURREXI2_DIR:-/workspace/surrexi2-qwen4}
mkdir -p "$root"
cd "$root"
exec 9>.avvio-duale.lock
flock -n 9 || exit 0

# Memoria per significato (CPU, cartella /workspace/mira-significato): parte da sola in
# sottofondo e non aspetta Qwen4. Se manca lo script, Mira funziona come prima.
# Spenta nel profilo «lavori» di Thunder (solo Mira per enigmi e casi): MIRA_SIGNIFICATO=0.
if [[ ${MIRA_SIGNIFICATO:-1} == 1 && -f "$script_dir/surrexi2_significato.sh" ]]; then
  nohup bash "$script_dir/surrexi2_significato.sh" >/dev/null 2>&1 &
fi

# Ambiente Python separato per i calcoli di Mira (surrexi2_calcolo.py): pandas e
# numpy fuori dal Python del server, preparati in sottofondo una volta sola.
calcolo=${SURREXI2_CALCOLO_VENV:-/workspace/aehtra/venv-calcolo}
if ! "$calcolo/bin/python3" -c 'import pandas, numpy, openpyxl' 2>/dev/null; then
  ( nice -n 19 python3 -m venv "$calcolo" && nice -n 19 "$calcolo/bin/pip" install -q pandas numpy openpyxl ) >>/workspace/aehtra/calcolo.log 2>&1 &
fi

# Lascia caricare il primo modello e il suo adattatore prima di occupare disco e GPU
# (su una macchina solo per Mira, Surrexi risulta «disattivata» e si parte subito).
until curl --fail --silent --max-time 5 http://127.0.0.1:8000/salute |
  python3 -c 'import json,sys; j=json.load(sys.stdin); sys.exit(not (j.get("pronto") is True or j.get("disattivata") is True))' 2>/dev/null; do
  sleep 10
done

# Strati di Mira sulla GPU: tutti (dal 15/12/2026 sulla macchina c'è solo Mira).
strati_gpu() { echo 999; }

revision=06c1bf24df22f0045948928730f4ac8169a81f30
runtime=1579b02545274244eb159d204218d8dfab37baf0
base="https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/$revision"
verifica() { printf '%s  %s\n' "$1" "$2" | sha256sum --status -c -; }
# File grandi in 8 pezzi scaricati insieme: un solo collegamento si fermava a 17-40 MB/s.
# Ogni pezzo riprende da dove era arrivato; se qualcosa non torna si usa il download classico.
scarica_parallelo() {
  local url=$1 out=$2 size=$3 n=8 i inizio fine atteso pid
  local pids=()
  (( size >= ${SURREXI_PARALLELO_MIN:-1073741824} )) || return 2
  for ((i = 0; i < n; i++)); do
    inizio=$((size * i / n)); fine=$((size * (i + 1) / n - 1))
    atteso=$((fine - inizio + 1))
    local parte="$out.$i"
    local gia; gia=$(stat -c %s -- "$parte" 2>/dev/null || echo 0)
    # Più grande del previsto: il server ignora i pezzi (Range) → download classico.
    if ((gia > atteso)); then rm -f -- "$out".[0-9]; return 2; fi
    if ((gia < atteso)); then
      curl -fsSL --connect-timeout 20 --retry 5 -r "$((inizio + gia))-$fine" "$url" >> "$parte" & pids+=($!)
    fi
  done
  for pid in "${pids[@]}"; do wait "$pid" || return 1; done
  for ((i = 0; i < n; i++)); do
    inizio=$((size * i / n)); fine=$((size * (i + 1) / n - 1))
    local avuti; avuti=$(stat -c %s -- "$out.$i" 2>/dev/null || echo 0)
    if ((avuti > fine - inizio + 1)); then rm -f -- "$out".[0-9]; return 2; fi
    ((avuti == fine - inizio + 1)) || return 1
  done
  rm -f -- "$out"
  for ((i = 0; i < n; i++)); do cat -- "$out.$i" >> "$out" && rm -f -- "$out.$i" || return 1; done
}
installa_cuda() {
  [[ -x /usr/local/cuda/bin/nvcc && -f /usr/local/cuda/include/nvml.h ]] && return 0
  local v; v=$(. /etc/os-release && echo "${VERSION_ID//./}")
  curl -fsSL --retry 3 -o /tmp/cuda-keyring.deb "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu$v/x86_64/cuda-keyring_1.1-1_all.deb" &&
    dpkg -i /tmp/cuda-keyring.deb >/dev/null && apt-get update -qq &&
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq cuda-nvcc-12-8 cuda-cudart-dev-12-8 libcublas-dev-12-8 cuda-nvml-dev-12-8 >/dev/null &&
    ln -sfn /usr/local/cuda-12.8 /usr/local/cuda && [[ -x /usr/local/cuda/bin/nvcc && -f /usr/local/cuda/include/nvml.h ]]
}
prepara() {
  local sha size nome partial needed=0 free
  local missing=()
  while read -r sha size nome; do
    if [[ -f "$nome" ]] && verifica "$sha" "$nome"; then continue; fi
    # Disco di rete già usato per Mira: il modello può stare nelle cartelle di una vecchia
    # installazione. Si riusa (con controllo sha256) invece di riscaricare 33 GB.
    local altro trovato=0
    for altro in /workspace/mira/modello /workspace/mira /workspace/mira-addestramento/attivo; do
      if [[ -f "$altro/$nome" && "$(stat -c %s -- "$altro/$nome" 2>/dev/null)" == "$size" ]] && verifica "$sha" "$altro/$nome"; then
        rm -f -- "$nome"; ln -s -- "$altro/$nome" "$nome" && trovato=1 && break
      fi
    done
    ((trovato)) && continue
    partial=$(stat -c %s -- "$nome.part" 2>/dev/null || echo 0)
    if ((partial > size)); then rm -f -- "$nome.part"; partial=0; fi
    needed=$((needed + size - partial))
    missing+=("$sha $nome $size")
  done < "$script_dir/qwen4-files.tsv"
  free=$(df -B1 --output=avail . | tail -1)
  if ((needed > free)); then
    echo "Spazio insufficiente per Qwen4: servono altri $((needed - free)) byte." >&2
    return 1
  fi
  local file
  for file in "${missing[@]}"; do
    read -r sha nome size <<< "$file"
    local esito=0
    scarica_parallelo "$base/$nome" "$nome.part" "$size" || esito=$?
    if ((esito == 0)); then
      if verifica "$sha" "$nome.part"; then mv -- "$nome.part" "$nome" || return 1; continue; fi
      rm -f -- "$nome.part"; return 1
    fi
    # 1 = rete interrotta: i pezzi restano e al prossimo giro si riprende da lì.
    ((esito == 1)) && return 1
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
  # Thunder (6/12/2026): l'immagine è Ubuntu 22.04 senza CUDA toolkit, e il programma compilato su
  # RunPod (Ubuntu 24.04, CUDA 13) non parte. Si installa nvcc dal repository NVIDIA e si compila
  # solo per la scheda presente (circa 15-20 minuti la prima volta; poi la copia entra nel backup).
  local suffisso=""
  if [[ -n ${SURREXI_THUNDER_PATH:-} ]] && command -v nvidia-smi >/dev/null; then
    installa_cuda || return 1
    suffisso="-sm$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -1 | tr -dc 0-9)"
  fi
  if ! command -v cmake >/dev/null; then
    local tools="$root/build-tools"
    [[ -x "$tools/bin/cmake" ]] || {
      python3 -m venv "$tools" && "$tools/bin/pip" install 'cmake>=3.24,<4' || return 1
    }
    export PATH="$tools/bin:$PATH"
  fi
  local backends=(cpu)
  if command -v nvcc >/dev/null && command -v nvidia-smi >/dev/null; then backends=(cuda cpu); fi
  # Su Thunder con la GPU Mira non deve mai finire sulla CPU: meglio riprovare la compilazione.
  if [[ -n $suffisso ]]; then backends=(cuda); fi
  local backend build
  for backend in "${backends[@]}"; do
    build="$src/build-$backend"
    # Copia dei programmi già compilati fuori dai sorgenti: entra nel backup su Hugging Face,
    # così una macchina nuova la ripristina e non ricompila (20-40 minuti).
    local pronti="$root/llama-$runtime-$backend$suffisso"
    # Hugging Face non conserva i permessi: dopo il ripristino il programma non era
    # più eseguibile e la macchina ricompilava tutto (10-40 minuti).
    [[ -f "$pronti/llama-server" ]] && chmod +x -- "$pronti"/llama-* 2>/dev/null
    if [[ -x "$pronti/llama-server" ]] && LD_LIBRARY_PATH="$pronti" timeout 20 "$pronti/llama-server" --version >/dev/null 2>&1; then
      bin="$pronti/llama-server"; export LD_LIBRARY_PATH="$pronti${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      layers=0; [[ "$backend" == cuda ]] && layers=$(strati_gpu)
      return 0
    fi
    local opts=(-DGGML_CUDA=OFF)
    # Architetture delle GPU usate (A100, A6000/A40/3090, L4/4090, H100): la copia vale su tutte.
    if [[ "$backend" == cuda ]]; then opts=(-DGGML_CUDA=ON "-DCMAKE_CUDA_ARCHITECTURES=80;86;89;90"); fi
    if [[ "$backend" == cuda && -n $suffisso ]]; then opts=(-DGGML_CUDA=ON "-DCMAKE_CUDA_ARCHITECTURES=${suffisso#-sm}"); build="$build$suffisso"; fi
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

# Su RunPod: un posto solo da 16k (come sempre). Sulla scheda grande di Thunder
# (profilo «grande», deciso da inferenza.sh) più posti, così Mira non aspetta dietro
# Detective ed enigmi, e un contesto più lungo per ciascuno. llama-server divide -c tra i posti.
# Nel profilo «lavori» (Thunder con scheda da 48 GB, solo Mira) tre posti da 16k.
posti=1; contesto=16384
case ${SURREXI_PROFILO:-normale} in
  grande) posti=${MIRA_POSTI:-4}; contesto=$(( ${MIRA_CONTESTO_POSTO:-32768} * posti )) ;;
  lavori) posti=${MIRA_POSTI:-3}; contesto=$(( ${MIRA_CONTESTO_POSTO:-16384} * posti )) ;;
esac
args=(-m Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf --mmproj mmproj-Qwen4-35B-A3B-Q8_0.gguf
      --host 127.0.0.1 --port 8086 --alias Qwen4-35B-A3B -c "$contesto" -t 6 --parallel "$posti")
# INIZIO-ADATTATORE
# Adattatore di Mira: dal 15/12/2026 Mira parte SEMPRE con l'adattatore g9 (megatron8), scelta di Andrei.
# Ordine: file g9 già presente sul disco con md5 giusto -> altrimenti scarico da Hugging Face (solo se c'è la chiave
# HF_TOKEN nell'ambiente) -> altrimenti Mira base, e il motivo resta nel registro (surrexi2.log) e in
# /workspace/aehtra/mira-adattatore.json (letto da /salute). La chiave non viene mai scritta nei registri.
# MIRA_ADATTATORE=base spegne l'adattatore (prove); MIRA_LORA=<file.gguf> ne indica un altro, solo se approvato (vedi sotto).
G9_NOME=mira-lora-g9-megatron8.gguf
G9_MD5=${MIRA_G9_MD5:-eef5aa85c635ed2e55d5deec5e8c24c7}   # le variabili servono solo alle prove
G9_DIM=${MIRA_G9_DIM:-50167136}
G9_PERCORSO="resolve/main/mira-addestramento/megatron8-20261215/gguf_a40/$G9_NOME"
stato_lora() { # $1 = esito (g9|base|altro), $2 = nota
  mkdir -p /workspace/aehtra 2>/dev/null
  printf '{"adattatore":"%s","nota":"%s","md5":"%s"}\n' "$1" "$2" "$G9_MD5" > /workspace/aehtra/mira-adattatore.json 2>/dev/null || true
  echo "Adattatore di Mira: $1 — $2" >&2
}
g9_valido() { [[ -s $1 ]] && [[ "$(stat -c %s "$1" 2>/dev/null)" == "$G9_DIM" ]] && [[ "$(md5sum "$1" | cut -d' ' -f1)" == "$G9_MD5" ]]; }
trova_g9() {
  local f
  for f in /workspace/mira-addestramento/attivo/$G9_NOME /workspace/mira/$G9_NOME /workspace/mira-addestramento/$G9_NOME "$root/$G9_NOME"; do
    if g9_valido "$f"; then G9_FILE=$f; return 0; fi
  done
  local token=${HF_TOKEN:-${HUGGING_FACE_HUB_TOKEN:-}}
  if [[ -z $token ]]; then G9_MOTIVO="file g9 non sul disco e nessuna chiave Hugging Face nell'ambiente"; return 1; fi
  mkdir -p "$root" && f="$root/$G9_NOME"
  # La chiave passa da un file di configurazione temporaneo: non compare tra i processi né nei registri.
  # Si prova prima il dataset indicato dal server (HF_REPO), poi quello che contiene g9 di default.
  local repo
  for repo in ${HF_REPO:-} Kokkob/surrexi-macchine; do
    if curl -fsSL --retry 3 --connect-timeout 20 -K <(printf 'header = "Authorization: Bearer %s"\n' "$token") -o "$f.tmp" "https://huggingface.co/datasets/$repo/$G9_PERCORSO" 2>/dev/null &&
       g9_valido "$f.tmp"; then
      mv -f "$f.tmp" "$f"; G9_FILE=$f; return 0
    fi
    rm -f "$f.tmp"
  done
  rm -f "$f.tmp"; G9_MOTIVO="scarico di g9 da Hugging Face non riuscito o md5 diverso da $G9_MD5"; return 1
}
if [[ ${MIRA_ADATTATORE:-g9} == base ]]; then
  stato_lora base "spento con MIRA_ADATTATORE=base"
elif [[ -n ${MIRA_LORA:-} ]]; then
  if [[ -s $MIRA_LORA && -s $MIRA_LORA.approvato ]] && [[ "$(sha256sum "$MIRA_LORA" | cut -d' ' -f1)" == "$(cut -d' ' -f1 "$MIRA_LORA.approvato")" ]]; then
    args+=(--lora "$MIRA_LORA"); stato_lora altro "$MIRA_LORA"
  else stato_lora base "MIRA_LORA non approvato"; fi
else
  G9_FILE=""; G9_MOTIVO=""
  if trova_g9; then args+=(--lora "$G9_FILE"); stato_lora g9 "attivo da $G9_FILE"
  else stato_lora base "ATTENZIONE Mira parte senza g9: $G9_MOTIVO"; fi
fi
# FINE-ADATTATORE
# Una sola istanza per testo e visione, per lasciare memoria a Surrexi.
while true; do
  if (( layers > 0 )); then
    "$bin" "${args[@]}" -ngl "$layers" || layers=0
  else
    "$bin" "${args[@]}" -ngl 0 --no-mmproj-offload || true
  fi
  sleep 15
done
