#!/usr/bin/env bash
# A100: avvia il ciclo orario degli esempi verso Hugging Face (privato). Log nel registro enigmi.
pkill -f "esempi-hf-[c]iclo" ; sleep 1
pid=$(pgrep -f archivio-agent.py | head -1)
export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
cp /tmp/esempi-hf-ciclo.sh /workspace/esempi-hf-ciclo.sh
nohup setsid bash /workspace/esempi-hf-ciclo.sh /workspace/allusive/lavoro a100 /var/lib/surrexi/gestione/venv/bin/python \
  /workspace/allusive-enigmi.log >/dev/null 2>&1 < /dev/null &
echo "=== esempi HF ciclo avviato $(date -u)" >> /workspace/allusive-enigmi.log
