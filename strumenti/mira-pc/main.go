// Mira sul PC (15/12/2026): il ponte tra l'app Mira e il PC Windows di Andrei.
// Si abbina una volta con il codice di 6 cifre mostrato nell'app (Strumenti di Mira › Mira sul PC),
// poi resta in ascolto: prende i comandi che l'app manda, chiede conferma per quelli delicati
// con una finestra di Windows, li esegue e rimanda l'esito. Nessuna chiave da copiare in chat:
// il token del PC sta cifrato con DPAPI in %APPDATA%\MiraPC.
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

var (
	server   = "https://mira.cindrime.eu"
	cartella string
	client   = &http.Client{Timeout: 30 * time.Second}
)

func main() {
	flag.StringVar(&server, "server", server, "indirizzo del server di Mira")
	nuovo := flag.Bool("abbina", false, "abbina di nuovo questo PC (dimentica quello vecchio)")
	flag.Parse()
	base, err := os.UserConfigDir()
	if err != nil {
		base = "."
	}
	cartella = filepath.Join(base, "MiraPC")
	_ = os.MkdirAll(cartella, 0o700)
	fmt.Println("Mira sul PC: Mira può aprire programmi, creare cartelle e file e lanciare script su questo PC.")
	fmt.Println("Per le azioni delicate compare una finestra: niente parte senza il tuo «Sì». Chiudi questa finestra per fermarla.")
	fmt.Println()
	token := ""
	if !*nuovo {
		token = leggiToken()
	}
	for token == "" {
		token = abbina()
	}
	fmt.Println("Collegato. Aspetto i comandi dall'app Mira…")
	ascolta(token)
}

func fileToken() string { return filepath.Join(cartella, "token.bin") }

func leggiToken() string {
	b, err := os.ReadFile(fileToken())
	if err != nil {
		return ""
	}
	t, err := decifra(b)
	if err != nil {
		return ""
	}
	return string(t)
}

func abbina() string {
	fmt.Print("Apri l'app Mira › Strumenti di Mira › Mira sul PC › «Collega un PC» e scrivi qui il codice di 6 cifre: ")
	riga, _ := bufio.NewReader(os.Stdin).ReadString('\n')
	codice := strings.TrimSpace(riga)
	nome, _ := os.Hostname()
	var r struct {
		Token  string `json:"token"`
		Errore string `json:"errore"`
	}
	if err := chiama("", "/api/surrexi/pc/collega", map[string]string{"codice": codice, "nome": nome}, &r); err != nil {
		fmt.Println("Non riesco a collegarmi:", err)
		return ""
	}
	if r.Token == "" {
		fmt.Println(r.Errore)
		return ""
	}
	if c, err := cifra([]byte(r.Token)); err == nil {
		_ = os.WriteFile(fileToken(), c, 0o600)
	}
	return r.Token
}

var nonCollegato = errors.New("PC non collegato")

func chiama(token, rotta string, corpo any, risposta any) error {
	b, _ := json.Marshal(corpo)
	req, err := http.NewRequest(http.MethodPost, server+rotta, bytes.NewReader(b))
	if err != nil {
		return err
	}
	req.Header.Set("content-type", "application/json")
	req.Header.Set("user-agent", "MiraPC/1")
	if token != "" {
		req.Header.Set("authorization", "Bearer "+token)
	}
	res, err := client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	dati, _ := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if res.StatusCode == http.StatusUnauthorized {
		return nonCollegato
	}
	if err := json.Unmarshal(dati, risposta); err != nil {
		return fmt.Errorf("risposta %d non valida", res.StatusCode)
	}
	return nil
}

func registra(riga string) {
	f, err := os.OpenFile(filepath.Join(cartella, "registro.txt"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	if err == nil {
		fmt.Fprintf(f, "%s %s\n", time.Now().Format("2006-01-02 15:04:05"), riga)
		f.Close()
	}
	fmt.Println(time.Now().Format("15:04:05"), riga)
}

func ascolta(token string) {
	attesa := 2 * time.Second
	for {
		var r struct {
			Comando *Comando `json:"comando"`
		}
		err := chiama(token, "/api/surrexi/pc/prossimo", map[string]string{}, &r)
		if errors.Is(err, nonCollegato) {
			fmt.Println("Questo PC non è più collegato (scollegato dall'app). Abbinalo di nuovo.")
			_ = os.Remove(fileToken())
			token = ""
			for token == "" {
				token = abbina()
			}
			continue
		}
		if err != nil {
			// Rete giù: si riprova piano piano, fino a un minuto.
			if attesa < time.Minute {
				attesa *= 2
			}
			time.Sleep(attesa)
			continue
		}
		attesa = 2 * time.Second
		if r.Comando == nil {
			time.Sleep(attesa)
			continue
		}
		gestisci(token, *r.Comando)
	}
}

func gestisci(token string, c Comando) {
	stato, output := "fatto", ""
	if domanda := confermaNecessaria(c); domanda != "" && !chiedi(domanda) {
		stato, output = "rifiutato", "Rifiutato sul PC."
	} else {
		out, err := esegui(c)
		output = out
		if err != nil {
			stato = "errore"
			output = strings.TrimSpace(out + "\n" + err.Error())
		}
	}
	registra(fmt.Sprintf("%s %s %s → %s", c.ID, c.Azione, descrivi(c), stato))
	var ok struct {
		Ok bool `json:"ok"`
	}
	for i := 0; i < 5; i++ {
		if chiama(token, "/api/surrexi/pc/esito", map[string]string{"id": c.ID, "stato": stato, "output": output}, &ok) == nil {
			return
		}
		time.Sleep(3 * time.Second)
	}
}

func descrivi(c Comando) string {
	if c.Azione == "esegui" {
		return strings.ReplaceAll(taglia(c.Script, 80), "\n", " ")
	}
	return c.Percorso
}
