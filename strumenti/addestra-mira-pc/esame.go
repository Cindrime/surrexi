package main

// Esame e punteggi, come «Com'è andata» del pannello di Surrexi (aehtra_valuta.py): le domande sono solo quelle
// dei file d'esame di Andrei; si conta «giuste su totale» prima e dopo l'addestramento, per materia, con la
// differenza. Domande con risposta attesa breve: correzione automatica (risposta normalizzata uguale o contenuta,
// gruppi «tutte», parole «nessuna»). Domande senza risposta breve (testi lunghi): voto a mano di Andrei.
// Se dopo l'addestramento Mira fa meno giuste di prima, l'adattatore nuovo NON diventa quello di partenza.

import (
	"bufio"
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strings"
	"time"
	"unicode"

	unorm "golang.org/x/text/unicode/norm"
)

type Risposta struct {
	Testo    string `json:"testo"`
	Pensiero string `json:"pensiero,omitempty"`
	Fine     string `json:"fine"`
	Giusta   *bool  `json:"giusta"` // nil = da votare a mano
	Auto     bool   `json:"auto"`
}

type DomandaEsito struct {
	ID      string    `json:"id"`
	Domanda string    `json:"domanda"`
	Materia string    `json:"materia"`
	Attese  []string  `json:"attese"`
	Prima   *Risposta `json:"prima"`
	Dopo    *Risposta `json:"dopo"`
}

type Punteggio struct {
	Giuste   int               `json:"giuste"`
	Totale   int               `json:"totale"`
	DaVotare int               `json:"da_votare"`
	Materie  map[string][2]int `json:"materie"` // materia → [giuste, totale]
}

type Valutazione struct {
	ID         string          `json:"id"`   // cartella sulla macchina (giri/<data> o esami/<data>)
	Tipo       string          `json:"tipo"` // addestramento | esame
	Quando     time.Time       `json:"quando"`
	Finito     time.Time       `json:"finito"`
	Giri       int             `json:"giri"`
	Partenza   string          `json:"partenza"`
	Esempi     int             `json:"esempi"`
	File       []string        `json:"file"`
	Adattatore string          `json:"adattatore"`
	Stato      string          `json:"stato"` // in corso | finito | errore | fermato
	Messaggio  string          `json:"messaggio"`
	Esito      string          `json:"esito"`   // promosso | peggiorato | senza esame | esame
	Perdita    [][2]float64    `json:"perdita"` // [passo globale, perdita]
	Prima      *Punteggio      `json:"prima"`
	Dopo       *Punteggio      `json:"dopo"`
	Domande    []*DomandaEsito `json:"domande"`
	Promosso   bool            `json:"promosso"`
	PrezzoOra  float64         `json:"prezzo_ora"`
	Schede     int             `json:"schede"`
}

var nonAlfa = regexp.MustCompile(`[^a-z0-9]+`)

func norm(s string) string { // come norm() di aehtra_valuta.py: minuscole, senza accenti, solo lettere e cifre
	s = strings.ReplaceAll(strings.ToLower(s), "ß", "ss")
	var b strings.Builder
	for _, r := range unorm.NFD.String(s) {
		if !unicode.Is(unicode.Mn, r) {
			b.WriteRune(r)
		}
	}
	return strings.TrimSpace(nonAlfa.ReplaceAllString(b.String(), " "))
}

func contiene(testo, parola string) bool {
	p := norm(parola)
	return p != "" && strings.Contains(" "+testo+" ", " "+p+" ")
}

func alternative(attese []string) []string {
	var out []string
	for _, a := range attese {
		if len([]rune(a)) <= 200 {
			for _, p := range strings.Split(a, "|") {
				if p = strings.TrimSpace(p); p != "" {
					out = append(out, p)
				}
			}
		}
	}
	return out
}

// automatica: la domanda si corregge da sola se ha risposte attese brevi o gruppi di parole.
func automatica(e Esempio) bool {
	return len(alternative(e.Attese)) > 0 || len(e.Tutte) > 0 || len(e.Nessuna) > 0
}

func correggi(e Esempio, risposta string) *bool {
	if !automatica(e) {
		return nil
	}
	t := norm(risposta)
	ok := true
	if alt := alternative(e.Attese); len(alt) > 0 {
		trovata := false
		for _, a := range alt {
			if norm(a) == t || contiene(t, a) {
				trovata = true
				break
			}
		}
		ok = trovata
	}
	for _, g := range e.Tutte {
		uno := false
		for _, x := range g {
			if contiene(t, x) {
				uno = true
			}
		}
		ok = ok && uno
	}
	for _, x := range e.Nessuna {
		if contiene(t, x) {
			ok = false
		}
	}
	if strings.TrimSpace(risposta) == "" {
		ok = false
	}
	return &ok
}

// esameCorrente: tutte le domande dei file d'esame approvati (stato «esame»).
func esameCorrente() ([]Esempio, []string, error) {
	var out []Esempio
	var nomi []string
	for _, f := range stato.File {
		if f.Tipo != "esame" || f.Stato != "esame" {
			continue
		}
		es, err := leggiEsempi(f.ID)
		if err != nil {
			return nil, nil, err
		}
		out = append(out, es...)
		nomi = append(nomi, f.Nome)
	}
	return out, nomi, nil
}

func leggiRisposte(testo string) map[string]Risposta {
	out := map[string]Risposta{}
	sc := bufio.NewScanner(strings.NewReader(testo))
	sc.Buffer(make([]byte, 1<<20), 64<<20)
	for sc.Scan() {
		var r struct {
			ID       string `json:"id"`
			Risposta string `json:"risposta"`
			Pensiero string `json:"pensiero"`
			Fine     string `json:"fine"`
		}
		if json.Unmarshal(sc.Bytes(), &r) == nil && r.ID != "" {
			out[r.ID] = Risposta{Testo: r.Risposta, Pensiero: r.Pensiero, Fine: r.Fine}
		}
	}
	return out
}

// riempi mette le risposte nella valutazione e corregge quelle automatiche.
func riempi(v *Valutazione, domande []Esempio, prima, dopo map[string]Risposta) {
	v.Domande = nil
	for _, e := range domande {
		d := &DomandaEsito{ID: e.ID, Domanda: e.Messages[len(e.Messages)-1].Content, Materia: e.Materia, Attese: e.Attese}
		for _, coppia := range []struct {
			m   map[string]Risposta
			dst **Risposta
		}{{prima, &d.Prima}, {dopo, &d.Dopo}} {
			if coppia.m == nil {
				continue
			}
			if r, ok := coppia.m[e.ID]; ok {
				r.Giusta = correggi(e, r.Testo)
				r.Auto = r.Giusta != nil
				*coppia.dst = &r
			}
		}
		v.Domande = append(v.Domande, d)
	}
	ricalcola(v)
}

// ricalcola i punteggi con i voti a mano (stato.Voti) e decide l'esito. Una domanda entra nel conto solo quando
// è decisa da tutti e due i lati (prima e dopo), così i due punteggi hanno sempre lo stesso totale.
func ricalcola(v *Valutazione) {
	giudizio := func(d *DomandaEsito, lato string) (*Risposta, *bool) {
		r := d.Prima
		if lato == "dopo" {
			r = d.Dopo
		}
		if r == nil {
			return nil, nil
		}
		if r.Giusta != nil {
			return r, r.Giusta
		}
		if voto, ok := stato.Voti[v.ID+"|"+d.ID+"|"+lato]; ok {
			return r, &voto
		}
		return r, nil
	}
	nuovo := func() *Punteggio { return &Punteggio{Materie: map[string][2]int{}} }
	P, D := nuovo(), nuovo()
	cePrima, ceDopo := false, false
	for _, d := range v.Domande {
		rp, gp := giudizio(d, "prima")
		rd, gd := giudizio(d, "dopo")
		cePrima = cePrima || rp != nil
		ceDopo = ceDopo || rd != nil
		if rp != nil && gp == nil {
			P.DaVotare++
		}
		if rd != nil && gd == nil {
			D.DaVotare++
		}
		if (rp != nil && gp == nil) || (rd != nil && gd == nil) || (rp == nil && rd == nil) {
			continue
		}
		m := d.Materia
		if m == "" {
			m = "generale"
		}
		for _, x := range []struct {
			r *Risposta
			g *bool
			p *Punteggio
		}{{rp, gp, P}, {rd, gd, D}} {
			if x.r == nil {
				continue
			}
			c := x.p.Materie[m]
			c[1]++
			x.p.Totale++
			if *x.g {
				c[0]++
				x.p.Giuste++
			}
			x.p.Materie[m] = c
		}
	}
	v.Prima, v.Dopo = nil, nil
	if cePrima {
		v.Prima = P
	}
	if ceDopo {
		v.Dopo = D
	}
	switch {
	case v.Tipo == "esame":
		v.Esito = "esame"
	case v.Stato != "finito":
		v.Esito = ""
	case v.Dopo == nil || v.Dopo.Totale == 0:
		v.Esito = "senza esame"
	case v.Prima != nil && v.Dopo.Giuste < v.Prima.Giuste:
		v.Esito = "peggiorato"
	default:
		v.Esito = "promosso"
	}
}

func riassunto(v *Valutazione) string {
	if v.Prima == nil || v.Dopo == nil {
		return ""
	}
	return fmt.Sprintf("%d su %d → %d su %d (%+d)", v.Prima.Giuste, v.Prima.Totale, v.Dopo.Giuste, v.Dopo.Totale, v.Dopo.Giuste-v.Prima.Giuste)
}

func materieOrdinate(p *Punteggio) []string {
	var m []string
	for k := range p.Materie {
		m = append(m, k)
	}
	sort.Strings(m)
	return m
}
