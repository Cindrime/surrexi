#!/usr/bin/env bash
# Allusive (chat enigmi e casi Detective): verifica in sola lettura dopo lo spostamento su Thunder.
# Controlla file in /workspace/allusive, Mira su 127.0.0.1:8086, Python, token del gioco (solo se c'è, mai il valore),
# accesso a GitHub raw e installazione del correttore (fuori da /workspace). Non cancella e non riavvia nulla.
# Log: /workspace/allusive-verifica.log
set -uo pipefail
exec >>/workspace/allusive-verifica.log 2>&1
echo "=== verifica $(date -u)"
cd /workspace/allusive/lavoro 2>/dev/null || { echo "MANCA /workspace/allusive/lavoro"; exit 0; }
echo "--- file principali"
for f in parole_comuni_tutte.json detective_v4_caso3.json caso_en.json vocabolario_gioco.txt lessico_ita.txt lessico_eng.txt \
         vocabolario_leipzig_it.txt detective_v3.py detective_v4.py detective_en.py correttore.py esporta_v4.py; do
  if [[ -f $f ]]; then echo "ok   $f $(du -h "$f" | cut -f1)"; else echo "MANCA $f"; fi
done
du -sh /workspace/allusive/* 2>/dev/null
echo "--- python"; python3 --version; python3 -c "import json, urllib.request; print('moduli ok')"
echo "--- Mira"
curl -s -m 5 http://127.0.0.1:8086/health; echo
curl -s -m 5 http://127.0.0.1:8086/slots | python3 -c "import json,sys; d=json.load(sys.stdin); print('posti', len(d), 'occupati', sum(1 for s in d if s.get('is_processing')))" 2>&1
python3 - <<'PY'
import json, time, urllib.request
t = time.time()
corpo = {"model": "Qwen4-35B-A3B", "messages": [{"role": "user", "content": "Rispondi solo con la parola: pronto"}],
         "max_tokens": 20, "chat_template_kwargs": {"enable_thinking": False}}
r = urllib.request.Request("http://127.0.0.1:8086/v1/chat/completions", data=json.dumps(corpo).encode(), headers={"content-type": "application/json"})
try:
    d = json.load(urllib.request.urlopen(r, timeout=120))
    print("Mira risponde:", d["choices"][0]["message"]["content"].strip()[:60], "in %.1f s" % (time.time() - t))
except Exception as ex:
    print("Mira NON risponde:", repr(ex)[:200])
PY
echo "--- token del gioco (solo presenza)"
[[ -n "${AFFINITY_TOKEN:-}" ]] && echo "AFFINITY_TOKEN nell'ambiente: ${#AFFINITY_TOKEN} caratteri" || echo "AFFINITY_TOKEN non nell'ambiente dello script"
for p in $(pgrep -f 'uvicorn aehtra_server' | head -1); do
  n=$(tr '\0' '\n' < /proc/$p/environ | sed -n 's/^AFFINITY_TOKEN=//p' | wc -c); echo "AFFINITY_TOKEN nel server Surrexi: $((n>0 ? n-1 : 0)) caratteri"
done
grep -l "AFFINITY_TOKEN" /var/lib/surrexi/gestione/* /etc/environment 2>/dev/null | head -3
echo "--- GitHub raw"
curl -s -o /dev/null -w "raw.githubusercontent.com %{http_code}\n" -m 15 https://raw.githubusercontent.com/Cindrime/Affinity/prova/mira-enigmi/strumenti/mira/correttore.py
echo "--- server del gioco"
curl -s -o /dev/null -w "affinity workers.dev %{http_code}\n" -m 15 -A AllusivePod/1.0 https://affinity.sascau1607.workers.dev/api/casi
echo "--- correttore (installazione automatica, fuori da /workspace)"
timeout 300 python3 correttore.py "Contava i soldi alle cinque e quinze." 2>&1 | tail -4
du -sh /root/.cache/allusive_lt 2>/dev/null
echo "--- risorse"; free -g | head -2; nproc; nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader
echo "fine $(date -u)"
