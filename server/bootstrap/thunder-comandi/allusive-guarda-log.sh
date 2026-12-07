#!/usr/bin/env bash
# Allusive: sola lettura. Copia nel log le ultime righe dei registri dei casi e lo stato di Mira.
exec >>/workspace/allusive-detective.log 2>&1
echo "=== guarda log $(date -u)"
cd /workspace/allusive/lavoro || exit 0
for f in v10.log v11.log; do echo "--- $f"; tail -n 12 $f 2>/dev/null | cut -c1-300; done
echo "--- Mira slot"; curl -s -m 5 127.0.0.1:8086/slots | python3 -c "import json,sys; print([ (s.get('id'), s.get('is_processing')) for s in json.load(sys.stdin)])" 2>&1 | head -2
echo "=== guarda log fine"
