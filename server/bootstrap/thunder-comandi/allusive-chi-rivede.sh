#!/usr/bin/env bash
# Sola lettura: c'è sulla macchina qualcosa che riscrive gli enigmi rimandati dall'admin (aehtra_avvio.py)?
exec >>/workspace/allusive-enigmi.log 2>&1
echo "=== chi rivede $(date -u)"
pgrep -af 'aehtra_avvio|enigmi-da-rivedere' | grep -v pgrep || echo "nessun processo aehtra_avvio"
ls -la /workspace/aehtra/script/aehtra_avvio.py /var/lib/surrexi/gestione/aehtra_avvio.py 2>&1 | head -3
crontab -l 2>/dev/null | grep -i aehtra; systemctl list-units --all 2>/dev/null | grep -i -E "aehtra|surrexi" | head
