package main

// Archivio locale del programma, nella cartella dell'utente (%APPDATA%\AddestraMira su Windows):
//   - segreti.bin: chiavi Thunder e Hugging Face e chiave SSH, cifrati con DPAPI di Windows (si aprono solo
//     con lo stesso utente sullo stesso PC); mai scritti in chiaro, mai mostrati di nuovo nella pagina.
//   - stato.json: macchina, credito, elenco dei file con il loro stato, storico degli esami, voti a mano.
//   - file/<id>.jsonl: copia controllata di ogni file caricato (le macchine si cancellano, i file restano qui).

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/json"
	"encoding/pem"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
)

type Segreti struct {
	Thunder string `json:"thunder"`
	HF      string `json:"hf"`
	SSHPriv string `json:"ssh_priv"` // PEM OpenSSH
	SSHPub  string `json:"ssh_pub"`
}

type Macchina struct {
	UUID      string    `json:"uuid"`
	Indice    string    `json:"indice"`
	GPU       string    `json:"gpu"`
	Nome      string    `json:"nome"`
	PrezzoOra float64   `json:"prezzo_ora"`
	Schede    int       `json:"schede"`
	Creata    time.Time `json:"creata"`
	Preparata bool      `json:"preparata"`
}

type FileDati struct {
	ID       string    `json:"id"`
	Nome     string    `json:"nome"`
	Tipo     string    `json:"tipo"`  // addestramento | esame
	Stato    string    `json:"stato"` // da approvare | approvato | scartato | addestrato | esame
	Esempi   int       `json:"esempi"`
	Rapporto Rapporto  `json:"rapporto"`
	Caricato time.Time `json:"caricato"`
}

// Spesa di una macchina già cancellata, per il totale e il credito stimato.
type Spesa struct {
	Macchina string    `json:"macchina"`
	Dal      time.Time `json:"dal"`
	Al       time.Time `json:"al"`
	Dollari  float64   `json:"dollari"`
}

type Stato struct {
	Macchina      *Macchina         `json:"macchina"`
	Credito       float64           `json:"credito"` // credito Thunder scritto da Andrei
	CreditoQuando time.Time         `json:"credito_quando"`
	Spese         []Spesa           `json:"spese"`
	File          []*FileDati       `json:"file"`
	Valutazioni   []*Valutazione    `json:"valutazioni"`
	Voti          map[string]bool   `json:"voti"` // «valutazione|domanda|prima/dopo» → giusta/sbagliata (voto a mano)
	UltimoBackup  time.Time         `json:"ultimo_backup"`
	BackupDove    string            `json:"backup_dove"`
	UltimoLavoro  time.Time         `json:"ultimo_lavoro"`
	SpegniDaSola  bool              `json:"spegni_da_sola"`
	Note          map[string]string `json:"note"`
}

var (
	cartella string
	muStato  sync.Mutex
	stato    = &Stato{}
	segreti  = &Segreti{}
)

func apriArchivio() error {
	base, err := os.UserConfigDir()
	if err != nil {
		return err
	}
	if d := os.Getenv("ADDESTRA_MIRA_CARTELLA"); d != "" { // solo per le prove
		base = d
	}
	cartella = filepath.Join(base, "AddestraMira")
	if err := os.MkdirAll(filepath.Join(cartella, "file"), 0o700); err != nil {
		return err
	}
	if b, err := os.ReadFile(filepath.Join(cartella, "stato.json")); err == nil {
		_ = json.Unmarshal(b, stato)
	}
	if stato.Voti == nil {
		stato.Voti = map[string]bool{}
	}
	if b, err := os.ReadFile(filepath.Join(cartella, "segreti.bin")); err == nil {
		if chiaro, err := decifra(b); err == nil {
			_ = json.Unmarshal(chiaro, segreti)
		}
	}
	if segreti.SSHPriv == "" {
		pub, priv, err := ed25519.GenerateKey(rand.Reader)
		if err != nil {
			return err
		}
		blocco, err := ssh.MarshalPrivateKey(priv, "addestra-mira")
		if err != nil {
			return err
		}
		sp, _ := ssh.NewPublicKey(pub)
		segreti.SSHPriv = string(pem.EncodeToMemory(blocco))
		segreti.SSHPub = string(ssh.MarshalAuthorizedKey(sp))
		if err := salvaSegreti(); err != nil {
			return err
		}
	}
	return nil
}

// salvaStato va chiamata con muStato preso.
func salvaStato() error {
	b, _ := json.MarshalIndent(stato, "", " ")
	tmp := filepath.Join(cartella, "stato.json.tmp")
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, filepath.Join(cartella, "stato.json"))
}

func salvaSegreti() error {
	b, _ := json.Marshal(segreti)
	c, err := cifra(b)
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(cartella, "segreti.bin"), c, 0o600)
}

func percorsoFile(id string) string { return filepath.Join(cartella, "file", id+".jsonl") }

func trovaFile(id string) (*FileDati, error) {
	for _, f := range stato.File {
		if f.ID == id {
			return f, nil
		}
	}
	return nil, errors.New("file non trovato")
}
