//go:build !windows

package main

// Solo per le prove fuori da Windows: AES-GCM con una chiave in un file accanto (permessi 0600).
// Il programma vero gira su Windows e usa DPAPI (cifra_windows.go).

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"errors"
	"os"
	"path/filepath"
)

func chiaveLocale() ([]byte, error) {
	p := filepath.Join(cartella, "chiave-prove.bin")
	if k, err := os.ReadFile(p); err == nil && len(k) == 32 {
		return k, nil
	}
	k := make([]byte, 32)
	if _, err := rand.Read(k); err != nil {
		return nil, err
	}
	return k, os.WriteFile(p, k, 0o600)
}

func gcm() (cipher.AEAD, error) {
	k, err := chiaveLocale()
	if err != nil {
		return nil, err
	}
	b, err := aes.NewCipher(k)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(b)
}

func cifra(chiaro []byte) ([]byte, error) {
	g, err := gcm()
	if err != nil {
		return nil, err
	}
	n := make([]byte, g.NonceSize())
	_, _ = rand.Read(n)
	return g.Seal(n, n, chiaro, nil), nil
}

func decifra(c []byte) ([]byte, error) {
	g, err := gcm()
	if err != nil {
		return nil, err
	}
	if len(c) < g.NonceSize() {
		return nil, errors.New("corto")
	}
	return g.Open(nil, c[:g.NonceSize()], c[g.NonceSize():], nil)
}
