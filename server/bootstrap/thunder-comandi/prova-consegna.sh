#!/usr/bin/env bash
# Prova un'immagine vera: prima direttamente sul gateway (127.0.0.1:8000), poi dall'indirizzo pubblico
# Thunder che usa il server. Misura tempi e dimensioni. Log in /workspace/prova-consegna.log.
set -uo pipefail
exec >>/workspace/prova-consegna.log 2>&1
echo "=== prova $(date -u)"
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
TOK=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
echo "token presente: ${#TOK} caratteri"
free -g | head -2; curl -s -m 5 127.0.0.1:8020/stato; echo
prova() {  # $1 base url, $2 etichetta
  local corpo='{"prompt":"a red fox in the snow, photo","riscrivi":false,"larghezza":768,"altezza":768}' t0=$(date +%s) i
  for i in $(seq 30); do
    curl -s -m 200 -o /tmp/r.json -w "$2 http=%{http_code} byte=%{size_download} tempo=%{time_total}s\n" \
      -H "x-surrexi2-token: $TOK" -H 'content-type: application/json' -d "$corpo" "$1/v1/surrexi2/immagini"
    lav=$(python3 -c 'import json;d=json.load(open("/tmp/r.json"));print(d.get("lavoro") or "")' 2>/dev/null)
    [[ -z $lav ]] && break
    corpo="{\"lavoro\":\"$lav\"}"; sleep 10
  done
  echo "$2 totale $(( $(date +%s) - t0 ))s"; head -c 300 /tmp/r.json | grep -v '"immagine"' ; echo
}
prova http://127.0.0.1:8000 locale
prova https://5qbvdn14-8000.thundercompute.net pubblico
curl -s -m 5 127.0.0.1:8020/stato; echo
tail -n 15 /workspace/flux/log/servizio.log 2>/dev/null | grep -v 'GET /stato' | cut -c1-250
echo "fine $(date -u)"
