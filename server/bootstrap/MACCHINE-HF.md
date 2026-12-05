# Macchine di Surrexi e Mira (RunPod e Thunder Compute) con backup su Hugging Face

## Cosa fa il pannello Admin → Pod
- **Accendi / spegni / riavvia** il pod RunPod in uso, come prima.
- **Compra un pod nuovo** (RunPod) o **Acquista su Thunder Compute**: scegli la GPU e poi **cosa caricare**: Surrexi, Mira o entrambe. La macchina nuova scarica dall'archivio su Hugging Face l'ultimo backup (o quello scelto nel menu delle copie), poi avvia i modelli scelti. La chat corrispondente passa sulla macchina nuova solo quando il modello risponde; l'altra resta dov'era.
- **Backup automatico**: ogni macchina pronta salva i suoi file su Hugging Face ogni 30 minuti (Spento, 30 min, 1, 3, 6, 12, 24 ore dal pannello). Il pannello mostra **Ultimo backup eseguito: gg/mm/aaaa hh:mm**.
- **Elimina** (cestino):
  - macchina in uso o pronta: prima backup su Hugging Face, verifica del commit, poi cancellazione dal provider. Se è spenta va accesa prima;
  - macchina ancora **in preparazione**: chiusa subito (non ha file nuovi);
  - pod RunPod creato prima di questa versione (mai registrato nel backup): si elimina solo con la seconda conferma «Elimina senza backup»; il pod usato dalla chat non si può eliminare così.

## Impostazioni da fare sul Worker «aehtra» (Cloudflare)
1. Su Hugging Face crea un **dataset privato**: kokkob/surrexi-macchine (già impostato in wrangler.jsonc come HF_ARCHIVIO_REPO).
2. Crea due token fine-grained su https://huggingface.co/settings/tokens:
   - **HF_ARCHIVIO_TOKEN** (server): lettura e scrittura sul solo dataset. Serve al Worker per verificare i commit dei backup.
   - **HF_ARCHIVIO_TOKEN_MACCHINE** (macchine): scrittura sul solo dataset. Il server lo consegna soltanto alle macchine registrate, che lo usano per caricare e scaricare i backup. Se manca, le macchine usano HF_ARCHIVIO_TOKEN.
3. Nel Worker aggiungi i due token come **Secret**. La variabile **HF_ARCHIVIO_REPO** è nel file wrangler.jsonc: se cambi dataset, aggiorna lì.
4. Per Thunder restano **THUNDER_API_TOKEN** (secret) e **THUNDER_SNAPSHOT** (variabile, già impostata).
5. Pubblica il Worker. Nel pannello deve comparire «Archivio · Hugging Face collegato».

## Dove finiscono i file
Ogni backup è un commit nel dataset, nella cartella macchine/<provider>-<id>. Non vengono salvati: cache dei modelli (cache-huggingface), pesi GGUF di Qwen4 e sorgenti llama.cpp (si riscaricano), file temporanei, lock e cartelle .git. Le cartelle vuote e i permessi dei file non vengono conservati (limite di Hugging Face).

## Note
- Il vecchio archivio restic su R2 non è più usato: il binding ARCHIVIO_FILE è stato tolto da wrangler.jsonc (il codice funziona anche senza).
- Le macchine create prima di questa versione hanno il vecchio supervisore: per il backup su Hugging Face vanno riavviate (scaricano il nuovo avvio.sh) oppure eliminate con «senza backup».
- Il template Thunder non cambia.
