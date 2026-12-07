#!/usr/bin/env bash
# 1) riavvia subito il servizio video con le richieste salvate su disco; 2) aggiorna le immagini quando sono a riposo;
# 3) prova un video completo dall'indirizzo pubblico come il telefono.
set -uo pipefail
raw=https://raw.githubusercontent.com/Cindrime/surrexi/claude/project-thread-49oyw6/server/bootstrap/thunder-comandi
for f in riavvia-video.sh aggiorna-immagini-quando-libero.sh prova-video-completa.sh; do curl -fsSL "$raw/$f" -o /tmp/sv_$f || exit 1; done
bash /tmp/sv_riavvia-video.sh
bash /tmp/sv_aggiorna-immagini-quando-libero.sh &
bash /tmp/sv_prova-video-completa.sh
wait
