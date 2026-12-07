#!/usr/bin/env bash
# A6000: riceve il token HF su stdin, lo salva in /etc/allusive-enigmi.env (root 600), prepara python con
# huggingface_hub e avvia il ciclo orario degli esempi enigmi. Dopo un minuto stampa il primo esito.
set -e
t=$(cat); f=/etc/allusive-enigmi.env
sed -i '/^HF_TOKEN=/d' $f; echo "HF_TOKEN=$t" >> $f; chmod 600 $f
cp /tmp/esempi-hf-ciclo.sh /workspace/esempi-hf-ciclo.sh
if [ ! -x /opt/hfvenv/bin/python ]; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-venv >/dev/null
  python3 -m venv /opt/hfvenv && /opt/hfvenv/bin/pip install -q huggingface_hub
fi
pkill -f "esempi-hf-[c]iclo" || true
set -a; . $f; set +a
nohup setsid bash /workspace/esempi-hf-ciclo.sh /workspace/lavoro a6000 /opt/hfvenv/bin/python /workspace/a6000.log >/dev/null 2>&1 < /dev/null &
sleep 90; grep "esempi HF" /workspace/a6000.log | tail -3
