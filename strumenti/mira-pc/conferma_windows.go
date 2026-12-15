//go:build windows

package main

import "golang.org/x/sys/windows"

// Finestra di Windows Sì/No in primo piano.
func chiedi(testo string) bool {
	const mbYesNo, mbIconWarning, mbTopmost, mbSetForeground, idYes = 0x4, 0x30, 0x40000, 0x10000, 6
	t, _ := windows.UTF16PtrFromString(testo)
	titolo, _ := windows.UTF16PtrFromString("Mira sul PC")
	r, _ := windows.MessageBox(0, t, titolo, mbYesNo|mbIconWarning|mbTopmost|mbSetForeground)
	return r == idYes
}
