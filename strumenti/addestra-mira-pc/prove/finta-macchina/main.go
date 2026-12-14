// Prove del programma senza spendere: un finto Thunder (HTTP) e una finta macchina (SSH) sullo stesso processo.
// La macchina esegue davvero i comandi con bash in locale; «mira-pc.sh» viene sostituito da finto-mira-pc.sh,
// che simula preparazione, addestramento, esame e backup con gli stessi file e lo stesso progresso.json.
package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"sync"

	"golang.org/x/crypto/ssh"
)

var (
	mu      sync.Mutex
	istanze = map[string]map[string]any{}
	finto   = os.Args[1] // percorso di finto-mira-pc.sh
)

func main() {
	go thunder()
	_, priv, _ := ed25519.GenerateKey(rand.Reader)
	firmatario, _ := ssh.NewSignerFromKey(priv)
	conf := &ssh.ServerConfig{PublicKeyCallback: func(c ssh.ConnMetadata, k ssh.PublicKey) (*ssh.Permissions, error) { return nil, nil }}
	conf.AddHostKey(firmatario)
	ln, err := net.Listen("tcp", "127.0.0.1:2222")
	if err != nil {
		log.Fatal(err)
	}
	for {
		c, err := ln.Accept()
		if err != nil {
			continue
		}
		go servi(c, conf)
	}
}

func servi(nc net.Conn, conf *ssh.ServerConfig) {
	_, canali, richieste, err := ssh.NewServerConn(nc, conf)
	if err != nil {
		return
	}
	go ssh.DiscardRequests(richieste)
	for nuovo := range canali {
		ch, reqs, _ := nuovo.Accept()
		go func() {
			defer ch.Close()
			for r := range reqs {
				if r.Type != "exec" {
					r.Reply(false, nil)
					continue
				}
				var p struct{ Cmd string }
				ssh.Unmarshal(r.Payload, &p)
				r.Reply(true, nil)
				cmd := strings.ReplaceAll(p.Cmd, "bash pc/mira-pc.sh", "bash "+finto)
				cmd = strings.ReplaceAll(cmd, "bash /workspace/r/pc/mira-pc.sh", "bash "+finto)
				cmd = strings.ReplaceAll(cmd, "sudo ", "")
				log.Println("ssh:", cmd)
				e := exec.Command("bash", "-c", cmd)
				e.Env = append(os.Environ(), "HOME=/tmp/finta-home")
				e.Stdin, e.Stdout, e.Stderr = ch, ch, ch.Stderr()
				st := 0
				if err := e.Run(); err != nil {
					st = 1
				}
				ch.SendRequest("exit-status", false, ssh.Marshal(struct{ S uint32 }{uint32(st)}))
				return
			}
		}()
	}
}

func thunder() {
	h := http.NewServeMux()
	j := func(w http.ResponseWriter, v any) {
		w.Header().Set("content-type", "application/json")
		json.NewEncoder(w).Encode(v)
	}
	h.HandleFunc("/v2/pricing", func(w http.ResponseWriter, r *http.Request) {
		j(w, map[string]any{"pricing": map[string]float64{"a100xl_1": 0.89, "a100xl_2": 1.78, "a100xl_8": 7.12, "h100_1": 1.47, "a6000_1": 0.27, "disk_gb": 0.0001, "additional_vcpus": 0.02}})
	})
	h.HandleFunc("/v2/specs", func(w http.ResponseWriter, r *http.Request) {
		j(w, map[string]any{"specs": map[string]any{
			"a100xl_1": map[string]any{"gpuCount": 1, "vramGB": 80, "displayName": "A100 80GB", "ramPerVCPUGiB": 8, "vcpuOptions": []int{4, 8, 12}, "storageGB": map[string]int{"min": 100, "max": 1000}},
			"a100xl_2": map[string]any{"gpuCount": 2, "vramGB": 160, "displayName": "A100 80GB x2", "ramPerVCPUGiB": 8, "vcpuOptions": []int{8, 16, 24}, "storageGB": map[string]int{"min": 100, "max": 1000}},
			"a100xl_8": map[string]any{"gpuCount": 8, "vramGB": 640, "displayName": "A100 80GB x8", "ramPerVCPUGiB": 8, "vcpuOptions": []int{32, 64, 96}, "storageGB": map[string]int{"min": 100, "max": 2000}},
			"a6000_2":  map[string]any{"gpuCount": 2, "vramGB": 96, "displayName": "RTX A6000 x2", "ramPerVCPUGiB": 8, "vcpuOptions": []int{8, 16}, "storageGB": map[string]int{"min": 100, "max": 1000}},
			"h100_1":   map[string]any{"gpuCount": 1, "vramGB": 80, "displayName": "H100 80GB", "ramPerVCPUGiB": 8, "vcpuOptions": []int{4, 8, 16}, "storageGB": map[string]int{"min": 100, "max": 1000}},
			"a6000_1":  map[string]any{"gpuCount": 1, "vramGB": 48, "displayName": "RTX A6000", "ramPerVCPUGiB": 8, "vcpuOptions": []int{4, 8}, "storageGB": map[string]int{"min": 100, "max": 1000}},
		}})
	})
	h.HandleFunc("/v2/status", func(w http.ResponseWriter, r *http.Request) {
		j(w, map[string]any{"specs": map[string]string{"a100xl_1": "available", "a100xl_2": "available", "a100xl_8": "available", "a6000_2": "available", "h100_1": "unavailable", "a6000_1": "available"}})
	})
	h.HandleFunc("/v1/thunder-templates", func(w http.ResponseWriter, r *http.Request) {
		j(w, map[string]any{"base": map[string]any{"default": true}})
	})
	auth := func(r *http.Request) bool { return r.Header.Get("authorization") == "Bearer chiave-prova" }
	h.HandleFunc("/v1/instances/list", func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			w.WriteHeader(401)
			return
		}
		mu.Lock()
		defer mu.Unlock()
		j(w, istanze)
	})
	h.HandleFunc("/v1/instances/create", func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			w.WriteHeader(401)
			return
		}
		b, _ := io.ReadAll(r.Body)
		log.Println("CREA", string(b))
		var c struct {
			NumGPUs int `json:"num_gpus"`
		}
		_ = json.Unmarshal(b, &c)
		_ = os.WriteFile("/tmp/finta-schede", []byte(fmt.Sprint(max(1, c.NumGPUs))), 0o644)
		mu.Lock()
		defer mu.Unlock()
		istanze["0"] = map[string]any{"uuid": "prova123", "status": "RUNNING", "ip": "127.0.0.1", "port": 2222, "gpuType": "a100xl", "createdAt": "x"}
		w.WriteHeader(201)
		j(w, map[string]any{"identifier": 0, "uuid": "prova123", "key": ""})
	})
	h.HandleFunc("/v1/instances/", func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/delete") {
			log.Println("CANCELLA", r.URL.Path)
			mu.Lock()
			delete(istanze, strings.Split(r.URL.Path, "/")[3])
			mu.Unlock()
		}
		j(w, map[string]any{})
	})
	log.Fatal(http.ListenAndServe("127.0.0.1:8443", h))
}

var _ = fmt.Sprint
