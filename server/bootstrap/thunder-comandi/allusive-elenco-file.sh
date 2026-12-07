#!/usr/bin/env bash
# Allusive: sola lettura. Elenca i file di /workspace/allusive (percorso e dimensione) per confrontarli con il backup HF.
set -uo pipefail
cd /workspace/allusive || exit 0
find . -type f -printf '%s\t%P\n' | sort -k2 > /workspace/allusive-elenco.tsv
exec >>/workspace/allusive-detective.log 2>&1
echo "=== elenco file $(date -u): $(wc -l < /workspace/allusive-elenco.tsv) file, $(du -sh /workspace/allusive | cut -f1)"
du -sh /workspace/allusive/* 2>/dev/null | sort -h | tail -15
