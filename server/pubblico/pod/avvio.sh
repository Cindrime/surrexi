#!/bin/bash
# Avvio automatico di Surrexi: da mettere nel "Container Start Command" del pod RunPod.
# Scarica sempre l'ultima versione degli script dal server, poi parte.
mkdir -p /workspace/aehtra/script
cd /workspace/aehtra/script || exit 1
S=${AFFINITY_URL:-https://aehtra.giveme1m.it}
for f in aehtra_avvio.py aehtra_enigmi.py aehtra_addestra.py aehtra_server.py aehtra_voce.py aehtra_adattatore.py aehtra_valuta.py voce_avvia.sh; do
  fonte="$S"
  if [ "$f" = aehtra_server.py ] && [ -n "${RUNPOD_POD_ID:-}" ]; then fonte=https://aehtra.giveme1m.it; fi
  curl -fsSL "$fonte/pod/$f" -o "$f.nuovo" && mv "$f.nuovo" "$f"
done
python3 -c "import fastapi, uvicorn" 2>/dev/null || pip install -q fastapi uvicorn
# Asset del secondo modello sul Worker Surrexi che distribuisce questo avvio.
# La chat classica prosegue anche se i download del secondo motore devono ripartire.
if [ -n "${RUNPOD_POD_ID:-}" ]; then
  (
    for f in surrexi2_proxy_vision.py surrexi2_avvio.sh qwen4-files.tsv; do
      until curl -fsSL --connect-timeout 20 --max-time 90 "https://aehtra.giveme1m.it/pod/$f" -o "$f.nuovo" && mv "$f.nuovo" "$f"; do sleep 15; done
    done
    bash surrexi2_avvio.sh
  ) >> /workspace/aehtra/surrexi2.log 2>&1 &
fi
# Librerie per caricare il modello (su un pod nuovo l'ambiente Python riparte da zero:
# /workspace persiste, i pacchetti installati col pip no, vanno rimessi ogni volta).
# --upgrade su transformers: Qwen3.5 richiede una versione recente (la scheda del
# modello lo segnala esplicitamente), e qui ripartiamo comunque da un ambiente vuoto.
python3 -c "import transformers, accelerate, bitsandbytes, peft, sentencepiece" 2>/dev/null \
  || pip install -q --upgrade transformers accelerate bitsandbytes peft sentencepiece
# La voce di Surrexi (Qwen3-TTS) in un ambiente separato: qwen-tts vuole
# transformers==4.57.3, che romperebbe il modello di Surrexi (Qwen3.5). Gira in
# sottofondo e non rallenta l'avvio della chat; l'ambiente resta in /workspace,
# quindi l'installazione lunga si fa solo la prima volta su ogni pod.
# Voce di Surrexi (2/12/2026, scelta di Andrei: di nuovo accesa). Si spegne con AEHTRA_VOCE=0.
# Durante gli addestramenti lotto.sh la mette in pausa se la memoria non basta e poi la riaccende.
[ "${AEHTRA_VOCE:-1}" = "1" ] && nohup bash voce_avvia.sh >> /workspace/aehtra/voce.log 2>&1 &
# Motore veloce (vLLM) per le prossime accensioni: si installa in sottofondo
# dopo che Surrexi è pronta, insieme al modello compresso per lui. Dal riavvio
# successivo aehtra_server.py lo usa da solo (e torna al motore di prima se
# qualcosa non va).
# 01/12/2026: spento di default (Surrexi usa il modello originale con l'adattatore);
# si riattiva con AEHTRA_MOTORE=vllm.
[ "${AEHTRA_MOTORE:-transformers}" = "vllm" ] && (
  for i in $(seq 1 360); do curl -fs -m 5 http://127.0.0.1:8000/salute | grep -q '"pronto":true' && break; sleep 10; done
  W=/workspace/aehtra/venv-vllm
  if [ ! -x "$W/bin/python" ] || ! "$W/bin/python" -c "import vllm" 2>/dev/null; then
    python3 -m venv "$W" && "$W/bin/pip" install -q -U pip uv && "$W/bin/uv" pip install --python "$W/bin/python" -q vllm hf_transfer
  fi
  HF_HUB_ENABLE_HF_TRANSFER=1 "$W/bin/python" -c "from huggingface_hub import snapshot_download; snapshot_download('${AEHTRA_VLLM_MODELLO:-RedHatAI/Qwen3.5-9B-quantized.w4a16}')" || exit 0
  "$W/bin/python" -c "import vllm" || exit 0
  # Se Surrexi sta ancora usando il motore lento, la si fa ripartire subito con
  # vLLM (un minuto o due di chat ferma, una volta sola per pod) invece di
  # aspettare la prossima accensione. Se vLLM non parte, il server torna da
  # solo al motore di prima.
  if curl -fs -m 5 http://127.0.0.1:8000/salute | grep -q '"motore":"transformers"'; then
    PID=$(pgrep -f 'uvicorn aehtra_server:app' | head -1)
    if [ -n "$PID" ]; then
      ENVS=$(tr '\0' '\n' < /proc/$PID/environ | grep -E '^(MODELLO|ADATTATORE|AFFINITY_TOKEN)=' | tr '\n' ' ')
      kill "$PID"; sleep 6
      cd /workspace/aehtra/script && nohup env $ENVS python3 -m uvicorn aehtra_server:app --host 0.0.0.0 --port 8000 >> /workspace/aehtra/server.log 2>&1 &
      echo "Surrexi riavviata con vLLM"
    fi
  fi
) >> /workspace/aehtra/vllm_installa.log 2>&1 &
# Su un pod nuovo si riprende dal server principale quello che Surrexi ha imparato.
python3 aehtra_adattatore.py scarica >> /workspace/aehtra/avvio.log 2>&1
# 2/12/2026: anche quello degli enigmi di AFFINITY (salvato a parte), se sul server c'è
mkdir -p /workspace/aehtra/adattatori
ADATTATORE=/workspace/aehtra/adattatori/affinity ADATTATORE_C=affinity python3 aehtra_adattatore.py scarica >> /workspace/aehtra/avvio.log 2>&1
# Enigmi di AFFINITY (2/12/2026): servizio a parte, con registro suo. Aspetta da solo che
# Surrexi sia pronta; se si ferma per un errore riparte dopo un minuto. Con ENIGMI_SEPARATI=0
# esce subito e gli enigmi tornano dentro aehtra_avvio.py come prima.
mkdir -p /workspace/aehtra/enigmi
[ "${ENIGMI_SEPARATI:-1}" != "0" ] && (
  while true; do python3 aehtra_enigmi.py; sleep 60; done
) >> /workspace/aehtra/enigmi/enigmi.log 2>&1 &
python3 aehtra_avvio.py >> /workspace/aehtra/avvio.log 2>&1
