//go:build !windows

package main

// Fuori da Windows (prove): nessuna cartella spostata.
var cartelleProva = map[string]string{}

func cartellaNota(nome string) string { return cartelleProva[nome] }
