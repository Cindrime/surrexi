#!/bin/bash
D=/workspace/mira-addestramento
grep -E "fondo|mira-lora|rror" $D/fondi_e_converti.sh.log | tail -6 | cut -c1-300
cat $D/da-xzhedmzm/giri/a6000-002/valutazione.json 2>/dev/null | tr -d '\n '; echo
grep -E "giro [0-9]+:" $D/riparti7.sh.log | tail -1 | sed 's/token/tk/g' | cut -c1-330
