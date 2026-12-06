#!/bin/bash
# Addestramento su Thunder Compute (3/12/2026).
# La chat di Surrexi resta su RunPod: qui si addestra soltanto, poi l'adattatore va sul server
# (aehtra.giveme1m.it) e il pod di RunPod lo riprende alla prossima accensione.
# Uso, sull'istanza Thunder:
#   curl -fsSL https://aehtra.giveme1m.it/pod/thunder.sh -o thunder.sh && bash thunder.sh
S=${AFFINITY_URL:-https://aehtra.giveme1m.it}
B=/workspace/aehtra
echo
echo "=== Addestramento di Surrexi su Thunder ==="
echo
# 1. la chiave del server: la scrive Andrei, non si vede mentre la scrivi
if [ -z "$AFFINITY_TOKEN" ]; then
  read -r -s -p "Incolla la chiave admin (AFFINITY_TOKEN) e premi Invio: " AFFINITY_TOKEN; echo
fi
[ -n "$AFFINITY_TOKEN" ] || { echo "Chiave vuota: mi fermo."; exit 1; }
export AFFINITY_TOKEN
# 2. cosa addestrare
echo
echo "Cosa vuoi addestrare?"
echo "  1 = la chat di Surrexi"
echo "  2 = gli enigmi di AFFINITY"
read -r -p "Scrivi 1 oppure 2 e premi Invio: " SCELTA
case "$SCELTA" in
  1) BERSAGLIO=aethra ;;
  2) BERSAGLIO=affinity ;;
  *) echo "Scelta non valida: mi fermo."; exit 1 ;;
esac
# 2b. quanti giri (ogni esempio viene letto 1 o 2 volte): 1 giro = circa meta' tempo e meta' costo
echo
echo "Quanti giri vuoi fare? (ogni esempio viene imparato 1 o 2 volte)"
echo "  1 = piu' veloce (circa meta' tempo), per file grandi"
echo "  2 = piu' sicuro (come finora), per file piccoli o fatti precisi"
read -r -p "Scrivi 1 oppure 2 e premi Invio [2]: " GIRI
case "${GIRI:-2}" in
  1) EPOCHE=1 ;;
  2) EPOCHE=2 ;;
  *) echo "Scelta non valida: mi fermo."; exit 1 ;;
esac
# 3. cartelle (su Thunder /workspace non esiste: la creo)
sudo mkdir -p /workspace 2>/dev/null || mkdir -p /workspace
sudo chown -R "$(id -u):$(id -g)" /workspace 2>/dev/null
mkdir -p $B/script $B/adattatori $B/feedback /workspace/dati_privati
cd $B/script || exit 1
# controllo della chiave prima di scaricare 18 GB di modello
CODICE=$(curl -s -o /dev/null -w "%{http_code}" -A "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0" -H "x-aehtra-admin: $AFFINITY_TOKEN" "$S/api/aehtra/adattatore?i=-1")
[ "$CODICE" = "200" ] || { echo "La chiave non è giusta (risposta $CODICE): mi fermo senza toccare nulla."; exit 1; }
echo "Chiave giusta."
# 4. script dal server
echo "Scarico gli script..."
for f in aehtra_avvio.py aehtra_enigmi.py aehtra_addestra.py aehtra_server.py aehtra_voce.py aehtra_adattatore.py aehtra_valuta.py aehtra_dividi.py progresso.py lotto.sh voce_avvia.sh; do
  curl -fsSL "$S/pod/$f" -o "$f.nuovo" && mv "$f.nuovo" "$f" || { echo "Non riesco a scaricare $f: mi fermo."; exit 1; }
done
# 5. librerie (Thunder ha già PyTorch e CUDA: non si toccano)
echo "Installo le librerie (qualche minuto)..."
pip install -q --upgrade transformers accelerate bitsandbytes peft sentencepiece fastapi uvicorn pillow huggingface_hub 2>&1 | tail -2
python3 -c "import torch, transformers, peft, bitsandbytes, fastapi; assert torch.cuda.is_available()" || { echo "Librerie o GPU non a posto: mi fermo."; exit 1; }
# 6. adattatori attuali dal server
echo "Scarico gli adattatori dal server..."
python3 aehtra_adattatore.py scarica
ADATTATORE=$B/adattatori/affinity ADATTATORE_C=affinity python3 aehtra_adattatore.py scarica
# 7. Surrexi accesa qui (serve per l'esame prima e dopo). Non si registra: la chat resta su RunPod.
export MODELLO=Qwen/Qwen3.5-9B MODELLO_HF=Qwen/Qwen3.5-9B AEHTRA_VOCE=0
pkill -f 'uvicorn aehtra_server:app' 2>/dev/null; sleep 2
nohup env AFFINITY_TOKEN="$AFFINITY_TOKEN" MODELLO=$MODELLO MODELLO_HF=$MODELLO_HF ADATTATORE=$B/adattatore ADATTATORE_AFFINITY=$B/adattatori/affinity \
  python3 -m uvicorn aehtra_server:app --host 127.0.0.1 --port 8000 >> $B/server.log 2>&1 &
echo "Accendo Surrexi e scarico il modello (10-20 minuti la prima volta)..."
for i in $(seq 1 180); do
  curl -s -m 5 127.0.0.1:8000/salute | grep -q '"pronto":true' && break
  sleep 10
done
curl -s -m 5 127.0.0.1:8000/salute | grep -q '"pronto":true' || { echo "Surrexi non si accende: guarda $B/server.log"; exit 1; }
echo "Surrexi pronta."
# l'esame «prima» si rifà sempre con il server appena acceso
rm -f $B/lotto/esito_prima.* $B/lotto_affinity/esito_prima.*
# 8. addestramento con i file caricati e approvati nell'app. Gira da solo anche se chiudi la finestra.
echo "Parto con l'addestramento ($BERSAGLIO, $EPOCHE giri). L'andamento lo vedi anche nell'app."
nohup env BERSAGLIO=$BERSAGLIO PEZZO=caricati SVEGLIA=0 EPOCHE=$EPOCHE AFFINITY_TOKEN="$AFFINITY_TOKEN" bash lotto.sh > $B/lotto_thunder.log 2>&1 &
sleep 5
echo
echo "Fatto. Puoi chiudere questa finestra: l'addestramento continua."
echo "Per seguirlo da qui:  tail -f /workspace/lotto_stato.txt"
echo "Quando compare FINE e «salvato sul server», elimina l'istanza da Thunder."
