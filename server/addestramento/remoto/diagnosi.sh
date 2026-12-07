#!/bin/bash
D=/workspace/mira-addestramento
ls -la $D/prova/; for f in $D/prova/passi-*; do echo "== $f"; cat $f; done
grep -c "passo" $D/prova/grezzo-*.log; grep -n "passo" $D/prova/grezzo-a100-4096.log | head -5 | cut -c1-300
tail -c 1500 $D/prova/grezzo-a100-4096.log
cat $D/giri/*/passi.jsonl 2>/dev/null | tail -5
