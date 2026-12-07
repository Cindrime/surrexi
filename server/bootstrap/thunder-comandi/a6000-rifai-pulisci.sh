#!/usr/bin/env bash
# Toglie il vecchio ciclo di attesa (cercava se stesso) e scrive cosa resta.
pkill -f "a6000-rifai-[a]ttesa" ; sleep 1
{ echo "=== attese $(date -u)"; pgrep -af "[r]ifai_attesa|[r]ifai_enigmi"; } >> /workspace/a6000.log 2>&1
