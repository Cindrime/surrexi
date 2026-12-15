package main

// Le azioni che Mira può fare sul PC e quali chiedono conferma (15/12/2026).
// Niente cancellazioni: Mira può aprire, creare, scrivere, elencare, leggere ed eseguire script,
// e tutto ciò che può fare danni o portare fuori dati va confermato da chi sta al PC.

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strings"
	"time"
	"unicode/utf8"
)

type Comando struct {
	ID          string `json:"id"`
	Azione      string `json:"azione"`
	Percorso    string `json:"percorso"`
	Contenuto   string `json:"contenuto"`
	Script      string `json:"script"`
	Tipo        string `json:"tipo"`
	Spiegazione string `json:"spiegazione"`
}

var eseguibili = map[string]bool{".exe": true, ".bat": true, ".cmd": true, ".ps1": true, ".vbs": true, ".vbe": true,
	".js": true, ".jse": true, ".wsf": true, ".msi": true, ".lnk": true, ".scr": true, ".com": true, ".reg": true, ".hta": true}

var variabile = regexp.MustCompile(`%([A-Za-z_][A-Za-z0-9_()]*)%`)

// Percorso vero: %VARIABILI% di Windows, ~ e percorsi relativi (dalla cartella dell'utente).
// «Desktop\\x» e «Documenti\\x» partono dalla cartella dell'utente.
func percorsoVero(p string) string {
	p = strings.TrimSpace(strings.Trim(p, `"`))
	p = variabile.ReplaceAllStringFunc(p, func(m string) string {
		if v := os.Getenv(m[1 : len(m)-1]); v != "" {
			return v
		}
		return m
	})
	casa, _ := os.UserHomeDir()
	if p == "~" {
		return casa
	}
	if strings.HasPrefix(p, "~/") || strings.HasPrefix(p, `~\`) {
		p = filepath.Join(casa, p[2:])
	}
	p = strings.ReplaceAll(p, `\`, string(filepath.Separator))
	p = strings.ReplaceAll(p, `/`, string(filepath.Separator))
	if !filepath.IsAbs(p) && !(runtime.GOOS == "windows" && len(p) >= 2 && p[1] == ':') {
		primo := strings.ToLower(strings.SplitN(p, string(filepath.Separator), 2)[0])
		if primo == "documenti" {
			p = "Documents" + p[len(primo):]
		} else if primo == "scrivania" {
			p = "Desktop" + p[len(primo):]
		}
		p = filepath.Join(casa, p)
	}
	return cartelleSpostate(filepath.Clean(p), casa)
}

// C:\Users\nome\Desktop\x diventa il Desktop vero (per esempio quello di OneDrive), così la cartella
// compare davvero sul Desktop che si vede.
func cartelleSpostate(p, casa string) string {
	if casa == "" {
		return p
	}
	for _, c := range []struct {
		nomi []string
		nota string
	}{
		{[]string{"Desktop", "Scrivania"}, "desktop"},
		{[]string{"Documents", "Documenti"}, "documents"},
		{[]string{"Downloads", "Download", "Scaricati"}, "downloads"},
	} {
		vera := cartellaNota(c.nota)
		if vera == "" {
			continue
		}
		for _, n := range c.nomi {
			base := filepath.Join(casa, n)
			if strings.EqualFold(p, base) {
				return vera
			}
			if len(p) > len(base) && strings.EqualFold(p[:len(base)+1], base+string(filepath.Separator)) {
				return filepath.Join(vera, p[len(base)+1:])
			}
		}
	}
	return p
}

// Un nome senza cartelle (notepad, chrome, excel) è un programma da aprire.
func soloNome(p string) bool { return !strings.ContainsAny(p, `\/:`) }

// Domanda di conferma per le azioni delicate; "" se l'azione si fa senza chiedere.
func confermaNecessaria(c Comando) string {
	pre := ""
	if c.Spiegazione != "" {
		pre = "Mira dice: " + c.Spiegazione + "\n\n"
	}
	switch c.Azione {
	case "apri":
		p := c.Percorso
		if !soloNome(p) {
			p = percorsoVero(p)
		}
		// Un programma per nome (notepad, chrome, excel) si apre senza chiedere; file .exe, .bat, script sì.
		if eseguibili[strings.ToLower(filepath.Ext(p))] && !(soloNome(p) && strings.EqualFold(filepath.Ext(p), ".exe")) {
			return pre + "Mira vuole AVVIARE questo programma o script:\n" + p + "\n\nConsenti?"
		}
		return ""
	case "crea_cartella", "elenca":
		return ""
	case "scrivi_file":
		p := percorsoVero(c.Percorso)
		if eseguibili[strings.ToLower(filepath.Ext(p))] {
			return pre + "Mira vuole scrivere un file che si può eseguire:\n" + p + "\n\nInizio del contenuto:\n" + taglia(c.Contenuto, 800) + "\n\nConsenti?"
		}
		if _, err := os.Stat(p); err == nil {
			return pre + "Mira vuole SOVRASCRIVERE un file che esiste già:\n" + p + "\n\nConsenti?"
		}
		return ""
	case "leggi_file":
		return pre + "Mira vuole leggere questo file e mandarne il testo nella chat:\n" + percorsoVero(c.Percorso) + "\n\nConsenti?"
	case "esegui":
		return pre + "Mira vuole ESEGUIRE questo script " + strings.ToUpper(c.Tipo) + ":\n\n" + taglia(c.Script, 1500) + "\n\nConsenti?"
	}
	return pre + "Azione sconosciuta: " + c.Azione
}

func taglia(s string, n int) string {
	if len(s) <= n {
		return s
	}
	for n > 0 && !utf8.RuneStart(s[n]) {
		n--
	}
	return s[:n] + "\n[…]"
}

// Esegue il comando. Restituisce il testo da mostrare nell'app.
func esegui(c Comando) (string, error) {
	switch c.Azione {
	case "apri":
		bersaglio := c.Percorso
		if !soloNome(bersaglio) {
			bersaglio = percorsoVero(bersaglio)
		}
		// ShellExecute come un doppio clic: nessun interprete di comandi in mezzo.
		if err := apri(bersaglio); err != nil {
			return "", err
		}
		return "Aperto: " + bersaglio, nil
	case "crea_cartella":
		p := percorsoVero(c.Percorso)
		_, prima := os.Stat(p)
		if err := os.MkdirAll(p, 0o755); err != nil {
			return "", err
		}
		// Si ricontrolla: «fatto» solo se la cartella c'è davvero.
		if info, err := os.Stat(p); err != nil || !info.IsDir() {
			return "", fmt.Errorf("la cartella %s non risulta creata", p)
		}
		if prima == nil {
			return "Cartella già presente: " + p, nil
		}
		return "Cartella creata e ricontrollata: " + p, nil
	case "scrivi_file":
		p := percorsoVero(c.Percorso)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			return "", err
		}
		if err := os.WriteFile(p, []byte(c.Contenuto), 0o644); err != nil {
			return "", err
		}
		// Riapre il file per dire che c'è davvero.
		info, err := os.Stat(p)
		if err != nil {
			return "", err
		}
		return fmt.Sprintf("File scritto e ricontrollato: %s (%d byte)", p, info.Size()), nil
	case "elenca":
		p := percorsoVero(c.Percorso)
		voci, err := os.ReadDir(p)
		if err != nil {
			return "", err
		}
		nomi := make([]string, 0, len(voci))
		for _, v := range voci {
			if v.IsDir() {
				nomi = append(nomi, v.Name()+`\`)
			} else {
				nomi = append(nomi, v.Name())
			}
		}
		sort.Strings(nomi)
		extra := ""
		if len(nomi) > 200 {
			extra = fmt.Sprintf("\n… e altri %d", len(nomi)-200)
			nomi = nomi[:200]
		}
		return p + ":\n" + strings.Join(nomi, "\n") + extra, nil
	case "leggi_file":
		p := percorsoVero(c.Percorso)
		info, err := os.Stat(p)
		if err != nil {
			return "", err
		}
		if info.Size() > 200*1024 {
			return "", fmt.Errorf("file troppo grande (%d KB): ne leggo solo fino a 200 KB", info.Size()/1024)
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return "", err
		}
		if !utf8.Valid(b) {
			return "", errors.New("non è un file di testo")
		}
		return string(b), nil
	case "esegui":
		ctx, fine := context.WithTimeout(context.Background(), 2*time.Minute)
		defer fine()
		var cmd *exec.Cmd
		switch {
		case runtime.GOOS != "windows":
			cmd = exec.CommandContext(ctx, "sh", "-c", c.Script)
		case c.Tipo == "cmd":
			cmd = exec.CommandContext(ctx, "cmd", "/c", c.Script)
		default:
			cmd = exec.CommandContext(ctx, "powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", c.Script)
		}
		var out bytes.Buffer
		cmd.Stdout, cmd.Stderr = &out, &out
		err := cmd.Run()
		testo := taglia(out.String(), 20000)
		if ctx.Err() != nil {
			return testo, errors.New("fermato dopo 2 minuti")
		}
		if err != nil {
			return testo, err
		}
		if strings.TrimSpace(testo) == "" {
			testo = "Eseguito, nessun messaggio."
		}
		return testo, nil
	}
	return "", errors.New("azione non prevista: " + c.Azione)
}
