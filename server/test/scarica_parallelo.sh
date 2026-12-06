#!/usr/bin/env bash
# Prova di scarica_parallelo con un server locale che supporta Range e uno che non lo supporta.
set -u
cd "$(mktemp -d)"
python3 - <<'EOF' &
import http.server, os, re, threading
dati=os.urandom(3_000_017); open('/tmp/_big','wb').write(dati)
class R(http.server.BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_GET(self):
        m=re.match(r'bytes=(\d+)-(\d+)', self.headers.get('Range','')) if self.path=='/range' else None
        b=dati[int(m[1]):int(m[2])+1] if m else dati
        self.send_response(206 if m else 200); self.send_header('Content-Length',str(len(b))); self.end_headers(); self.wfile.write(b)
http.server.ThreadingHTTPServer(('127.0.0.1',8799),R).serve_forever()
EOF
srv=$!; sleep 1
eval "$(sed -n '/^scarica_parallelo() {/,/^}/p' "$1")"
export SURREXI_PARALLELO_MIN=1000
scarica_parallelo http://127.0.0.1:8799/range out 3000017; e1=$?
cmp -s out /tmp/_big && ok1=1 || ok1=0
rm -f out; printf 'abc' > out.3   # pezzo parziale sbagliato più corto: deve riprendere
scarica_parallelo http://127.0.0.1:8799/norange out 3000017; e2=$?
ls out.* 2>/dev/null | wc -l | tr -d ' ' > n2
kill $srv
echo "range:esito=$e1 uguale=$ok1 | senza-range:esito=$e2 pezzi-rimasti=$(cat n2)"
[[ $e1 == 0 && $ok1 == 1 && $e2 == 2 && $(cat n2) == 0 ]]
