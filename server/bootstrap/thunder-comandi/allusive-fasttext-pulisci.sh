#!/usr/bin/env bash
# fastText Allusive: toglie il segno tecnico </s> (fine frase) da tutti i .vec e _frequenze.tsv, ovunque si trovi
# (il primo giro guardava solo la seconda riga e ha pulito solo it e de). Sostituisce i file in modo sicuro. Log: allusive-fasttext.log
set -uo pipefail
exec >>/workspace/allusive-fasttext.log 2>&1
echo "=== pulizia </s> $(date -u)"
V=/workspace/allusive/vettori_fasttext
for ln in it en es pt fr de; do
  [[ -f $V/$ln.vec ]] || continue
  nice -n 19 python3 - "$V/$ln" <<'PY'
import os, sys
b = sys.argv[1]
righe = 0; tolte = 0
with open(b + ".vec") as f, open(b + ".vec.nuovo", "w") as g:
    n, d = f.readline().split()
    corpo = []
    for r in f:
        if r.startswith("</s> "):
            tolte += 1; continue
        corpo.append(r)
    g.write("%d %s\n" % (len(corpo), d)); g.writelines(corpo)
os.replace(b + ".vec.nuovo", b + ".vec")
with open(b + "_frequenze.tsv") as f, open(b + "_frequenze.tsv.nuovo", "w") as g:
    for r in f:
        if not r.startswith("</s>\t"):
            g.write(r)
os.replace(b + "_frequenze.tsv.nuovo", b + "_frequenze.tsv")
print(b, "tolte", tolte, "| prime parole:", open(b + "_frequenze.tsv").readline().strip())
PY
done
echo "fine pulizia $(date -u)"
