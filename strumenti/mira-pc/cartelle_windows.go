//go:build windows

package main

import "golang.org/x/sys/windows"

// Dove sono davvero Desktop, Documenti e Download: con OneDrive (o cartelle spostate) non stanno
// in C:\Users\nome\Desktop ma per esempio in C:\Users\nome\OneDrive\Desktop. "" se Windows non lo sa.
func cartellaNota(nome string) string {
	var id *windows.KNOWNFOLDERID
	switch nome {
	case "desktop":
		id = windows.FOLDERID_Desktop
	case "documents":
		id = windows.FOLDERID_Documents
	case "downloads":
		id = windows.FOLDERID_Downloads
	default:
		return ""
	}
	p, err := windows.KnownFolderPath(id, 0)
	if err != nil {
		return ""
	}
	return p
}
