#!/bin/bash
# Ordine di Andrei: la A6000 finisce il giro in corso e non ne parte un altro (file STOP), poi copia e chiusura.
D=/workspace/mira-addestramento
touch $D/STOP; echo "STOP messo $(date -u +%T)"
du -sh /workspace/* /workspace/.[!.]* 2>/dev/null | sort -h | tail -25
du -sh $D/* 2>/dev/null | sort -h | tail -12
ls /opt /root 2>/dev/null | head; df -h /workspace | tail -1
