#!/bin/bash
D=/workspace/mira-addestramento
tail -8 $D/fondi_e_converti.sh.log 2>/dev/null | sed 's/token/tk/g' | cut -c1-250
grep -E "giro [0-9]+:|RIFACCIO|giro [0-9]+ su" $D/riparti7.sh.log | sed 's/token/tk/g' | tail -4 | cut -c1-330
for g in $(ls -d $D/giri/* | tail -2); do echo "== $g"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -1; done
