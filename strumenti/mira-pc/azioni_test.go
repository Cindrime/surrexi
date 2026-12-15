package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestConfermeEAzioni(t *testing.T) {
	casa := t.TempDir()
	t.Setenv("HOME", casa)
	t.Setenv("USERPROFILE", casa)
	if got := percorsoVero(`%USERPROFILE%\Desktop\x.txt`); got != filepath.Join(casa, "Desktop", "x.txt") {
		t.Fatalf("percorso: %s", got)
	}
	if got := percorsoVero(`Documenti\nota.txt`); got != filepath.Join(casa, "Documents", "nota.txt") {
		t.Fatalf("documenti: %s", got)
	}
	if confermaNecessaria(Comando{Azione: "apri", Percorso: "notepad"}) != "" {
		t.Fatal("aprire un programma per nome non chiede conferma")
	}
	if confermaNecessaria(Comando{Azione: "apri", Percorso: `Downloads\x.bat`}) == "" {
		t.Fatal("avviare uno script chiede conferma")
	}
	if confermaNecessaria(Comando{Azione: "esegui", Script: "Get-Date"}) == "" {
		t.Fatal("gli script chiedono sempre conferma")
	}
	if confermaNecessaria(Comando{Azione: "leggi_file", Percorso: "a.txt"}) == "" {
		t.Fatal("leggere un file chiede conferma")
	}
	nuovo := Comando{Azione: "scrivi_file", Percorso: `Desktop\Progetti\note.txt`, Contenuto: "ciao"}
	if confermaNecessaria(nuovo) != "" {
		t.Fatal("un file nuovo si scrive senza chiedere")
	}
	out, err := esegui(nuovo)
	if err != nil || !strings.Contains(out, "ricontrollato") {
		t.Fatalf("scrivi: %v %s", err, out)
	}
	if b, _ := os.ReadFile(filepath.Join(casa, "Desktop", "Progetti", "note.txt")); string(b) != "ciao" {
		t.Fatal("contenuto sbagliato")
	}
	if !strings.Contains(confermaNecessaria(nuovo), "SOVRASCRIVERE") {
		t.Fatal("sovrascrivere chiede conferma")
	}
	if confermaNecessaria(Comando{Azione: "scrivi_file", Percorso: `Desktop\x.ps1`, Contenuto: "x"}) == "" {
		t.Fatal("scrivere uno script chiede conferma")
	}
	if out, _ := esegui(Comando{Azione: "elenca", Percorso: `Desktop`}); !strings.Contains(out, `Progetti\`) {
		t.Fatalf("elenca: %s", out)
	}
	if out, _ := esegui(Comando{Azione: "leggi_file", Percorso: `Desktop\Progetti\note.txt`}); out != "ciao" {
		t.Fatalf("leggi: %s", out)
	}
	if _, err := esegui(Comando{Azione: "cancella", Percorso: "x"}); err == nil {
		t.Fatal("azioni non previste rifiutate")
	}
	if out, err := esegui(Comando{Azione: "esegui", Script: "echo ciao"}); err != nil || strings.TrimSpace(out) != "ciao" {
		t.Fatalf("esegui: %v %q", err, out)
	}
}
