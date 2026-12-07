#!/usr/bin/env bash
# Allusive: dopo l'addestramento fastText (allusive-fasttext.sh), per ogni lingua scrive
#  - <lingua>.vec            vettori in formato testo di fastText (intestazione «parole dimensioni», parole in ordine di frequenza)
#  - <lingua>_frequenze.tsv  parola<TAB>conteggio, in ordine di frequenza (conteggi sul corpus usato per l'addestramento)
#  - CREDITI.txt             fonte e licenze da riportare nei Crediti
# in /workspace/allusive/vettori_fasttext. Non cancella nulla. Log: /workspace/allusive-fasttext.log (stesso del training).
set -uo pipefail
exec >>/workspace/allusive-fasttext.log 2>&1
V=/workspace/allusive/vettori_fasttext; VENV=/root/allusive_ft_venv
echo "=== esportazione .vec in attesa $(date -u)"
for i in $(seq 480); do   # al massimo 4 ore
  if ! pgrep -f 'allusive-fasttext.sh|allusive-fasttext-addestra' >/dev/null && [[ -f $V/de.bin || -n $(grep -l '^fine ' /workspace/allusive-fasttext.log) ]]; then break; fi
  sleep 30
done
echo "=== esportazione .vec $(date -u)"
for ln in it en es pt fr de; do
  [[ -f $V/$ln.bin ]] || { echo "$ln: manca il modello"; continue; }
  [[ -s $V/$ln.vec ]] && { echo "$ln: .vec già presente"; continue; }
  nice -n 19 "$VENV/bin/python" - "$V/$ln.bin" "$V/$ln" <<'PY'
import sys, fasttext
m = fasttext.load_model(sys.argv[1]); out = sys.argv[2]
parole, freq = m.get_words(include_freq=True)            # già in ordine di frequenza decrescente
coppie = sorted(zip(parole, freq), key=lambda x: -x[1])
with open(out + ".vec.parziale", "w") as f:
    f.write("%d %d\n" % (len(coppie), m.get_dimension()))
    for w, _ in coppie:
        f.write(w + " " + " ".join("%.5f" % x for x in m.get_word_vector(w)) + "\n")
with open(out + "_frequenze.tsv", "w") as f:
    for w, c in coppie:
        f.write("%s\t%d\n" % (w, c))
import os; os.replace(out + ".vec.parziale", out + ".vec")
print(out, "parole", len(coppie), "prime 10:", " ".join(w for w, _ in coppie[:10]))
PY
  ls -la "$V/$ln.vec" "$V/${ln}_frequenze.tsv" 2>/dev/null
done
cat > $V/CREDITI.txt <<'TXT'
Vettori di parole di Allusive (vettori_fasttext)

Programma: fastText (Facebook Research), licenza MIT — https://github.com/facebookresearch/fastText
I vettori sono stati addestrati da noi: NON sono i vettori pre-addestrati di fastText (quelli hanno licenza CC BY-SA e non sono usati).

Testi di addestramento: Leipzig Corpora Collection, corpora «news 2023, 1M frasi» per italiano, inglese, spagnolo,
portoghese, francese e tedesco (ita_news_2023_1M, eng_news_2023_1M, spa_news_2023_1M, por_news_2023_1M,
fra_news_2023_1M, deu_news_2023_1M), scaricati da https://wortschatz.uni-leipzig.de/en/download.
Licenza dei corpora scaricabili: Creative Commons Attribution (CC BY), come da https://wortschatz.uni-leipzig.de/en/usage
(la pagina non indica il numero di versione della licenza). Le frasi non sono incluse nel gioco: si usano solo vettori e frequenze.

Citazione richiesta dal progetto:
Dirk Goldhahn, Thomas Eckart, Uwe Quasthoff (2012): Building Large Monolingual Dictionaries at the Leipzig Corpora Collection:
From 100 to 200 Languages. In: Proceedings of the Eighth International Conference on Language Resources and Evaluation (LREC'12).
Per corpus, es.: Leipzig Corpora Collection (2023): Italian news corpus based on material from 2023. Leipzig Corpora Collection.
Dataset. https://corpora.uni-leipzig.de?corpusId=ita_news_2023
TXT
du -sh $V
echo "fine esportazione $(date -u)"
