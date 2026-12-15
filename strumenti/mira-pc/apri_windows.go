//go:build windows

package main

import (
	"os"

	"golang.org/x/sys/windows"
)

// Apre un file, una cartella o un programma come un doppio clic. I nomi senza cartella si cercano
// partendo da Windows, non dalla cartella da cui è partito questo programma (es. Download).
func apri(bersaglio string) error {
	verbo, _ := windows.UTF16PtrFromString("open")
	file, err := windows.UTF16PtrFromString(bersaglio)
	if err != nil {
		return err
	}
	dir, _ := windows.UTF16PtrFromString(os.Getenv("WINDIR"))
	return windows.ShellExecute(0, verbo, file, nil, dir, windows.SW_SHOWNORMAL)
}
