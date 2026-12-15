//go:build !windows

package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDesktopSpostato(t *testing.T) {
	casa, _ := os.UserHomeDir()
	t.Setenv("USERPROFILE", casa)
	vero := filepath.Join(t.TempDir(), "OneDrive", "Desktop")
	cartelleProva["desktop"] = vero
	defer delete(cartelleProva, "desktop")
	if got := percorsoVero("%USERPROFILE%/Desktop/Prova"); got != filepath.Join(vero, "Prova") {
		t.Fatalf("Desktop spostato: %s", got)
	}
	if got := percorsoVero("Scrivania/Prova"); got != filepath.Join(vero, "Prova") {
		t.Fatalf("Scrivania: %s", got)
	}
	if got := percorsoVero(filepath.Join(casa, "Desktop")); got != vero {
		t.Fatalf("Desktop: %s", got)
	}
	if got := percorsoVero(filepath.Join(casa, "DesktopAltro")); got != filepath.Join(casa, "DesktopAltro") {
		t.Fatalf("nome simile: %s", got)
	}
	out, err := esegui(Comando{Azione: "crea_cartella", Percorso: "~/Desktop/Nuova"})
	if err != nil || !strings.Contains(out, filepath.Join(vero, "Nuova")) {
		t.Fatalf("crea: %q %v", out, err)
	}
}
