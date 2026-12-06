#!/usr/bin/env bash
# Allusive: vettori fastText NOSTRI (programma fastText = licenza MIT) addestrati sulle frasi Leipzig news 2023 (CC BY,
# citazione), una lingua alla volta, a priorità bassa e con 4 thread, solo processore. Aspetta che finisca la traduzione
# Detective in corso. Non tocca né cancella i vettori esistenti: scrive in /workspace/allusive/vettori_fasttext.
# Le frasi si scaricano in streaming (niente archivi salvati). Log: /workspace/allusive-fasttext.log
set -uo pipefail
exec >>/workspace/allusive-fasttext.log 2>&1
echo "=== avvio $(date -u)"
A=/workspace/allusive; F=$A/fonti/leipzig_frasi; V=$A/vettori_fasttext; VENV=/root/allusive_ft_venv
mkdir -p "$F" "$V"
if pgrep -f 'allusive-fasttext-addestra' >/dev/null; then echo "già in corso, esco"; exit 0; fi
# 1) aspetta la fine del lavoro Detective (al massimo 2 ore)
for i in $(seq 240); do
  pgrep -f 'detective_en.py|detective_v4.py parole' >/dev/null || break
  sleep 30
done
echo "Detective libero $(date -u)"
# 2) fastText (MIT) in un ambiente a parte, fuori da /workspace
if [[ ! -x $VENV/bin/python ]]; then python3 -m venv "$VENV" && "$VENV/bin/pip" -q install --upgrade pip; fi
"$VENV/bin/python" -c "import fasttext" 2>/dev/null || "$VENV/bin/pip" -q install fasttext-wheel numpy || "$VENV/bin/pip" -q install fasttext numpy
"$VENV/bin/python" -c "import fasttext; print('fasttext pronto')" || { echo "installazione fastText non riuscita"; exit 0; }
cat > /root/allusive-fasttext-addestra.py <<'PY'
import re, sys, time, fasttext
lingua, frasi, uscita = sys.argv[1], sys.argv[2], sys.argv[3]
corpus = "/root/ft_corpus_%s.txt" % lingua   # fuori da /workspace, si toglie alla fine
n = 0
with open(frasi, encoding="utf-8", errors="ignore") as f, open(corpus, "w") as g:
    for riga in f:
        testo = riga.split("\t", 1)[-1].lower()
        parole = re.findall(r"[a-zà-öø-ÿß]+", testo)   # gli apostrofi separano: «l'animale» -> l animale
        if len(parole) > 3:
            g.write(" ".join(parole) + "\n"); n += 1
t = time.time()
m = fasttext.train_unsupervised(corpus, model="skipgram", dim=150, minCount=3, minn=3, maxn=6, epoch=5, thread=4, bucket=500000)
m.save_model(uscita + ".bin")
print(lingua, "frasi", n, "parole", len(m.words), "minuti %.1f" % ((time.time() - t) / 60))
prove = {"it": ["cane", "casco", "melanzana", "lucchetto", "faro", "melanzane"], "en": ["dog", "helmet", "eggplant", "padlock", "lighthouse"],
         "es": ["perro", "casco", "berenjena", "faro"], "pt": ["cachorro", "capacete", "berinjela", "farol"],
         "fr": ["chien", "casque", "aubergine", "phare"], "de": ["hund", "helm", "aubergine", "leuchtturm"]}
for w in prove.get(lingua, []):
    nota = "" if w in m.words else " (parola mai vista: vettore dai pezzi)"
    print("  %s%s -> %s" % (w, nota, ", ".join(x for _, x in m.get_nearest_neighbors(w, k=6))))
import os
os.remove(corpus)
PY
# 3) una lingua alla volta
for l in ita:it eng:en spa:es por:pt fra:fr deu:de; do
  sigla=${l%%:*}; ln=${l##*:}
  [[ -f $V/$ln.bin ]] && { echo "$ln già fatto"; continue; }
  if [[ ! -s $F/$ln.txt ]]; then
    echo "scarico frasi $ln $(date -u)"
    curl -sfL --retry 3 "https://downloads.wortschatz-leipzig.de/corpora/${sigla}_news_2023_1M.tar.gz" \
      | tar -xzO --wildcards '*-sentences.txt' > "$F/$ln.txt.parziale" && mv "$F/$ln.txt.parziale" "$F/$ln.txt"
    wc -l "$F/$ln.txt" 2>/dev/null || { echo "download $ln non riuscito"; continue; }
  fi
  echo "addestro $ln $(date -u)"
  nice -n 19 "$VENV/bin/python" /root/allusive-fasttext-addestra.py "$ln" "$F/$ln.txt" "$V/$ln" allusive-fasttext-addestra
  ls -la "$V/$ln.bin" 2>/dev/null
  free -g | head -2 | tail -1
done
du -sh "$V" "$F"
echo "fine $(date -u)"
