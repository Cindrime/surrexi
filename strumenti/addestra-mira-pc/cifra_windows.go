//go:build windows

package main

// Cifratura con DPAPI di Windows (CryptProtectData): la chiave la tiene Windows, legata all'utente del PC.

import (
	"unsafe"

	"golang.org/x/sys/windows"
)

func blob(b []byte) *windows.DataBlob {
	if len(b) == 0 {
		return &windows.DataBlob{}
	}
	return &windows.DataBlob{Size: uint32(len(b)), Data: &b[0]}
}

func uscita(out *windows.DataBlob) []byte {
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	return append([]byte(nil), unsafe.Slice(out.Data, out.Size)...)
}

func cifra(chiaro []byte) ([]byte, error) {
	var out windows.DataBlob
	if err := windows.CryptProtectData(blob(chiaro), windows.StringToUTF16Ptr("Addestra Mira"), nil, 0, nil,
		windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return nil, err
	}
	return uscita(&out), nil
}

func decifra(cifrato []byte) ([]byte, error) {
	var out windows.DataBlob
	if err := windows.CryptUnprotectData(blob(cifrato), nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return nil, err
	}
	return uscita(&out), nil
}
