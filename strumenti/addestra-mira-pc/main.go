// Addestra Mira: programma per il PC Windows di Andrei (13/12/2026).
//
// Un solo .exe: al doppio clic apre nel browser una pagina locale (solo su 127.0.0.1) con le schede del
// pannello «File d'addestramento» di Surrexi: Macchina, File, Addestra, Com'è andata, Backup, Impostazioni.
// Accende e spegne la A100 su Thunder, carica i file (anche .zip), addestra 1 o 2 giri, fa l'esame con le
// domande dei file di Andrei e salva tutto su Hugging Face con verifica. Sulla macchina usa i comandi della
// guida (/mnt/project-files/mira-guida), in macchina/mira-pc.sh.
package main

import (
	"bufio"
	"embed"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"log"
	"math"
	"net"
	"net/http"
	"os"
	"os/exec"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

//go:embed web
var fileWeb embed.FS

// Dal vivo (letto da Thunder e dalla macchina ogni 15 secondi).
type Vivo struct {
	Status    string          `json:"status"`
	Raggiunta bool            `json:"raggiunta"`
	Progresso json.RawMessage `json:"progresso"`
	Pronto    bool            `json:"pronto"`
	GPU       string          `json:"gpu"`
	Schede    int             `json:"schede"`
	Disco     string          `json:"disco"`
	Promosso  string          `json:"ultimo_promosso"`
	Errore    string          `json:"errore"`
	Quando    time.Time       `json:"quando"`
}

var (
	muVivo sync.Mutex
	vivo   Vivo
	muLav  sync.Mutex // un'azione lunga alla volta (accendi, avvia, raccogli)
)

func main() {
	if err := apriArchivio(); err != nil {
		log.Fatal("archivio: ", err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:47820")
	if err != nil { // già aperto: apro solo la pagina
		apriBrowser("http://127.0.0.1:47820/")
		return
	}
	mux := http.NewServeMux()
	web, _ := fs.Sub(fileWeb, "web")
	mux.Handle("/", http.FileServer(http.FS(web)))
	api := map[string]func(*http.Request) (any, error){
		"/api/stato": apiStato, "/api/chiavi": apiChiavi, "/api/offerte": apiOfferte, "/api/accendi": apiAccendi,
		"/api/spegni": apiSpegni, "/api/carica": apiCarica, "/api/file": apiFile, "/api/stima": apiStima,
		"/api/addestra": apiAddestra, "/api/esame": apiEsame, "/api/salva": apiSalva, "/api/ferma": apiFerma,
		"/api/valutazione": apiValutazione, "/api/voto": apiVoto, "/api/promuovi": apiPromuovi, "/api/prepara": apiPrepara,
		"/api/chiudi": apiChiudi,
	}
	for p, f := range api {
		f := f
		mux.HandleFunc(p, func(w http.ResponseWriter, r *http.Request) {
			// solo la pagina del programma: niente richieste da altri siti aperti nel browser
			if o := r.Header.Get("Origin"); o != "" && o != "http://127.0.0.1:47820" {
				http.Error(w, "vietato", 403)
				return
			}
			if r.Method == "POST" && r.Header.Get("X-Addestra-Mira") != "1" {
				http.Error(w, "vietato", 403)
				return
			}
			v, err := f(r)
			w.Header().Set("content-type", "application/json; charset=utf-8")
			if err != nil {
				w.WriteHeader(400)
				_ = json.NewEncoder(w).Encode(map[string]string{"errore": err.Error()})
				return
			}
			_ = json.NewEncoder(w).Encode(v)
		})
	}
	go sorveglia()
	if os.Getenv("ADDESTRA_MIRA_NO_BROWSER") == "" {
		go apriBrowser("http://127.0.0.1:47820/")
	}
	log.Fatal(http.Serve(ln, mux))
}

func apriBrowser(u string) {
	switch runtime.GOOS {
	case "windows":
		_ = exec.Command("rundll32", "url.dll,FileProtocolHandler", u).Start()
	case "darwin":
		_ = exec.Command("open", u).Start()
	default:
		_ = exec.Command("xdg-open", u).Start()
	}
}

func leggiJSON(r *http.Request, v any) error {
	return json.NewDecoder(io.LimitReader(r.Body, 1<<20)).Decode(v)
}

// ---------------- costi ----------------

func oreAccesa(m *Macchina) float64 { return time.Since(m.Creata).Hours() }

func spesaTotale() float64 {
	t := 0.0
	for _, s := range stato.Spese {
		t += s.Dollari
	}
	if m := stato.Macchina; m != nil {
		t += oreAccesa(m) * m.PrezzoOra
	}
	return t
}

func spesaDal(quando time.Time) float64 {
	t := 0.0
	for _, s := range stato.Spese {
		if s.Al.After(quando) {
			dal := s.Dal
			if dal.Before(quando) {
				dal = quando
			}
			t += s.Al.Sub(dal).Hours() / s.Al.Sub(s.Dal).Hours() * s.Dollari
		}
	}
	if m := stato.Macchina; m != nil {
		dal := m.Creata
		if dal.Before(quando) {
			dal = quando
		}
		t += time.Since(dal).Hours() * m.PrezzoOra
	}
	return t
}

func tondo(x float64) float64 { return math.Round(x*100) / 100 }

// ---------------- sorveglianza ----------------

func sorveglia() {
	for {
		controlla1()
		attesa := 15 * time.Second
		muVivo.Lock()
		var p Progresso
		_ = json.Unmarshal(vivo.Progresso, &p)
		muVivo.Unlock()
		if p.Attivo {
			attesa = 8 * time.Second
		}
		time.Sleep(attesa)
	}
}

func controlla1() {
	muStato.Lock()
	m := stato.Macchina
	muStato.Unlock()
	if m == nil || segreti.Thunder == "" {
		muVivo.Lock()
		vivo = Vivo{Quando: time.Now()}
		muVivo.Unlock()
		return
	}
	indice, vm, err := indiceDi(m.UUID)
	nuovo := Vivo{Quando: time.Now()}
	if err != nil {
		nuovo.Errore = err.Error()
	} else if indice == "" {
		// sparita dall'elenco (cancellata da fuori o dal sito): si chiude il conto
		muStato.Lock()
		chiudiConto(m)
		_ = salvaStato()
		muStato.Unlock()
		nuovo.Errore = "La macchina non c'è più su Thunder (cancellata). Conto chiuso."
	} else {
		nuovo.Status = vm.Status
		if vm.IP != "" {
			out, err := comando("bash "+radiceMacchina+"/pc/mira-pc.sh stato 2>/dev/null || echo '{}'", 40*time.Second)
			if err == nil {
				nuovo.Raggiunta = true
				var s struct {
					Progresso json.RawMessage `json:"progresso"`
					Pronto    bool            `json:"pronto"`
					GPU       string          `json:"gpu"`
					Schede    int             `json:"schede"`
					Disco     string          `json:"disco"`
					Promosso  string          `json:"ultimo_promosso"`
				}
				if json.Unmarshal([]byte(strings.TrimSpace(out)), &s) == nil {
					nuovo.Progresso, nuovo.Pronto, nuovo.GPU, nuovo.Disco, nuovo.Promosso = s.Progresso, s.Pronto, s.GPU, s.Disco, s.Promosso
					nuovo.Schede = s.Schede
					if s.Schede > 0 { // le schede viste davvero sulla macchina contano più di quelle chieste a Thunder
						muStato.Lock()
						if stato.Macchina != nil && stato.Macchina.UUID == m.UUID && stato.Macchina.Schede != s.Schede {
							stato.Macchina.Schede = s.Schede
							_ = salvaStato()
						}
						muStato.Unlock()
					}
				}
			} else {
				nuovo.Errore = err.Error()
			}
		}
	}
	muVivo.Lock()
	vivo = nuovo
	muVivo.Unlock()
	if nuovo.Raggiunta {
		dopoControllo(m, nuovo)
	}
}

type Progresso struct {
	Attivo    bool   `json:"attivo"`
	Lavoro    string `json:"lavoro"`
	Esito     string `json:"esito"`
	Messaggio string `json:"messaggio"`
	Quando    int64  `json:"quando"`
}

func dopoControllo(m *Macchina, v Vivo) {
	var p Progresso
	_ = json.Unmarshal(v.Progresso, &p)
	muStato.Lock()
	// prima accensione: la preparazione parte da sola appena la macchina risponde
	if !m.Preparata && !v.Pronto && p.Lavoro == "" {
		m.Preparata = true // = preparazione avviata
		_ = salvaStato()
		muStato.Unlock()
		if err := avviaLavoro("prepara"); err != nil {
			muStato.Lock()
			m.Preparata = false
			_ = salvaStato()
			muStato.Unlock()
		}
		return
	}
	var inCorso *Valutazione
	for _, x := range stato.Valutazioni {
		if x.Stato == "in corso" {
			inCorso = x
		}
	}
	muStato.Unlock()
	if inCorso != nil && !p.Attivo && (p.Lavoro == "addestra" || p.Lavoro == "esame" || p.Lavoro == "fermato") &&
		time.Unix(p.Quando, 0).After(inCorso.Quando) {
		raccogli(inCorso, p)
	}
	if p.Lavoro == "salva" && !p.Attivo && p.Esito == "ok" {
		muStato.Lock()
		if t := time.Unix(p.Quando, 0); t.After(stato.UltimoBackup) {
			stato.UltimoBackup = t
			stato.BackupDove = strings.TrimPrefix(p.Messaggio, "BACKUP VERIFICATO in ")
			_ = salvaStato()
		}
		spegni := stato.SpegniDaSola && !lavoroDaSalvare()
		muStato.Unlock()
		if spegni {
			_, _ = spegniMacchina(false)
		}
	}
}

// lavoroDaSalvare: c'è un addestramento o un esame finito dopo l'ultimo backup verificato (muStato preso).
func lavoroDaSalvare() bool {
	for _, v := range stato.Valutazioni {
		if v.Stato == "in corso" || (!v.Finito.IsZero() && v.Finito.After(stato.UltimoBackup)) {
			return true
		}
	}
	return false
}

func chiudiConto(m *Macchina) {
	stato.Spese = append(stato.Spese, Spesa{Macchina: m.UUID, Dal: m.Creata, Al: time.Now(), Dollari: tondo(oreAccesa(m) * m.PrezzoOra)})
	stato.Macchina = nil
}

func raccogli(v *Valutazione, p Progresso) {
	muLav.Lock()
	defer muLav.Unlock()
	cartellaV := radiceMacchina + "/" + v.ID
	leggi := func(f string) string {
		out, _ := comando("cat "+f+" 2>/dev/null", 2*time.Minute)
		return out
	}
	var prima, dopo map[string]Risposta
	if v.Tipo == "addestramento" {
		prima = leggiRisposte(leggi("$(ls " + cartellaV + "/esame-prima/risposte-*.jsonl 2>/dev/null | tail -1)"))
		dopo = leggiRisposte(leggi(cartellaV + "/esame-dopo/risposte-1.jsonl"))
		v.Adattatore = strings.TrimSpace(leggi(cartellaV + "/adattatore-finale"))
		v.Perdita = nil
		passo := 0
		for g := 1; g <= v.Giri; g++ {
			sc := bufio.NewScanner(strings.NewReader(leggi(fmt.Sprintf("%s/passi-%d.jsonl", cartellaV, g))))
			for sc.Scan() {
				var r struct {
					Perdita float64 `json:"perdita"`
				}
				if json.Unmarshal(sc.Bytes(), &r) == nil {
					passo++
					v.Perdita = append(v.Perdita, [2]float64{float64(passo), r.Perdita})
				}
			}
		}
	} else {
		prima = leggiRisposte(leggi(cartellaV + "/risposte-0.jsonl"))
		dopo = leggiRisposte(leggi(cartellaV + "/risposte-1.jsonl"))
		if len(dopo) == 0 {
			dopo = nil
		}
	}
	muStato.Lock()
	defer muStato.Unlock()
	domande, _ := domandeDi(v)
	riempi(v, domande, prima, dopo)
	v.Finito = time.Now()
	v.Messaggio = p.Messaggio
	switch {
	case p.Lavoro == "fermato":
		v.Stato = "fermato"
	case p.Esito == "ok":
		v.Stato = "finito"
	default:
		v.Stato = "errore"
	}
	ricalcola(v)
	if v.Stato == "finito" && v.Tipo == "addestramento" {
		for _, nome := range v.File {
			for _, f := range stato.File {
				if f.ID == nome && f.Stato == "approvato" {
					f.Stato = "addestrato"
				}
			}
		}
	}
	_ = salvaStato()
	if v.Stato == "finito" && v.Tipo == "addestramento" && v.Esito == "promosso" && v.Adattatore != "" {
		muStato.Unlock() // comando() legge lo stato: niente lucchetto durante l'SSH
		_, err := comando("bash "+radiceMacchina+"/pc/mira-pc.sh promuovi "+cita(v.Adattatore), time.Minute)
		muStato.Lock()
		if err == nil {
			v.Promosso = true
			_ = salvaStato()
		}
	}
}

// Le domande dell'esame di una valutazione: salvate al momento dell'avvio (file/esame-<id>.jsonl).
func domandeDi(v *Valutazione) ([]Esempio, error) {
	return leggiEsempi("esame-" + strings.ReplaceAll(v.ID, "/", "-"))
}

// ---------------- API ----------------

func apiStato(r *http.Request) (any, error) {
	muStato.Lock()
	defer muStato.Unlock()
	muVivo.Lock()
	vv := vivo
	muVivo.Unlock()
	out := map[string]any{
		"chiavi":         map[string]bool{"thunder": segreti.Thunder != "", "hf": segreti.HF != ""},
		"spesa_totale":   tondo(spesaTotale()),
		"credito":        stato.Credito,
		"vivo":           vv,
		"file":           stato.File,
		"backup":         map[string]any{"quando": stato.UltimoBackup, "dove": stato.BackupDove, "da_salvare": lavoroDaSalvare()},
		"spegni_da_sola": stato.SpegniDaSola,
	}
	if !stato.CreditoQuando.IsZero() {
		out["credito_stimato"] = tondo(stato.Credito - spesaDal(stato.CreditoQuando))
		out["credito_quando"] = stato.CreditoQuando
	}
	if m := stato.Macchina; m != nil {
		out["macchina"] = map[string]any{"uuid": m.UUID, "nome": m.Nome, "prezzo_ora": m.PrezzoOra, "creata": m.Creata,
			"minuti": int(time.Since(m.Creata).Minutes()), "spesa": tondo(oreAccesa(m) * m.PrezzoOra), "schede": max(1, m.Schede)}
	}
	var vals []map[string]any
	for i := len(stato.Valutazioni) - 1; i >= 0 && len(vals) < 30; i-- {
		v := stato.Valutazioni[i]
		vals = append(vals, map[string]any{"id": v.ID, "tipo": v.Tipo, "quando": v.Quando, "stato": v.Stato, "esito": v.Esito,
			"prima": v.Prima, "dopo": v.Dopo, "giri": v.Giri, "esempi": v.Esempi, "partenza": v.Partenza, "promosso": v.Promosso,
			"messaggio": v.Messaggio, "riassunto": riassunto(v)})
	}
	out["valutazioni"] = vals
	return out, nil
}

func apiChiavi(r *http.Request) (any, error) {
	var c struct {
		Thunder, HF  string
		Credito      *float64
		SpegniDaSola *bool `json:"spegni_da_sola"`
	}
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	if t := strings.TrimSpace(c.Thunder); t != "" {
		vecchia := segreti.Thunder
		segreti.Thunder = t
		if _, err := listaThunder(); err != nil {
			segreti.Thunder = vecchia
			return nil, fmt.Errorf("chiave Thunder non accettata: %v", err)
		}
	}
	if h := strings.TrimSpace(c.HF); h != "" {
		if !strings.HasPrefix(h, "hf_") {
			return nil, fmt.Errorf("il token di Hugging Face comincia con «hf_»")
		}
		segreti.HF = h
	}
	if err := salvaSegreti(); err != nil {
		return nil, err
	}
	muStato.Lock()
	defer muStato.Unlock()
	if c.Credito != nil {
		stato.Credito, stato.CreditoQuando = *c.Credito, time.Now()
	}
	if c.SpegniDaSola != nil {
		stato.SpegniDaSola = *c.SpegniDaSola
	}
	return map[string]bool{"ok": true}, salvaStato()
}

func apiOfferte(r *http.Request) (any, error) {
	if segreti.Thunder == "" {
		return nil, fmt.Errorf("prima metti la chiave di Thunder in Impostazioni")
	}
	return offerteThunder()
}

func apiAccendi(r *http.Request) (any, error) {
	var c struct{ Chiave string }
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	if segreti.HF == "" {
		return nil, fmt.Errorf("prima metti il token di Hugging Face in Impostazioni: serve alla macchina per scaricare Mira")
	}
	muLav.Lock()
	defer muLav.Unlock()
	muStato.Lock()
	gia := stato.Macchina != nil
	muStato.Unlock()
	if gia {
		return nil, fmt.Errorf("c'è già una macchina accesa")
	}
	off, err := offerteThunder()
	if err != nil {
		return nil, err
	}
	for _, o := range off {
		if o.Chiave == c.Chiave {
			uuid, indice, err := creaThunder(o)
			if err != nil {
				return nil, err
			}
			muStato.Lock()
			defer muStato.Unlock()
			stato.Macchina = &Macchina{UUID: uuid, Indice: indice, GPU: o.GPU, Nome: o.Nome, PrezzoOra: o.PrezzoOra, Schede: max(1, o.Schede), Creata: time.Now()}
			go func() { time.Sleep(20 * time.Second); controlla1() }()
			return map[string]any{"ok": true, "uuid": uuid}, salvaStato()
		}
	}
	return nil, fmt.Errorf("questa scheda non è più disponibile: ricarica l'elenco")
}

func spegniMacchina(senzaBackup bool) (any, error) {
	muStato.Lock()
	m := stato.Macchina
	daSalvare := lavoroDaSalvare()
	muStato.Unlock()
	if m == nil {
		return nil, fmt.Errorf("nessuna macchina accesa")
	}
	if daSalvare && !senzaBackup {
		return nil, fmt.Errorf("c'è lavoro non ancora salvato su Hugging Face: fai prima «Salva» (oppure conferma che vuoi perderlo)")
	}
	indice, _, err := indiceDi(m.UUID)
	if err != nil {
		return nil, err
	}
	if indice != "" {
		if err := eliminaThunder(indice); err != nil {
			return nil, err
		}
	}
	muStato.Lock()
	defer muStato.Unlock()
	spesa := tondo(oreAccesa(m) * m.PrezzoOra)
	chiudiConto(m)
	return map[string]any{"ok": true, "spesa": spesa}, salvaStato()
}

func apiSpegni(r *http.Request) (any, error) {
	var c struct {
		Conferma    bool
		SenzaBackup bool `json:"senza_backup"`
	}
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	if !c.Conferma {
		return nil, fmt.Errorf("manca la conferma")
	}
	return spegniMacchina(c.SenzaBackup)
}

func apiPrepara(r *http.Request) (any, error) {
	return map[string]bool{"ok": true}, avviaLavoro("prepara")
}

func apiCarica(r *http.Request) (any, error) {
	if err := r.ParseMultipartForm(64 << 20); err != nil {
		return nil, fmt.Errorf("caricamento non riuscito: %v", err)
	}
	tipo := r.FormValue("tipo")
	if tipo != "esame" {
		tipo = "addestramento"
	}
	licenza := r.FormValue("licenza")
	var rapporti []map[string]any
	for _, fh := range r.MultipartForm.File["file"] {
		f, err := fh.Open()
		if err != nil {
			continue
		}
		b, _ := io.ReadAll(io.LimitReader(f, 4<<30))
		f.Close()
		pezzi, err := apriCaricamento(fh.Filename, b, licenza)
		if err != nil {
			rapporti = append(rapporti, map[string]any{"nome": fh.Filename, "errore": err.Error()})
			continue
		}
		for _, p := range pezzi {
			es, rap := controlla(p.Nome, p.Dati, tipo, p.Licenza)
			voce := map[string]any{"nome": p.Nome, "rapporto": rap}
			if rap.Errore != "" || len(es) == 0 {
				if rap.Errore == "" {
					rap.Errore = "nessun esempio valido nel file"
				}
				voce["errore"] = rap.Errore
				rapporti = append(rapporti, voce)
				continue
			}
			id := strconv.FormatInt(time.Now().UnixNano(), 36)
			if err := scriviEsempi(id, es); err != nil {
				return nil, err
			}
			fd := &FileDati{ID: id, Nome: p.Nome, Tipo: tipo, Stato: "da approvare", Esempi: len(es), Rapporto: rap, Caricato: time.Now()}
			muStato.Lock()
			stato.File = append(stato.File, fd)
			_ = salvaStato()
			muStato.Unlock()
			voce["id"] = id
			rapporti = append(rapporti, voce)
		}
	}
	return map[string]any{"rapporti": rapporti}, nil
}

func scriviEsempi(id string, es []Esempio) error {
	f, err := os.Create(percorsoFile(id))
	if err != nil {
		return err
	}
	defer f.Close()
	w := bufio.NewWriter(f)
	for _, e := range es {
		b, _ := json.Marshal(e)
		w.Write(b)
		w.WriteByte('\n')
	}
	return w.Flush()
}

func leggiEsempi(id string) ([]Esempio, error) {
	f, err := os.Open(percorsoFile(id))
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []Esempio
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 256<<20)
	for sc.Scan() {
		var e Esempio
		if json.Unmarshal(sc.Bytes(), &e) == nil {
			out = append(out, e)
		}
	}
	return out, sc.Err()
}

func apiFile(r *http.Request) (any, error) {
	var c struct{ ID, Azione string }
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	muStato.Lock()
	defer muStato.Unlock()
	f, err := trovaFile(c.ID)
	if err != nil {
		return nil, err
	}
	switch c.Azione {
	case "approva":
		if f.Tipo == "esame" {
			f.Stato = "esame"
		} else {
			f.Stato = "approvato"
		}
	case "scarta":
		f.Stato = "scartato"
	case "addestrato":
		f.Stato = "addestrato"
	case "riapprova":
		f.Stato = "approvato"
	case "leggi":
		es, err := leggiEsempi(f.ID)
		if len(es) > 50 {
			es = es[:50]
		}
		return map[string]any{"esempi": es}, err
	case "elimina":
		for i, x := range stato.File {
			if x.ID == f.ID {
				stato.File = append(stato.File[:i], stato.File[i+1:]...)
				break
			}
		}
		_ = os.Remove(percorsoFile(f.ID))
	default:
		return nil, fmt.Errorf("azione sconosciuta")
	}
	return map[string]bool{"ok": true}, salvaStato()
}

// lotto: esempi approvati (senza doppioni e senza le domande dell'esame, come lotto.sh di Surrexi).
func lotto() ([]Esempio, []string, map[string]int, int, error) {
	esame, _, err := esameCorrente()
	if err != nil {
		return nil, nil, nil, 0, err
	}
	domEsame := map[string]bool{}
	for _, e := range esame {
		domEsame[ultimaDomanda(e.Messages)] = true
	}
	visti := map[string]bool{}
	var out []Esempio
	var ids []string
	lingue := map[string]int{}
	tolte := 0
	for _, f := range stato.File {
		if f.Tipo != "addestramento" || f.Stato != "approvato" {
			continue
		}
		es, err := leggiEsempi(f.ID)
		if err != nil {
			return nil, nil, nil, 0, err
		}
		ids = append(ids, f.ID)
		for _, e := range es {
			if visti[e.ID] {
				continue
			}
			if domEsame[ultimaDomanda(e.Messages)] {
				tolte++
				continue
			}
			visti[e.ID] = true
			if e.Meta == nil {
				e.Meta = map[string]string{}
			}
			e.Meta["file"] = f.Nome
			lingue[e.Meta["lingua"]]++
			out = append(out, e)
		}
	}
	return out, ids, lingue, tolte, nil
}

type Stima struct {
	Esempi        int            `json:"esempi"`
	SenzaPensiero int            `json:"senza_pensiero"`
	Domande       int            `json:"domande"`
	TolteEsame    int            `json:"tolte_esame"`
	Lingue        map[string]int `json:"lingue"`
	Minuti        int            `json:"minuti"`
	Costo         float64        `json:"costo"`
	PrezzoOra     float64        `json:"prezzo_ora"`
	Schede        int            `json:"schede"`
	Avvisi        []string       `json:"avvisi"`
}

// Resa con più schede rispetto a una (1 = raddoppio perfetto). Valori PROVVISORI per l'addestramento con una
// copia di Mira per scheda e somma dei soli gradienti dell'adattatore (pochi MB a passo): vanno sostituiti con
// quelli misurati sulla prova vera con più A100.
var resaSchede = map[int]float64{1: 1, 2: 0.95, 4: 0.9, 8: 0.85}

func resa(n int) float64 {
	if r, ok := resaSchede[n]; ok {
		return r
	}
	return 0.85
}

// Tempi misurati il 13/12 sulla A100 (guida, punto 10): ragionamento ~1.000 esempi in 40-60 min, addestramento
// ~85 esempi al minuto + ~5 min di caricamento per giro, conversione ~5 min, esame ~3 min di avvio + domande.
func stimaDi(giri, schede int) (Stima, error) {
	muStato.Lock()
	defer muStato.Unlock()
	es, _, lingue, tolte, err := lotto()
	if err != nil {
		return Stima{}, err
	}
	esame, _, _ := esameCorrente()
	s := Stima{Esempi: len(es), Domande: len(esame), TolteEsame: tolte, Lingue: lingue}
	for _, e := range es {
		if e.Messages[len(e.Messages)-1].Reasoning == "" {
			s.SenzaPensiero++
		}
	}
	// Schede: quelle della macchina accesa (o meno, se scelte); senza macchina quelle chieste, a 1,09 $/h l'una.
	prezzo, tutte := 1.09, 0
	if m := stato.Macchina; m != nil {
		prezzo, tutte = m.PrezzoOra, max(1, m.Schede)
	}
	if schede < 1 || (tutte > 0 && schede > tutte) {
		schede = max(1, tutte)
	}
	if stato.Macchina == nil {
		prezzo *= float64(schede)
	}
	s.Schede = schede
	// Le parti che si dividono fra le schede (ragionamento, passi di addestramento, domande d'esame) vanno
	// più veloci di circa N × resa; caricamento dei pesi e conversione restano uguali.
	v := float64(schede) * resa(schede)
	min := 0.0
	if s.SenzaPensiero > 0 {
		min += 3 + float64(s.SenzaPensiero)*0.05/v
	}
	min += float64(giri) * (5 + float64(len(es))/85/v)
	min += 5
	if len(esame) > 0 {
		min += 2 * (3 + math.Ceil(float64(len(esame))/(4*float64(schede)))*1.5)
	}
	s.Minuti = int(math.Ceil(min))
	s.PrezzoOra = prezzo
	s.Costo = tondo(min / 60 * prezzo)
	if len(es) > 0 {
		if en := lingue["en"] * 100 / len(es); en < 70 || en > 90 {
			s.Avvisi = append(s.Avvisi, fmt.Sprintf("Lingue: inglese al %d%% (la tua regola è circa 80%% inglese e 20%% le altre).", en))
		}
		perFile := map[string]int{}
		for _, e := range es {
			perFile[e.Meta["file"]]++
		}
		for f, n := range perFile {
			if len(perFile) > 1 && n*4 > len(es) {
				s.Avvisi = append(s.Avvisi, fmt.Sprintf("Il file «%s» è il %d%% del totale (regola: nessuna categoria oltre il 25%%).", f, n*100/len(es)))
			}
		}
	}
	if len(esame) == 0 {
		s.Avvisi = append(s.Avvisi, "Nessun file d'esame approvato: non ci sarà il confronto prima/dopo e l'adattatore non verrà promosso da solo.")
	}
	sort.Strings(s.Avvisi)
	return s, nil
}

func apiStima(r *http.Request) (any, error) {
	g, _ := strconv.Atoi(r.URL.Query().Get("giri"))
	if g < 1 {
		g = 1
	}
	n, _ := strconv.Atoi(r.URL.Query().Get("schede"))
	return stimaDi(g, n)
}

func jsonl[T any](righe []T) io.Reader {
	pr, pw := io.Pipe()
	go func() {
		w := bufio.NewWriter(pw)
		for _, x := range righe {
			b, _ := json.Marshal(x)
			w.Write(b)
			w.WriteByte('\n')
		}
		pw.CloseWithError(w.Flush())
	}()
	return pr
}

type rigaEsame struct {
	ID       string `json:"id"`
	Messages []Msg  `json:"messages"`
	MaxToken int    `json:"max_token,omitempty"`
}

type rigaDati struct {
	Messages []Msg             `json:"messages"`
	Meta     map[string]string `json:"meta"`
}

func pronta() error {
	muVivo.Lock()
	defer muVivo.Unlock()
	if !vivo.Raggiunta {
		return fmt.Errorf("la macchina non risponde ancora: aspetta che sia accesa")
	}
	if !vivo.Pronto {
		return fmt.Errorf("la macchina si sta ancora preparando (scarica Mira): aspetta «Macchina pronta»")
	}
	var p Progresso
	_ = json.Unmarshal(vivo.Progresso, &p)
	if p.Attivo {
		return fmt.Errorf("c'è già un lavoro in corso (%s)", p.Lavoro)
	}
	return nil
}

func avvia(tipo string, giri int, partenza string, schede int) (any, error) {
	if err := pronta(); err != nil {
		return nil, err
	}
	muLav.Lock()
	defer muLav.Unlock()
	muStato.Lock()
	es, ids, _, _, err := lotto()
	esame, nomiEsame, err2 := esameCorrente()
	prezzo := 0.0
	if stato.Macchina != nil {
		prezzo = stato.Macchina.PrezzoOra
	}
	muStato.Unlock()
	if err != nil || err2 != nil {
		return nil, fmt.Errorf("file non leggibili: %v %v", err, err2)
	}
	if tipo == "addestramento" && len(es) == 0 {
		return nil, fmt.Errorf("nessun file approvato da addestrare")
	}
	if tipo == "esame" && len(esame) == 0 {
		return nil, fmt.Errorf("nessun file d'esame approvato")
	}
	nome := time.Now().UTC().Format("20060102-150405")
	cartellaV := "giri/" + nome
	if tipo == "esame" {
		cartellaV = "esami/" + nome
	}
	if err := scriviEsempi("esame-"+strings.ReplaceAll(cartellaV, "/", "-"), esame); err != nil {
		return nil, err
	}
	c, err := collega()
	if err != nil {
		return nil, err
	}
	defer c.Close()
	var re []rigaEsame
	for _, e := range esame {
		re = append(re, rigaEsame{ID: e.ID, Messages: e.Messages, MaxToken: e.MaxToken})
	}
	if err := inviaFile(c, radiceMacchina+"/dati/esame.jsonl", jsonl(re), ""); err != nil {
		return nil, err
	}
	if tipo == "addestramento" {
		var rd []rigaDati
		for _, e := range es {
			rd = append(rd, rigaDati{Messages: e.Messages, Meta: e.Meta})
		}
		if err := inviaFile(c, radiceMacchina+"/dati/dati.jsonl", jsonl(rd), ""); err != nil {
			return nil, err
		}
	}
	c.Close()
	v := &Valutazione{ID: cartellaV, Tipo: tipo, Quando: time.Now().Add(-5 * time.Second), Giri: giri, Partenza: partenza,
		Esempi: len(es), File: ids, Stato: "in corso", PrezzoOra: prezzo, Schede: schede}
	if tipo == "esame" {
		v.File = nomiEsame
		err = avviaLavoro("esame", partenza, nome)
	} else {
		err = avviaLavoro("addestra", strconv.Itoa(giri), partenza, nome, strconv.Itoa(schede))
	}
	if err != nil {
		return nil, err
	}
	muStato.Lock()
	defer muStato.Unlock()
	stato.Valutazioni = append(stato.Valutazioni, v)
	stato.UltimoLavoro = time.Now()
	go func() { time.Sleep(5 * time.Second); controlla1() }()
	return map[string]any{"ok": true, "id": v.ID}, salvaStato()
}

func partenzaValida(p string) string {
	switch p {
	case "nuovo", "giro1", "ultimo":
		return p
	}
	return "ultimo"
}

func apiAddestra(r *http.Request) (any, error) {
	var c struct {
		Giri     int
		Partenza string
		Schede   int
	}
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	if c.Giri < 1 || c.Giri > 3 {
		return nil, fmt.Errorf("giri: 1, 2 o 3")
	}
	muStato.Lock()
	tutte := 1
	if stato.Macchina != nil {
		tutte = max(1, stato.Macchina.Schede)
	}
	muStato.Unlock()
	if c.Schede < 1 || c.Schede > tutte {
		c.Schede = tutte
	}
	return avvia("addestramento", c.Giri, partenzaValida(c.Partenza), c.Schede)
}

func apiEsame(r *http.Request) (any, error) {
	var c struct{ Adattatore string }
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	return avvia("esame", 0, partenzaValida(c.Adattatore), 0)
}

func apiSalva(r *http.Request) (any, error) {
	muVivo.Lock()
	ok := vivo.Raggiunta
	var p Progresso
	_ = json.Unmarshal(vivo.Progresso, &p)
	muVivo.Unlock()
	if !ok {
		return nil, fmt.Errorf("la macchina non risponde")
	}
	if p.Attivo {
		return nil, fmt.Errorf("aspetta che finisca il lavoro in corso (%s)", p.Lavoro)
	}
	return map[string]bool{"ok": true}, avviaLavoro("salva", time.Now().UTC().Format("20060102-1504"))
}

func apiFerma(r *http.Request) (any, error) {
	var c struct{ Conferma bool }
	if err := leggiJSON(r, &c); err != nil || !c.Conferma {
		return nil, fmt.Errorf("manca la conferma")
	}
	out, err := comando("bash "+radiceMacchina+"/pc/mira-pc.sh ferma", time.Minute)
	if err != nil {
		return nil, fmt.Errorf("%v %s", err, out)
	}
	go controlla1()
	return map[string]bool{"ok": true}, nil
}

func trovaVal(id string) *Valutazione {
	for _, v := range stato.Valutazioni {
		if v.ID == id {
			return v
		}
	}
	return nil
}

func apiValutazione(r *http.Request) (any, error) {
	muStato.Lock()
	defer muStato.Unlock()
	v := trovaVal(r.URL.Query().Get("id"))
	if v == nil {
		return nil, fmt.Errorf("valutazione non trovata")
	}
	voti := map[string]bool{}
	for k, x := range stato.Voti {
		if strings.HasPrefix(k, v.ID+"|") {
			voti[strings.TrimPrefix(k, v.ID+"|")] = x
		}
	}
	return map[string]any{"valutazione": v, "voti": voti, "riassunto": riassunto(v)}, nil
}

func apiVoto(r *http.Request) (any, error) {
	var c struct {
		Val, Dom, Lato string
		Giusta         *bool
	}
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	muStato.Lock()
	defer muStato.Unlock()
	v := trovaVal(c.Val)
	if v == nil || (c.Lato != "prima" && c.Lato != "dopo") {
		return nil, fmt.Errorf("voto non valido")
	}
	k := c.Val + "|" + c.Dom + "|" + c.Lato
	if c.Giusta == nil {
		delete(stato.Voti, k)
	} else {
		stato.Voti[k] = *c.Giusta
	}
	ricalcola(v)
	return map[string]any{"prima": v.Prima, "dopo": v.Dopo, "esito": v.Esito, "riassunto": riassunto(v)}, salvaStato()
}

// apiPromuovi: Andrei decide a mano che un adattatore diventa quello di partenza (es. giro senza esame).
func apiPromuovi(r *http.Request) (any, error) {
	var c struct{ Val string }
	if err := leggiJSON(r, &c); err != nil {
		return nil, err
	}
	muStato.Lock()
	v := trovaVal(c.Val)
	muStato.Unlock()
	if v == nil || v.Adattatore == "" {
		return nil, fmt.Errorf("questo giro non ha un adattatore")
	}
	if _, err := comando("bash "+radiceMacchina+"/pc/mira-pc.sh promuovi "+cita(v.Adattatore), time.Minute); err != nil {
		return nil, err
	}
	muStato.Lock()
	defer muStato.Unlock()
	v.Promosso = true
	return map[string]bool{"ok": true}, salvaStato()
}

func apiChiudi(r *http.Request) (any, error) {
	go func() { time.Sleep(300 * time.Millisecond); os.Exit(0) }()
	return map[string]bool{"ok": true}, nil
}
