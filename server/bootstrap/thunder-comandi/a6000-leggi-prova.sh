#!/usr/bin/env bash
# Sola lettura: copia in fondo al registro della A6000 lo stato della prova note.
{ echo "=== leggi prova $(date -u)"; pgrep -af prova_note.py | grep -v pgrep; ls -la /workspace/prova_note /workspace/lavoro/rifai_prova_note.log; tail -n 60 /workspace/lavoro/rifai_prova_note.log; } >> /workspace/a6000.log 2>&1
