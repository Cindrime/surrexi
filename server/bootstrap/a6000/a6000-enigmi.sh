#!/usr/bin/env bash
# Macchina Thunder con RTX A6000 SOLO per gli enigmi v2 di Allusive (Andrei 7/12/2026).
# Niente gateway, niente video: un llama-server di Mira per ogni scheda (4 posti da 16k)
# e 4 lavori enigmi_v2 per scheda. Motore e librerie CUDA arrivano copiati dalla A100 in /opt/mira.
# Uso: sudo nohup bash a6000-enigmi.sh "GRUPPI_GPU0" "GRUPPI_GPU1" &   (gruppi «DA-A DA-A ...»)
set -uo pipefail
exec >>/workspace/a6000.log 2>&1
echo "=== avvio $(date -u)"
G0=${1:-}; G1=${2:-}
COMMIT=91b7fa6b2b663d2069940390204a3d532aa5da4d
REV=06c1bf24df22f0045948928730f4ac8169a81f30
SALTA="orbita,falegname,pescatore,costellazione,nebulosa,supernova,tramonto,origami,ritratto,affresco,bradipo,metronomo,unicorno"
nvidia-smi | head -4
mkdir -p /workspace/modello /workspace/lavoro
export DEBIAN_FRONTEND=noninteractive
update-ca-certificates >/dev/null 2>&1; apt-get update -qq; apt-get install -y -qq aria2 ca-certificates >/dev/null
cd /workspace/modello
t0=$(date +%s)
while IFS=$'\t' read -r sha size nome; do
  [[ $nome == mmproj* ]] && continue
  if [[ -f $nome ]] && [[ $(stat -c %s "$nome") == "$size" ]]; then continue; fi
  aria2c -q -x 16 -s 16 -k 64M --file-allocation=none -d /workspace/modello -o "$nome" \
    "https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/$REV/$nome" || echo "download fallito: $nome"
done < /opt/mira/qwen4-files.tsv
echo "modello scaricato in $(( $(date +%s) - t0 )) s"; ls -la /workspace/modello
while IFS=$'\t' read -r sha size nome; do
  [[ $nome == mmproj* ]] && continue
  printf '%s  %s\n' "$sha" "$nome" | sha256sum -c - || echo "ATTENZIONE: $nome non torna"
done < /opt/mira/qwen4-files.tsv
# motore compilato qui (a6000-compila.sh): quello della A100 usa istruzioni della sua CPU («Illegal instruction»)
bin=/opt/mira/llama-sm86
export LD_LIBRARY_PATH=$bin:/usr/local/cuda/lib64:/opt/mira/cudalib
for g in 0 1; do
  ( while true; do
      CUDA_VISIBLE_DEVICES=$g "$bin/llama-server" -m /workspace/modello/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf \
        --host 127.0.0.1 --port $((8086 + g)) --alias Qwen4-35B-A3B -c 65536 --parallel 4 -t 3 -ngl 999 \
        >> /workspace/llama-gpu$g.log 2>&1
      echo "llama gpu$g uscito $(date -u)"; sleep 15
    done ) &
done
for i in $(seq 1 120); do
  ok=0; for g in 0 1; do curl -sf -m 3 127.0.0.1:$((8086 + g))/health >/dev/null && ok=$((ok + 1)); done
  [[ $ok == 2 ]] && break; sleep 10
done
echo "llama pronti: $ok su 2 dopo $(( $(date +%s) - t0 )) s dall'inizio del download $(date -u)"
tail -n 5 /workspace/llama-gpu0.log | cut -c1-200
cd /workspace/lavoro
R=https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT
curl -sfL -o enigmi_v2.py "$R/strumenti/mira/enigmi_v2.py"
curl -sfL -o enigmi_v2_resoconto.py "$R/strumenti/mira/enigmi_v2_resoconto.py"
curl -sfL -o rifai_enigmi.py "$R/strumenti/mira/rifai_enigmi.py"
curl -sfL -o parole_nuove.json "https://raw.githubusercontent.com/Cindrime/Affinity/main/strumenti/enigmi_nuovi/parole_nuove.json"
set -a; . /etc/allusive-enigmi.env; set +a
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
lavori=()
k=0  # prima i rimandati dall'admin («Rifai», Andrei 7/12), divisi tra gli 8 posti; poi le parole nuove
for g in 0 1; do
  [[ $g == 0 ]] && GR=$G0 || GR=$G1
  for r in $GR; do
    DA=${r%-*}; A=${r#*-}; N=$(printf '%03d-%03d' "$DA" "$A")
    echo "--- gpu$g gruppo $N $(date -u)"
    ( MIRA_URL=http://127.0.0.1:$((8086 + g))/v1/chat/completions ENIGMI_V2_VELOCE=1 RIFAI_PARTE=$k/8 \
        ENIGMI_V2_AVANZAMENTO=rifai_avanzamento_$k.json python3 rifai_enigmi.py >> rifai_$k.log 2>&1
      MIRA_URL=http://127.0.0.1:$((8086 + g))/v1/chat/completions ENIGMI_V2_VELOCE=1 ENIGMI_V2_SALTA="$SALTA" \
        ENIGMI_V2_AVANZAMENTO=enigmi_v2_avanzamento_$N.json INVIA=1 \
        python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_$N.json "$DA" "$A" > enigmi_v2_prod_$N.log 2>&1
      python3 enigmi_v2_resoconto.py enigmi_v2_prod_$N.json enigmi_v2_prod_$N.md
      echo "gruppo $N finito $(date -u)" ) &
    lavori+=($!); k=$((k + 1)); sleep 5
  done
done
wait "${lavori[@]}"
echo "=== tutti i gruppi finiti $(date -u)"
