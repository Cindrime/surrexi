# Addestra Mira (programma per il PC Windows di Andrei)

Un solo file `Addestra Mira.exe`: al doppio clic apre nel browser una pagina locale (solo `127.0.0.1:47820`)
con le schede del pannello «File d'addestramento» di Surrexi: Macchina, File, Addestra, Com'è andata, Backup, Impostazioni.

- **Macchina**: accende una scheda da 80 GB su Thunder (prezzi letti dall'API), la prepara da sola, la spegne (= cancella) con conferma e solo dopo il backup.
- **File**: .jsonl/.json/.csv/.zip; controllo righe (tolte/avvisi/esempi), licenze (solo citazione), «Aethra» → «Mira», niente testi di altri assistenti; Approva/Scarta; file d'esame.
- **Addestra**: 1 o 2 giri sugli stessi file, partenza giro 1 del 13/12 / ultimo promosso / da zero, stima tempo e costo.
- **Com'è andata**: esame prima/dopo con le domande dei file d'esame, «X su Y → Z su Y (+d)» per materia, voto a mano per le risposte lunghe, grafico della perdita. Se peggiora, l'adattatore non diventa la partenza.
- **Backup**: Hugging Face `Kokkob/surrexi-macchine/mira-addestramento/pc-andrei/<data>`, verificato file per file.

Chiavi Thunder/HF e chiave SSH cifrate con DPAPI in `%APPDATA%\AddestraMira\segreti.bin`.
Lato macchina: `macchina/mira-pc.sh` (comandi della guida in /mnt/project-files/mira-guida), in `/workspace/r`.

Compilare (da Linux o Windows, nessuna dipendenza C):

    GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -H windowsgui" -o "Addestra Mira.exe" .

Prove senza spendere: `prove/finta-macchina` (finto Thunder su 127.0.0.1:8443 e finta macchina SSH su 2222)
con `ADDESTRA_MIRA_THUNDER=http://127.0.0.1:8443 ADDESTRA_MIRA_CARTELLA=/tmp/prova`.

## Più schede (14/12/2026)

Con una macchina da 2, 4 o 8 schede da 80 GB, `mira-pc.sh` le riconosce da solo (`nvidia-smi -L`):
- ragionamento ed esame: un llama-server per scheda (porte 8099, 8100, …), le righe e le domande divise fra tutte;
- addestramento: `codice/addestra_multi.py`, un processo per scheda con una copia intera di Mira, gradienti
  dell'adattatore sommati a ogni passo (NCCL), ACCUMULO = 4 / schede per tenere lo stesso lotto effettivo;
  se una scheda si guasta, dopo 3 minuti si chiudono tutte e il giro risulta non riuscito.
- Il programma può usarne meno (`addestra GIRI PARTENZA NOME SCHEDE`). La resa con più schede nella stima
  (`resaSchede` in main.go) è PROVVISORIA: va aggiornata con le misure vere.
Provato solo con processi su CPU (gloo: 1, 2 e 4 processi danno lo stesso adattatore) e schede finte.
