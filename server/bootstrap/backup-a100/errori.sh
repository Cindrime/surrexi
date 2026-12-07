#!/usr/bin/env bash
# Solo lettura: errori del backup nel registro di sistema (l'agente scrive lì, non in /workspace/archivio.log).
set +e
echo "=== ora $(date -u)"
journalctl -u surrexi-thunder --no-pager -o short-iso --since '2026-12-07 04:30' 2>/dev/null | grep -a -E 'Archivio in attesa|Error|error|429|Traceback|commit|surrexi job' | grep -v -i -E 'token|bearer' | cut -c1-400 > /tmp/err.txt
wc -l /tmp/err.txt
echo "--- primi"; head -n 15 /tmp/err.txt
echo "--- conteggio per tipo"; sed -E 's/^[^ ]+ [^ ]+ [^ ]+ //' /tmp/err.txt | cut -c1-120 | sort | uniq -c | sort -rn | head -15
echo "--- ultimi"; tail -n 15 /tmp/err.txt
echo "--- ultime righe registro agente"; journalctl -u surrexi-thunder --no-pager -o short-iso -n 400 | grep -a -v -E 'surrexi2/|GET /|POST /|llama|slot|srv |que ' | tail -n 40 | cut -c1-300
echo "--- file grandi cambiati dopo 05:00 UTC"; find /workspace -xdev -newermt '2026-12-07 05:00' -type f -size +50M -not -path '*/cache-huggingface/*' -printf '%TY-%Tm-%Td %TH:%TM %s %p\n' 2>/dev/null | sort | tail -n 25
echo "--- dimensioni"; du -sh /workspace/* 2>/dev/null | sort -h | tail -n 15
