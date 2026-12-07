#!/usr/bin/env bash
# Ferma il ciclo orario degli esempi HF (durante l addestramento non deve girare nulla). Solo pkill.
P=$(pgrep -f "esempi-hf-[c]iclo" | tr "\n" " "); [ -n "$P" ] && kill $P
echo "=== esempi HF fermato $(date -u): $P" >> /workspace/esempi-fermo.log
