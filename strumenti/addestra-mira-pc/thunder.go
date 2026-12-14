package main

// Thunder Compute: stesse chiamate di server/thunder.js (provate dal 6/12/2026) e della documentazione
// https://www.thundercompute.com/docs/api-reference . Thunder non ha «spegni e riaccendi» né un'API del
// credito: spegnere = cancellare la macchina (il disco si perde, per questo prima c'è il backup), e il
// credito lo scrive Andrei e il programma sottrae la spesa.

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"sort"
	"strings"
	"time"
)

func apiThunder() string {
	if u := os.Getenv("ADDESTRA_MIRA_THUNDER"); u != "" { // solo per le prove
		return u
	}
	return "https://api.thundercompute.com:8443"
}

var clientHTTP = &http.Client{Timeout: 30 * time.Second}

func thunder(metodo, percorso string, corpo any, risposta any) error {
	var r io.Reader
	if corpo != nil {
		b, _ := json.Marshal(corpo)
		r = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(metodo, apiThunder()+percorso, r)
	req.Header.Set("content-type", "application/json")
	if strings.HasPrefix(percorso, "/v1/") {
		req.Header.Set("authorization", "Bearer "+segreti.Thunder)
	}
	res, err := clientHTTP.Do(req)
	if err != nil {
		return fmt.Errorf("Thunder non risponde: controlla la connessione (%v)", err)
	}
	defer res.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	switch {
	case res.StatusCode == 401 || res.StatusCode == 403:
		return fmt.Errorf("Thunder ha rifiutato la chiave: rimettila in Impostazioni")
	case res.StatusCode == 409:
		return fmt.Errorf("Thunder dice che supereresti il limite dell'account (credito o quota): %s", corto(b))
	case res.StatusCode == 429:
		return fmt.Errorf("Thunder ha troppe richieste: riprova tra un minuto")
	case res.StatusCode >= 300:
		return fmt.Errorf("Thunder ha risposto %d: %s", res.StatusCode, corto(b))
	}
	if risposta != nil && len(b) > 0 {
		return json.Unmarshal(b, risposta)
	}
	return nil
}

func corto(b []byte) string {
	s := strings.TrimSpace(string(b))
	if len(s) > 200 {
		s = s[:200] + "…"
	}
	return s
}

type VM struct {
	UUID      string   `json:"uuid"`
	Status    string   `json:"status"`
	IP        string   `json:"ip"`
	Port      int      `json:"port"`
	GPUType   string   `json:"gpuType"`
	NumGPUs   any      `json:"numGpus"`
	CreatedAt string   `json:"createdAt"`
	Template  string   `json:"template"`
	Name      string   `json:"name"`
	Keys      []string `json:"sshPublicKeys"`
}

func listaThunder() (map[string]VM, error) {
	m := map[string]VM{}
	err := thunder("GET", "/v1/instances/list", nil, &m)
	return m, err
}

type Offerta struct {
	Chiave    string  `json:"chiave"`
	GPU       string  `json:"gpu"`
	Nome      string  `json:"nome"`
	VRAM      int     `json:"vram"`
	CPU       int     `json:"cpu"`
	Disco     int     `json:"disco"`
	Schede    int     `json:"schede"`
	PrezzoOra float64 `json:"prezzo_ora"`
	Libera    bool    `json:"libera"`
	Consiglio bool    `json:"consiglio"`
}

// Disco: pesi FP8 60 GB + GGUF 21 GB + librerie ~15 GB + giri e dati: 250 GB come nella guida.
const discoGB = 250

func offerteThunder() ([]Offerta, error) {
	var prezzi struct {
		Pricing map[string]float64 `json:"pricing"`
	}
	var specifiche struct {
		Specs map[string]struct {
			GPUCount    int     `json:"gpuCount"`
			VRAMGB      int     `json:"vramGB"`
			DisplayName string  `json:"displayName"`
			RAMPerVCPU  float64 `json:"ramPerVCPUGiB"`
			VCPU        []int   `json:"vcpuOptions"`
			Storage     struct {
				Min int `json:"min"`
				Max int `json:"max"`
			} `json:"storageGB"`
		} `json:"specs"`
	}
	var disp struct {
		Specs map[string]string `json:"specs"`
	}
	if err := thunder("GET", "/v2/pricing", nil, &prezzi); err != nil {
		return nil, err
	}
	if err := thunder("GET", "/v2/specs", nil, &specifiche); err != nil {
		return nil, err
	}
	_ = thunder("GET", "/v2/status", nil, &disp)
	// Mira vuole una copia intera per scheda (pesi FP8 60,2 GB, picco 69,6 GB): solo tipi di scheda che da soli
	// hanno almeno 80 GB. Il tipo si riconosce dalla versione a 1 scheda (così non conta se Thunder indica la
	// memoria per scheda o in totale nelle versioni con più schede).
	grandi := map[string]bool{}
	for k, s := range specifiche.Specs {
		if s.GPUCount == 1 && s.VRAMGB >= 80 {
			grandi[strings.Split(k, "_")[0]] = true
		}
	}
	var out []Offerta
	for k, s := range specifiche.Specs {
		n := s.GPUCount
		if n < 1 {
			n = 1
		}
		if !grandi[strings.Split(k, "_")[0]] || (n != 1 && n != 2 && n != 4 && n != 8) {
			continue
		}
		p := prezzi.Pricing[k]
		if p <= 0 {
			continue
		}
		cpu := 0
		ramMin := 48.0 // 48 GB per una scheda; con più schede ogni processo carica i suoi pesi: ~40 GB a scheda
		if n > 1 {
			ramMin = 40 * float64(n)
		}
		for _, c := range s.VCPU {
			if c >= 8*n && float64(c)*s.RAMPerVCPU >= ramMin {
				cpu = c
				break
			}
		}
		if cpu == 0 && len(s.VCPU) > 0 {
			cpu = s.VCPU[len(s.VCPU)-1]
		}
		disco := discoGB
		if s.Storage.Min > disco {
			disco = s.Storage.Min
		}
		if s.Storage.Max > 0 && disco > s.Storage.Max {
			continue
		}
		prezzo := p + float64(disco-100)*prezzi.Pricing["disk_gb"]
		if len(s.VCPU) > 0 {
			prezzo += float64(cpu-s.VCPU[0]) * prezzi.Pricing["additional_vcpus"]
		}
		stato := disp.Specs[k]
		out = append(out, Offerta{Chiave: k, GPU: strings.Split(k, "_")[0], Nome: s.DisplayName, VRAM: s.VRAMGB, CPU: cpu,
			Disco: disco, Schede: n, PrezzoOra: float64(int(prezzo*1000+0.5)) / 1000, Libera: stato == "" || stato == "available"})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Schede != out[j].Schede {
			return out[i].Schede < out[j].Schede
		}
		return out[i].PrezzoOra < out[j].PrezzoOra
	})
	for i := range out { // consigliata: la più economica libera a 1 scheda (di solito la A100 80 GB, quella della guida)
		if out[i].Libera && out[i].Schede == 1 {
			out[i].Consiglio = true
			break
		}
	}
	return out, nil
}

func templateBase() string {
	var t map[string]struct {
		Default bool `json:"default"`
	}
	if err := thunder("GET", "/v1/thunder-templates", nil, &t); err == nil {
		if _, ok := t["base"]; ok {
			return "base"
		}
		for k, v := range t {
			if v.Default {
				return k
			}
		}
	}
	return "base"
}

func creaThunder(o Offerta) (string, string, error) {
	var r struct {
		Identifier int    `json:"identifier"`
		UUID       string `json:"uuid"`
	}
	err := thunder("POST", "/v1/instances/create", map[string]any{"gpu_type": o.GPU, "num_gpus": max(1, o.Schede), "cpu_cores": o.CPU,
		"disk_size_gb": o.Disco, "template": templateBase(), "public_key": strings.TrimSpace(segreti.SSHPub)}, &r)
	if err != nil {
		return "", "", err
	}
	if r.UUID == "" {
		return "", "", fmt.Errorf("Thunder non ha confermato la macchina")
	}
	return r.UUID, fmt.Sprint(r.Identifier), nil
}

// indiceDi: le chiamate su una macchina vogliono l'indice (la chiave dell'elenco), che si ricava dall'uuid.
func indiceDi(uuid string) (string, VM, error) {
	l, err := listaThunder()
	if err != nil {
		return "", VM{}, err
	}
	for k, v := range l {
		if v.UUID == uuid {
			return k, v, nil
		}
	}
	return "", VM{}, nil
}

func aggiungiChiave(indice string) error {
	return thunder("POST", "/v1/instances/"+indice+"/add_key", map[string]string{"public_key": strings.TrimSpace(segreti.SSHPub)}, nil)
}

func eliminaThunder(indice string) error {
	return thunder("POST", "/v1/instances/"+indice+"/delete", map[string]any{}, nil)
}
