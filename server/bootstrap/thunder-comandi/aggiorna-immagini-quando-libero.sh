#!/usr/bin/env bash
# Aggiorna mira_immagini.py (FLUX cede la VRAM a un video in attesa) e riavvia il servizio immagini (8020)
# SOLO quando è a riposo da almeno 60 s, per non perdere immagini in coda di altri lavori. Attende al massimo 45 min.
set -uo pipefail
exec >>/workspace/flux/log/aggiorna.log 2>&1
echo "inizio $(date -u)"
rev=2b2404732cfb9097caf70fb30ae6a0cb6fb9011d
curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod/mira_immagini.py" -o /tmp/mira_immagini.py || exit 1
python3 -m py_compile /tmp/mira_immagini.py || exit 1
for i in $(seq 540); do
  ok=$(curl -s -m 3 127.0.0.1:8020/stato | python3 -c 'import json,sys,time; s=json.load(sys.stdin); print(int(not s.get("in_attesa_gpu") and time.time()-s.get("ultimo_uso",0)>60))' 2>/dev/null)
  [[ $ok == 1 ]] && break; sleep 5
done
echo "a riposo (giro $i) $(date -u)"
cp -f /tmp/mira_immagini.py /workspace/flux/app/mira_immagini.py
cp -f /tmp/mira_immagini.py /workspace/aehtra/script/mira_immagini.py
pid=$(ss -ltnp | sed -n 's/.*:8020 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 6
cd /workspace/flux/app
U2NET_HOME=/workspace/flux/modelli/rembg FLUX_CORE=2 HF_HUB_OFFLINE=1 OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_immagini:app --host 127.0.0.1 --port 8020 \
  >> /workspace/flux/log/servizio.log 2>&1 < /dev/null &
for i in $(seq 30); do curl -sf -m 3 127.0.0.1:8020/stato && break; sleep 2; done; echo
grep -c _riprendi_coda /workspace/flux/app/mira_immagini.py
echo "fine $(date -u)"
