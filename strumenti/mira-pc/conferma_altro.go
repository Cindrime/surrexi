//go:build !windows

package main

import (
	"bufio"
	"fmt"
	"os"
	"strings"
)

// Fuori da Windows (prove): si chiede nel terminale; MIRA_PC_CONFERMA=si|no risponde da solo.
func chiedi(testo string) bool {
	if v := os.Getenv("MIRA_PC_CONFERMA"); v != "" {
		return v == "si"
	}
	fmt.Println(testo + " [s/n]")
	r, _ := bufio.NewReader(os.Stdin).ReadString('\n')
	return strings.HasPrefix(strings.ToLower(strings.TrimSpace(r)), "s")
}
