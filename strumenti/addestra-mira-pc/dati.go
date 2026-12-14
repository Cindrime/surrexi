package main

// Controllo dei file caricati (come il pannello «File d'addestramento» di Surrexi): si leggono .jsonl, .json,
// .csv e .zip (con dentro questi), si tolgono le righe che non vanno dicendo perché, si danno gli avvisi e
// alcuni esempi da rileggere; il file resta «da approvare» finché Andrei non preme Approva.
// Formato in uscita: quello della guida (messages + reasoning_content + meta), una riga per esempio.

import (
	"archive/zip"
	"bytes"
	"crypto/sha1"
	"encoding/csv"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"path"
	"regexp"
	"sort"
	"strings"
	"unicode"
)

type Campione struct {
	Domanda      string `json:"domanda"`
	Risposta     string `json:"risposta"`
	Ragionamento bool   `json:"ragionamento"`
}

type Rapporto struct {
	Righe       int            `json:"righe"`
	Valide      int            `json:"valide"`
	Tolte       map[string]int `json:"tolte"`
	Avvisi      map[string]int `json:"avvisi"`
	Campioni    []Campione     `json:"campioni"`
	Lingue      map[string]int `json:"lingue"`
	ConPensiero int            `json:"con_pensiero"`
	Licenza     string         `json:"licenza"`
	EsameAuto   int            `json:"esame_auto"` // domande con risposta attesa: punteggio automatico
	EsameMano   int            `json:"esame_mano"` // domande senza risposta breve: voto a mano
	Errore      string         `json:"errore,omitempty"`
}

type Msg struct {
	Role      string `json:"role"`
	Content   string `json:"content"`
	Reasoning string `json:"reasoning_content,omitempty"`
}

type Esempio struct {
	ID       string            `json:"id,omitempty"`
	Messages []Msg             `json:"messages"`
	Meta     map[string]string `json:"meta,omitempty"`
	// solo esami
	Attese   []string   `json:"attese,omitempty"`
	Tutte    [][]string `json:"tutte,omitempty"`
	Nessuna  []string   `json:"nessuna,omitempty"`
	Materia  string     `json:"materia,omitempty"`
	MaxToken int        `json:"max_token,omitempty"`
}

// ---------------- licenze (regola di Andrei: solo materiale che chiede solo la citazione) ----------------

var (
	licenzaVietata  = regexp.MustCompile(`(?i)(by[-_ ]?sa|share[- ]?alike|[-_ ]nc\b|non[- ]?commercial|[-_ ]nd\b|no[- ]?deriv|odbl|\bgpl|llama|gemma|proprietar|all rights reserved|tutti i diritti)`)
	licenzaAmmessa  = regexp.MustCompile(`(?i)(cc[-_ ]?by|creative commons attribution|cc0|public domain|pubblico dominio|\bmit\b|apache|ofl|odc[-_ ]?by|unlicense|propri|mio|miei|mie\b|scritt[oi] da me)`)
	altriAssistenti = regexp.MustCompile(`(?i)(chat ?gpt|openai|gpt-?[345]|\bclaude\b|anthropic|gemini|bard\b|as an ai language model|come modello linguistico)`)
)

func giudicaLicenza(l string) (string, bool, bool) { // testo, ammessa, vietata
	l = strings.TrimSpace(l)
	if l == "" {
		return "", false, false
	}
	if licenzaVietata.MatchString(l) {
		return l, false, true
	}
	return l, licenzaAmmessa.MatchString(l), false
}

// licenzaDaTesto: un LICENSE o README dentro lo zip.
func licenzaDaTesto(t string) string {
	t = strings.ToLower(t)
	for _, c := range []struct{ cerca, nome string }{
		{"attribution-sharealike", "CC BY-SA"}, {"sharealike", "CC BY-SA"}, {"noncommercial", "CC BY-NC"},
		{"license: cc-by-sa", "CC BY-SA"}, {"license: cc-by-nc", "CC BY-NC"}, {"open database license", "ODbL"},
		{"gnu general public", "GPL"}, {"license: cc-by-4.0", "CC BY 4.0"}, {"creative commons attribution 4.0", "CC BY 4.0"},
		{"license: cc0", "CC0"}, {"cc0", "CC0"}, {"apache license", "Apache-2.0"}, {"license: apache", "Apache-2.0"},
		{"mit license", "MIT"}, {"license: mit", "MIT"}, {"odc-by", "ODC-BY"},
	} {
		if strings.Contains(t, c.cerca) {
			return c.nome
		}
	}
	return ""
}

// ---------------- lingua (campo del file o parole comuni) ----------------

var paroleLingua = map[string][]string{
	"it": {"il", "che", "di", "non", "per", "una", "sono", "della", "questo", "anche"},
	"en": {"the", "and", "is", "of", "to", "that", "you", "with", "this", "are"},
	"es": {"el", "que", "de", "los", "una", "por", "con", "para", "es", "las"},
	"fr": {"le", "les", "des", "est", "une", "pour", "que", "pas", "dans", "avec"},
	"de": {"der", "die", "und", "ist", "nicht", "das", "ein", "mit", "sie", "auch"},
	"pt": {"o", "que", "de", "não", "uma", "para", "com", "os", "é", "você"},
}

func indovinaLingua(t string) string {
	parole := strings.FieldsFunc(strings.ToLower(t), func(r rune) bool { return !unicode.IsLetter(r) })
	conti := map[string]int{}
	for _, p := range parole {
		for l, lista := range paroleLingua {
			for _, x := range lista {
				if p == x {
					conti[l]++
				}
			}
		}
	}
	meglio, max := "altra", 1
	for _, l := range []string{"en", "it", "es", "fr", "de", "pt"} {
		if conti[l] > max {
			meglio, max = l, conti[l]
		}
	}
	return meglio
}

// ---------------- lettura ----------------

func stringa(v any) string {
	switch x := v.(type) {
	case string:
		return x
	case float64, bool:
		return fmt.Sprint(x)
	case []any:
		var p []string
		for _, e := range x {
			p = append(p, stringa(e))
		}
		return strings.Join(p, " | ")
	}
	return ""
}

func primo(r map[string]any, chiavi ...string) string {
	for _, k := range chiavi {
		if s := strings.TrimSpace(stringa(r[k])); s != "" {
			return s
		}
	}
	return ""
}

func lista(v any) []string {
	switch x := v.(type) {
	case string:
		var out []string
		for _, p := range strings.Split(x, "|") {
			if p = strings.TrimSpace(p); p != "" {
				out = append(out, p)
			}
		}
		return out
	case []any:
		var out []string
		for _, e := range x {
			if s := strings.TrimSpace(stringa(e)); s != "" {
				out = append(out, s)
			}
		}
		return out
	}
	return nil
}

// righeDa: oggetti JSON da un file .jsonl, .json o .csv.
func righeDa(nome string, b []byte) ([]map[string]any, int, error) {
	b = bytes.TrimPrefix(b, []byte("\xef\xbb\xbf"))
	var out []map[string]any
	rotte := 0
	switch strings.ToLower(path.Ext(nome)) {
	case ".jsonl":
		for _, r := range strings.Split(string(b), "\n") {
			if strings.TrimSpace(r) == "" {
				continue
			}
			var m map[string]any
			if json.Unmarshal([]byte(r), &m) != nil {
				rotte++
				continue
			}
			out = append(out, m)
		}
	case ".json":
		var v any
		if err := json.Unmarshal(b, &v); err != nil {
			return nil, 0, fmt.Errorf("non è un JSON valido: %v", err)
		}
		if m, ok := v.(map[string]any); ok {
			for _, k := range []string{"data", "esempi", "rows", "domande", "examples"} {
				if a, ok := m[k].([]any); ok {
					v = a
					break
				}
			}
			if _, ancora := v.(map[string]any); ancora {
				v = []any{m}
			}
		}
		a, _ := v.([]any)
		for _, e := range a {
			if m, ok := e.(map[string]any); ok {
				out = append(out, m)
			} else {
				rotte++
			}
		}
	case ".csv":
		rd := csv.NewReader(bytes.NewReader(b))
		rd.FieldsPerRecord = -1
		if bytes.Count(b[:min(len(b), 2000)], []byte(";")) > bytes.Count(b[:min(len(b), 2000)], []byte(",")) {
			rd.Comma = ';'
		}
		tutte, err := rd.ReadAll()
		if err != nil {
			return nil, 0, fmt.Errorf("CSV non leggibile: %v", err)
		}
		if len(tutte) < 2 {
			return nil, 0, fmt.Errorf("il CSV deve avere una riga di intestazione (domanda, risposta…) e almeno un esempio")
		}
		testa := tutte[0]
		for _, r := range tutte[1:] {
			m := map[string]any{}
			for i, c := range r {
				if i < len(testa) {
					m[strings.ToLower(strings.TrimSpace(testa[i]))] = c
				}
			}
			out = append(out, m)
		}
	default:
		return nil, 0, fmt.Errorf("formato non letto (vanno bene .jsonl, .json, .csv, .zip)")
	}
	return out, rotte, nil
}

// messaggiDa: il formato chat (messages / conversations) oppure domanda+risposta.
func messaggiDa(r map[string]any) []Msg {
	var msg []Msg
	grezzi, _ := r["messages"].([]any)
	if grezzi == nil {
		grezzi, _ = r["conversations"].([]any)
	}
	for _, g := range grezzi {
		m, _ := g.(map[string]any)
		if m == nil {
			continue
		}
		ruolo := strings.ToLower(primo(m, "role", "from"))
		switch ruolo {
		case "human", "utente", "user":
			ruolo = "user"
		case "gpt", "assistant", "assistente", "bot", "model", "mira":
			ruolo = "assistant"
		case "system", "sistema":
			ruolo = "system"
		default:
			continue
		}
		msg = append(msg, Msg{Role: ruolo, Content: primo(m, "content", "value", "text"),
			Reasoning: primo(m, "reasoning_content", "reasoning", "ragionamento", "thinking")})
	}
	if len(msg) > 0 {
		return msg
	}
	if s := primo(r, "sistema", "system"); s != "" {
		msg = append(msg, Msg{Role: "system", Content: s})
	}
	d := primo(r, "domanda", "prompt", "question", "instruction", "istruzione", "input", "richiesta", "user")
	if in := primo(r, "contesto", "context"); in != "" && d != "" {
		d += "\n\n" + in
	}
	if d != "" {
		msg = append(msg, Msg{Role: "user", Content: d})
	}
	if a := primo(r, "risposta", "response", "answer", "output", "assistant", "completion"); a != "" && d != "" {
		msg = append(msg, Msg{Role: "assistant", Content: a, Reasoning: primo(r, "ragionamento", "reasoning", "reasoning_content", "thinking")})
	}
	return msg
}

func impronta(m []Msg) string {
	h := sha1.New()
	for _, x := range m {
		if x.Role != "system" {
			h.Write([]byte(x.Role + "\x00" + strings.TrimSpace(x.Content) + "\x00"))
		}
	}
	return hex.EncodeToString(h.Sum(nil))[:16]
}

func ultimaDomanda(m []Msg) string {
	for i := len(m) - 1; i >= 0; i-- {
		if m[i].Role == "user" {
			return norm(m[i].Content)
		}
	}
	return ""
}

var aethra = regexp.MustCompile(`(?i)\baethra\b`)

// controlla legge un file (già estratto) e prepara gli esempi puliti. licenzaFile = scelta da Andrei o dal LICENSE.
func controlla(nome string, b []byte, tipo, licenzaFile string) ([]Esempio, Rapporto) {
	rap := Rapporto{Tolte: map[string]int{}, Avvisi: map[string]int{}, Lingue: map[string]int{}}
	righe, rotte, err := righeDa(nome, b)
	if err != nil {
		rap.Errore = err.Error()
		return nil, rap
	}
	rap.Righe = len(righe) + rotte
	if rotte > 0 {
		rap.Tolte["riga non leggibile (JSON rotto)"] = rotte
	}
	lic, ammessa, vietata := giudicaLicenza(licenzaFile)
	rap.Licenza = lic
	if vietata {
		rap.Errore = "Licenza «" + lic + "» non ammessa: servono licenze che chiedono solo la citazione (CC BY, CC0, MIT, Apache, OFL, ODC-BY) o file tuoi."
		return nil, rap
	}
	visti := map[string]bool{}
	var out []Esempio
	corte := 0
	for _, r := range righe {
		msg := messaggiDa(r)
		meta := map[string]string{}
		if m, ok := r["meta"].(map[string]any); ok {
			for k, v := range m {
				meta[k] = stringa(v)
			}
		}
		for _, k := range []string{"lingua", "language", "lang", "categoria", "category", "fonte", "source", "licenza", "license"} {
			if s := primo(r, k); s != "" && meta[k] == "" {
				meta[k] = s
			}
		}
		lr := primo(map[string]any{"a": meta["licenza"], "b": meta["license"]}, "a", "b")
		if _, _, v := giudicaLicenza(lr); v {
			rap.Tolte["licenza della riga non ammessa ("+lr+")"]++
			continue
		}
		if len(msg) == 0 || ultimaDomanda(msg) == "" {
			rap.Tolte["manca la domanda"]++
			continue
		}
		tutto := ""
		for i := range msg {
			if aethra.MatchString(msg[i].Content) {
				msg[i].Content = aethra.ReplaceAllString(msg[i].Content, "Mira")
				rap.Avvisi["«Aethra» sostituito con «Mira»"]++
			}
			tutto += msg[i].Content + msg[i].Reasoning
		}
		if altriAssistenti.MatchString(tutto) {
			rap.Tolte["nomina altri assistenti IA (testo forse generato da loro)"]++
			continue
		}
		e := Esempio{Meta: meta}
		if tipo == "esame" {
			ult := msg[len(msg)-1]
			if ult.Role == "assistant" { // nell'esame la risposta del file è quella attesa, non si mostra a Mira
				msg = msg[:len(msg)-1]
				if a := strings.TrimSpace(ult.Content); a != "" {
					e.Attese = append(e.Attese, a)
				}
			}
			for _, k := range []string{"forme", "attese", "risposta_attesa", "attesa", "risposte_giuste"} {
				e.Attese = append(e.Attese, lista(r[k])...)
			}
			if t, ok := r["tutte"].([]any); ok {
				for _, g := range t {
					if l := lista(g); len(l) > 0 {
						e.Tutte = append(e.Tutte, l)
					}
				}
			}
			e.Nessuna = lista(r["nessuna"])
			e.Materia = primo(r, "materia", "area", "categoria", "category")
			if e.Materia == "" {
				e.Materia = meta["categoria"]
			}
			if n, ok := r["max_token"].(float64); ok {
				e.MaxToken = int(n)
			}
			if automatica(e) {
				rap.EsameAuto++
			} else {
				rap.EsameMano++
			}
		} else {
			if msg[len(msg)-1].Role != "assistant" || strings.TrimSpace(msg[len(msg)-1].Content) == "" {
				rap.Tolte["manca la risposta"]++
				continue
			}
			if len(tutto) > 16000 {
				rap.Tolte["troppo lunga (oltre ~4.000 pezzi di parola)"]++
				continue
			}
			if msg[len(msg)-1].Reasoning != "" {
				rap.ConPensiero++
			}
			if len(strings.Fields(msg[len(msg)-1].Content)) < 3 {
				corte++
			}
		}
		h := impronta(msg)
		if visti[h] {
			rap.Tolte["doppione"]++
			continue
		}
		visti[h] = true
		if lr == "" && !ammessa {
			rap.Avvisi["licenza non indicata (né nel file né nella riga)"]++
		}
		lingua := strings.ToLower(primo(map[string]any{"a": meta["lingua"], "b": meta["language"], "c": meta["lang"]}, "a", "b", "c"))
		if lingua == "" {
			lingua = indovinaLingua(tutto)
		}
		if l, ok := map[string]string{"german": "de", "tedesco": "de", "deutsch": "de", "spagnolo": "es", "spanish": "es",
			"francese": "fr", "french": "fr", "portoghese": "pt", "portuguese": "pt", "inglese": "en"}[lingua]; ok {
			lingua = l
		} else if len(lingua) > 2 && lingua != "altra" {
			lingua = lingua[:2]
		}
		meta["lingua"] = lingua
		rap.Lingue[lingua]++
		e.ID = h
		e.Messages = msg
		if e.Materia == "" && tipo == "esame" {
			e.Materia = lingua
		}
		out = append(out, e)
	}
	rap.Valide = len(out)
	if tipo != "esame" && rap.Valide > 0 {
		if senza := rap.Valide - rap.ConPensiero; senza > 0 {
			rap.Avvisi["senza ragionamento: lo aggiunge la Mira di base prima di addestrare (di solito ne scarta il 30-45%)"] = senza
		}
		if corte*10 > rap.Valide*3 {
			rap.Avvisi["risposte cortissime (meno di 3 parole): se sono tante Mira impara a rispondere corto"] = corte
		}
	}
	// esempi da rileggere: i primi 3 e 2 a metà, come nel pannello di Surrexi
	idx := []int{0, 1, 2, len(out) / 2, len(out) - 1}
	usati := map[int]bool{}
	for _, i := range idx {
		if i < 0 || i >= len(out) || usati[i] {
			continue
		}
		usati[i] = true
		m := out[i].Messages
		c := Campione{Domanda: tronca(m[len(m)-1].Content, 400)}
		if tipo == "esame" {
			c.Risposta = tronca(strings.Join(out[i].Attese, " | "), 400)
		} else if len(m) >= 2 {
			c.Domanda = tronca(m[len(m)-2].Content, 400)
			c.Risposta = tronca(m[len(m)-1].Content, 400)
			c.Ragionamento = m[len(m)-1].Reasoning != ""
		}
		rap.Campioni = append(rap.Campioni, c)
	}
	return out, rap
}

func tronca(s string, n int) string {
	r := []rune(s)
	if len(r) > n {
		return string(r[:n]) + "…"
	}
	return s
}

// Pezzo: un file (o un file dentro lo zip) pronto da controllare.
type Pezzo struct {
	Nome    string
	Dati    []byte
	Licenza string
}

func apriCaricamento(nome string, b []byte, licenzaScelta string) ([]Pezzo, error) {
	if strings.ToLower(path.Ext(nome)) != ".zip" {
		return []Pezzo{{Nome: nome, Dati: b, Licenza: licenzaScelta}}, nil
	}
	z, err := zip.NewReader(bytes.NewReader(b), int64(len(b)))
	if err != nil {
		return nil, fmt.Errorf("lo zip non si apre: %v", err)
	}
	licZip := ""
	var pezzi []Pezzo
	for _, f := range z.File {
		base := strings.ToLower(path.Base(f.Name))
		if f.FileInfo().IsDir() || strings.HasPrefix(base, ".") || strings.Contains(f.Name, "__MACOSX") {
			continue
		}
		if f.UncompressedSize64 > 2<<30 {
			return nil, fmt.Errorf("%s è troppo grande (oltre 2 GB)", f.Name)
		}
		rc, err := f.Open()
		if err != nil {
			continue
		}
		dati, _ := io.ReadAll(io.LimitReader(rc, 2<<30))
		rc.Close()
		switch {
		case strings.HasPrefix(base, "license") || strings.HasPrefix(base, "licenza") || strings.HasPrefix(base, "readme"):
			if l := licenzaDaTesto(string(dati)); l != "" && licZip == "" {
				licZip = l
			}
		case regexp.MustCompile(`\.(jsonl|json|csv)$`).MatchString(base):
			pezzi = append(pezzi, Pezzo{Nome: path.Base(f.Name), Dati: dati})
		}
	}
	if len(pezzi) == 0 {
		return nil, fmt.Errorf("nello zip non ci sono file .jsonl, .json o .csv")
	}
	sort.Slice(pezzi, func(i, j int) bool { return pezzi[i].Nome < pezzi[j].Nome })
	for i := range pezzi {
		pezzi[i].Licenza = licenzaScelta
		if pezzi[i].Licenza == "" {
			pezzi[i].Licenza = licZip
		}
	}
	return pezzi, nil
}
