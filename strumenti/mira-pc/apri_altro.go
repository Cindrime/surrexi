//go:build !windows

package main

import "fmt"

// Fuori da Windows (prove): non apre nulla, lo scrive soltanto.
func apri(bersaglio string) error {
	fmt.Println("(prova) aprirei:", bersaglio)
	return nil
}
