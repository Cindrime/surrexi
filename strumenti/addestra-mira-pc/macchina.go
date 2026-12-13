package main

// Collegamento SSH alla macchina Thunder: comandi, invio file e avvio dei lavori in sottofondo.
// I lavori girano sulla macchina con nohup/setsid: si può chiudere il programma o spegnere il PC,
// l'addestramento continua; alla riapertura il programma rilegge l'avanzamento.

import (
	"bytes"
	"embed"
	"fmt"
	"io"
	"io/fs"
	"net"
	"path"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

//go:embed macchina
var fileMacchina embed.FS

const radiceMacchina = "/workspace/r"

func collega() (*ssh.Client, error) {
	muStato.Lock()
	m := stato.Macchina
	muStato.Unlock()
	if m == nil {
		return nil, fmt.Errorf("nessuna macchina accesa")
	}
	indice, vm, err := indiceDi(m.UUID)
	if err != nil {
		return nil, err
	}
	if indice == "" {
		return nil, fmt.Errorf("la macchina non è più nell'elenco di Thunder")
	}
	if vm.IP == "" || vm.Port == 0 {
		return nil, fmt.Errorf("la macchina si sta ancora avviando (stato Thunder: %s)", vm.Status)
	}
	chiave, err := ssh.ParsePrivateKey([]byte(segreti.SSHPriv))
	if err != nil {
		return nil, err
	}
	conf := &ssh.ClientConfig{User: "ubuntu", Auth: []ssh.AuthMethod{ssh.PublicKeys(chiave)},
		// macchine nuove a ogni accensione: l'impronta non si può conoscere prima (come StrictHostKeyChecking=no nei workflow)
		HostKeyCallback: ssh.InsecureIgnoreHostKey(), Timeout: 20 * time.Second}
	c, err := ssh.Dial("tcp", net.JoinHostPort(vm.IP, fmt.Sprint(vm.Port)), conf)
	if err != nil && strings.Contains(err.Error(), "unable to authenticate") {
		// macchina creata senza la nostra chiave (o chiave persa): la si aggiunge con l'API e si riprova
		if aggiungiChiave(indice) == nil {
			time.Sleep(5 * time.Second)
			c, err = ssh.Dial("tcp", net.JoinHostPort(vm.IP, fmt.Sprint(vm.Port)), conf)
		}
	}
	if err != nil {
		return nil, fmt.Errorf("non riesco a entrare nella macchina: %v", err)
	}
	return c, nil
}

// esegui un comando e restituisce l'uscita (stdout+stderr). Con ingresso != nil lo manda sullo stdin.
func esegui(c *ssh.Client, comando string, ingresso io.Reader, limite time.Duration) (string, error) {
	s, err := c.NewSession()
	if err != nil {
		return "", err
	}
	defer s.Close()
	var out bytes.Buffer
	s.Stdout, s.Stderr = &out, &out
	if ingresso != nil {
		s.Stdin = ingresso
	}
	fatto := make(chan error, 1)
	go func() { fatto <- s.Run(comando) }()
	select {
	case err = <-fatto:
	case <-time.After(limite):
		_ = s.Signal(ssh.SIGKILL)
		err = fmt.Errorf("tempo scaduto")
	}
	return out.String(), err
}

func comando(cmd string, limite time.Duration) (string, error) {
	c, err := collega()
	if err != nil {
		return "", err
	}
	defer c.Close()
	return esegui(c, cmd, nil, limite)
}

// inviaFile scrive un file sulla macchina leggendolo dallo stdin (niente scp/sftp da installare).
func inviaFile(c *ssh.Client, destinazione string, dati io.Reader, permessi string) error {
	cmd := fmt.Sprintf("mkdir -p %s && cat > %s.tmp && mv %s.tmp %s", cita(path.Dir(destinazione)), cita(destinazione), cita(destinazione), cita(destinazione))
	if permessi != "" {
		cmd += " && chmod " + permessi + " " + cita(destinazione)
	}
	out, err := esegui(c, cmd, dati, 30*time.Minute)
	if err != nil {
		return fmt.Errorf("invio di %s non riuscito: %v %s", path.Base(destinazione), err, out)
	}
	return nil
}

func cita(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

// installaProgramma: cartella di lavoro, script e codice del programma, token di Hugging Face (file 0600).
func installaProgramma(c *ssh.Client) error {
	if out, err := esegui(c, "sudo mkdir -p /workspace/r/pc && sudo chown -R $(id -un) /workspace", nil, time.Minute); err != nil {
		return fmt.Errorf("cartella di lavoro non creata: %v %s", err, out)
	}
	err := fs.WalkDir(fileMacchina, "macchina", func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		b, _ := fileMacchina.ReadFile(p)
		perm := ""
		if strings.HasSuffix(p, ".sh") {
			perm = "755"
		}
		return inviaFile(c, radiceMacchina+"/pc/"+strings.TrimPrefix(p, "macchina/"), bytes.NewReader(b), perm)
	})
	if err != nil {
		return err
	}
	if segreti.HF != "" {
		return inviaFile(c, "/home/ubuntu/.cache/huggingface/token", strings.NewReader(segreti.HF), "600")
	}
	return nil
}

// avviaLavoro lancia mira-pc.sh in sottofondo sulla macchina.
func avviaLavoro(args ...string) error {
	c, err := collega()
	if err != nil {
		return err
	}
	defer c.Close()
	if err := installaProgramma(c); err != nil {
		return err
	}
	for i := range args {
		args[i] = cita(args[i])
	}
	cmd := fmt.Sprintf("cd %s && mkdir -p pc/log && nohup setsid bash pc/mira-pc.sh %s >> pc/log/lavori.log 2>&1 < /dev/null & echo avviato",
		radiceMacchina, strings.Join(args, " "))
	out, err := esegui(c, cmd, nil, time.Minute)
	if err != nil || !strings.Contains(out, "avviato") {
		return fmt.Errorf("lavoro non avviato: %v %s", err, out)
	}
	return nil
}
