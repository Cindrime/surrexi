import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import '../servizi/condividi.dart';
import '../servizi/confronto_affiancato.dart';
import '../servizi/promemoria.dart';
import '../servizi/strumenti_mira.dart';
import '../tema.dart';
import 'pc_mira.dart';
import 'obiettivi.dart';
import 'persone.dart';
import 'sorvegliate.dart';
import 'spese_macchine.dart';

/// Schermate degli strumenti di Mira (6/12/2026): foglio delle azioni rapide,
/// richieste salvate, pagina «Strumenti» del menu e statistiche personali.

/// Foglio delle azioni rapide su una risposta. Restituisce (testo visibile, istruzione).
Future<(String, String)?> scegliAzioneRapida(BuildContext context) {
  final t = Tinte.di(context);
  return showModalBottomSheet<(String, String)>(
    context: context,
    backgroundColor: t.barra,
    showDragHandle: true,
    builder: (s) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Text('Cosa faccio con questa risposta?', style: TextStyle(color: t.testo, fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          for (final a in AzioneRapida.tutte)
            ListTile(
              leading: Icon(switch (a.chiave) {
                'accorcia' => Icons.compress_rounded,
                'formale' => Icons.business_center_outlined,
                'semplice' => Icons.child_care_outlined,
                _ => Icons.format_list_bulleted,
              }, color: t.testo2),
              title: Text(a.etichetta, style: TextStyle(color: t.testo)),
              onTap: () => Navigator.pop(s, (a.etichetta, a.istruzione)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(children: [
              Icon(Icons.translate, color: t.testo2, size: 20),
              const SizedBox(width: 12),
              Text('Traduci in', style: TextStyle(color: t.testo)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in AzioneRapida.lingue.entries)
                ActionChip(
                  label: Text(e.value),
                  onPressed: () => Navigator.pop(s, ('Traduci in ${e.key}', AzioneRapida.traduci(e.key))),
                ),
            ]),
          ),
        ]),
      ),
    ),
  );
}

/// Elenco delle richieste salvate: tocca per inserirla, tieni premuto per toglierla,
/// «Salva il testo scritto» per aggiungerne una. Restituisce il testo scelto.
Future<String?> scegliRichiestaSalvata(BuildContext context, RichiesteSalvate r, {String scritto = ''}) {
  final t = Tinte.di(context);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: t.barra,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (s) => StatefulBuilder(
      builder: (s, aggiorna) {
        final l = r.elenco;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(s).size.height * .7),
            child: ListView(shrinkWrap: true, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text('Richieste salvate', style: TextStyle(color: t.testo, fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Scrivi «/» e il nome nella chat per richiamarle. Tieni premuto per toglierne una.',
                    style: TextStyle(color: t.testo3, fontSize: 12.5)),
              ),
              for (final x in l)
                ListTile(
                  title: Text('/${x.nome}', style: TextStyle(color: t.testo, fontWeight: FontWeight.w600)),
                  subtitle: Text(x.testo.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.testo3)),
                  onTap: () => Navigator.pop(s, x.testo),
                  onLongPress: () async {
                    await r.togli(x.nome);
                    aggiorna(() {});
                  },
                ),
              ListTile(
                leading: Icon(Icons.add, color: t.testo2),
                title: Text(scritto.trim().isEmpty ? 'Nuova richiesta' : 'Salva il testo scritto', style: TextStyle(color: t.testo)),
                onTap: () async {
                  final nuova = await _chiediRichiesta(s, scritto);
                  if (nuova == null) return;
                  await r.aggiungi(nuova.$1, nuova.$2);
                  aggiorna(() {});
                },
              ),
            ]),
          ),
        );
      },
    ),
  );
}

Future<(String, String)?> _chiediRichiesta(BuildContext context, String testo) async {
  final nome = TextEditingController();
  final corpo = TextEditingController(text: testo);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Nuova richiesta salvata'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome (per esempio email)', prefixText: '/')),
        TextField(controller: corpo, minLines: 2, maxLines: 6, decoration: const InputDecoration(labelText: 'Testo')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salva')),
      ],
    ),
  );
  final risultato = ok == true && RichiesteSalvate.nomeValido(nome.text).isNotEmpty && corpo.text.trim().isNotEmpty
      ? (nome.text, corpo.text)
      : null;
  nome.dispose();
  corpo.dispose();
  return risultato;
}

/// Suggerimenti sopra la barra quando si scrive «/»: tocca per inserire il testo.
class SuggerimentiRichieste extends StatelessWidget {
  final TextEditingController ctl;
  final RichiesteSalvate richieste;
  final void Function(String testo) onScelta;
  const SuggerimentiRichieste({super.key, required this.ctl, required this.richieste, required this.onScelta});

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: ctl,
      builder: (context, v, _) {
        final l = richieste.cerca(v.text);
        if (l.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: [
              for (final r in l)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: Icon(Icons.bolt, size: 16, color: kOro),
                    label: Text('/${r.nome}', style: TextStyle(fontSize: 13, color: t.testo2)),
                    tooltip: r.testo,
                    onPressed: () => onScelta(r.testo),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Scelta tra due risposte alla stessa domanda: la scelta va nei feedback.
class SceltaDueRisposte extends StatelessWidget {
  final String prima;
  final String seconda;
  final void Function(bool primaScelta) onScelta;
  final TextSpan Function(String testo, TextStyle stile) formatta;
  const SceltaDueRisposte({super.key, required this.prima, required this.seconda, required this.onScelta, required this.formatta});

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    Widget scheda(String titolo, String testo, bool prima) => Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: t.bordo), borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titolo, style: TextStyle(color: t.testo3, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text.rich(formatta(testo, TextStyle(fontSize: 15, height: 1.4, color: t.testo))),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(onPressed: () => onScelta(prima), child: const Text('Preferisco questa')),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Quale risposta è migliore?', style: TextStyle(color: t.testo, fontWeight: FontWeight.w600)),
      scheda('Risposta A', prima, true),
      scheda('Risposta B', seconda, false),
    ]);
  }
}

/// Pagina «Strumenti di Mira» dal menu.
class PaginaStrumentiMira extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaStrumentiMira({super.key, required this.surrexi});
  @override
  State<PaginaStrumentiMira> createState() => _PaginaStrumentiMiraState();
}

class _PaginaStrumentiMiraState extends State<PaginaStrumentiMira> {
  Archivio get _a => widget.surrexi.archivio;

  void _avviso(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _calendario(bool v) async {
    if (v && !await CalendarioTelefono.permesso()) {
      _avviso('Per usare il calendario consenti l\'accesso in Impostazioni › Surrexi › Calendari.');
      return;
    }
    await _a.scrivi(CalendarioTelefono.kAttivo, v ? '1' : '0');
    if (mounted) setState(() {});
  }

  Future<void> _esporta() async {
    try {
      final n = await BackupChat.esporta(widget.surrexi.conversazioni);
      if (mounted && n == 0) _avviso('Non ci sono ancora chat salvate.');
    } catch (_) {
      if (mounted) _avviso('Non sono riuscita a preparare il backup.');
    }
  }

  Future<void> _importa() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['json'], withData: true);
      final f = r?.files.single;
      if (f?.bytes == null) return;
      final (nuove, gia) = await BackupChat.importa(widget.surrexi.conversazioni, f!.bytes!);
      if (!mounted) return;
      _avviso('Importate $nuove chat${gia > 0 ? ' ($gia erano già sul telefono)' : ''}.');
    } on FormatException catch (e) {
      if (mounted) _avviso(e.message);
    } catch (_) {
      if (mounted) _avviso('Non sono riuscita a leggere il backup.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    Widget sezione(String n) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text(n.toUpperCase(), style: TextStyle(color: t.testo3, fontSize: 11.5, letterSpacing: .8, fontWeight: FontWeight.w600)),
        );
    return Scaffold(
      backgroundColor: t.sfondo,
      appBar: AppBar(backgroundColor: t.sfondo, title: const Text('Strumenti di Mira')),
      body: ListView(children: [
        sezione('Scrivere più in fretta'),
        ListTile(
          leading: const Icon(Icons.bolt),
          title: const Text('Richieste salvate'),
          subtitle: const Text('Testi pronti da richiamare con «/» nella chat'),
          onTap: () => scegliRichiestaSalvata(context, RichiesteSalvate(_a)),
        ),
        sezione('Telefono'),
        SwitchListTile(
          secondary: const Icon(Icons.record_voice_over_outlined),
          title: const Text('«Cosa ti ricordi di me»: risponde Mira'),
          subtitle: const Text('Mira ti racconta a parole quello che ricorda di te. Spento: si apre l’elenco della memoria.'),
          value: (_a.leggi(MemoriaPersonale.chiaveAParole) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(MemoriaPersonale.chiaveAParole, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.flag_outlined),
          title: const Text('Obiettivi a tappe'),
          subtitle: const Text('«Il mio obiettivo è…»: Mira lo divide in tappe con una data e il giorno di ogni tappa ti manda '
              'una notifica per vedere insieme com’è andata.'),
          value: (_a.leggi(Obiettivi.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Obiettivi.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.checklist),
          title: const Text('I tuoi obiettivi'),
          subtitle: const Text('Spunta le tappe fatte o togli un obiettivo.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaObiettivi(surrexi: widget.surrexi))),
        ),
        ListTile(
          leading: const Icon(Icons.people_outline),
          title: const Text('Persone della tua vita'),
          subtitle: const Text('Mira raggruppa i ricordi per persona, con la sua storia. «Dimentica» cancella tutto di quella persona.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaPersone(surrexi: widget.surrexi))),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.sync_problem_outlined),
          title: const Text('Dimmi quando cambio versione'),
          subtitle: const Text('Se dici una cosa diversa da quella che Mira ricordava, te lo fa notare con garbo in chat '
              'e puoi tenere il ricordo di prima con «Annulla».'),
          value: (_a.leggi(MemoriaPersonale.chiaveContraddizioni) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(MemoriaPersonale.chiaveContraddizioni, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.widgets_outlined),
          title: const Text('Siri e widget della Home'),
          subtitle: const Text('Di’ «Ehi Siri, chiedi a Mira» oppure aggiungi il widget «Mira» alla Home: '
              'nuova chat, parla, scatta una foto con un tocco.'),
          value: (_a.leggi(ComandiMira.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(ComandiMira.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.photo_album_outlined),
          title: const Text('Album del mese'),
          subtitle: const Text('«Fammi l’album del mese» (o «di novembre»): Mira racconta il mese dalle chat salvate, '
              'cosa avete deciso e creato, con le fonti web usate.'),
          value: (_a.leggi(AlbumMese.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(AlbumMese.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.manage_search),
          title: const Text('Cerca nelle chat vecchie'),
          subtitle: const Text('«In quale chat abbiamo parlato di Lisbona?», «cosa ti avevo detto sul preventivo?»: Mira cerca '
              'nelle chat salvate sul telefono e ti dice dove e quando.'),
          value: (_a.leggi(CercaChat.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(CercaChat.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.edit_document),
          title: const Text('Compila moduli PDF'),
          subtitle: const Text('Allega un modulo PDF compilabile e scrivi «compilalo»: Mira propone i valori con quello che sa '
              'di te e quello che le scrivi, tu li controlli e il telefono riempie il PDF.'),
          value: (_a.leggi(ModuloPdf.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(ModuloPdf.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate),
          title: const Text('Traduci un documento intero'),
          subtitle: const Text('Allega un file e scrivi «traduci tutto in inglese»: Mira lo traduce parte per parte e ti dà un Word.'),
          value: (_a.leggi(TraduciDocumento.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(TraduciDocumento.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.headphones_outlined),
          title: const Text('Ascolta un documento'),
          subtitle: const Text('Allega un PDF o un Word e scrivi «leggimelo»: la voce del telefono te lo legge tutto.'),
          value: (_a.leggi(AscoltaDocumento.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(AscoltaDocumento.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.receipt_long_outlined),
          title: const Text('Scontrini nel foglio spese'),
          subtitle: const Text('Manda la foto di uno o più scontrini e scrivi «aggiungili alle spese»: Mira legge negozio, data, '
              'totale e voci. «Foglio spese in Excel» ti dà il file con scontrini, voci e totali per mese e categoria.'),
          value: (_a.leggi(FoglioSpese.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(FoglioSpese.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.movie_outlined),
          title: const Text('Mira guarda i video'),
          subtitle: const Text('Nel menu + c’è «Un video»: il telefono prende fino a 8 fotogrammi distribuiti nel video e Mira li '
              'guarda in ordine con i loro tempi (senza audio). Le schermate si mandano come foto.'),
          value: (_a.leggi(FotogrammiVideo.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(FotogrammiVideo.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.school_outlined),
          title: const Text('Ripasso a intervalli'),
          subtitle: const Text('Quando finisci un ripasso, Mira ti riporta lo stesso materiale dopo 1, 3, 7, 14 e 30 giorni '
              'con una notifica, partendo dalle cose da ripassare.'),
          value: (_a.leggi(RipassoIntervalli.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(RipassoIntervalli.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.edit_note),
          title: const Text('Canvas'),
          subtitle: const Text('Sotto ogni risposta c’è «Apri nel canvas»: la risposta diventa un documento che modifichi a mano '
              'o chiedendo a Mira di cambiare tutto o solo il pezzo che selezioni (più breve, più formale, correggi…).'),
          value: (_a.leggi(Canvas.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Canvas.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.workspaces_outline),
          title: const Text('Progetti'),
          subtitle: const Text('Ogni cartella dello storico può diventare un progetto con istruzioni fisse e fino a 5 documenti: '
              'Mira li usa in tutte le chat della cartella. Apri lo storico, tocca la cartella e poi «Progetto».'),
          value: (_a.leggi(Progetto.chiaveAttiva) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Progetto.chiaveAttiva, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.query_stats),
          title: const Text('Analisi di CSV ed Excel'),
          subtitle: const Text('Allega un CSV o un Excel e chiedi «analizzalo» o «fammi un grafico delle spese per mese»: il telefono '
              'fa i conti su tutte le righe (somme, medie, totali per categoria e per mese) e Mira li spiega con i grafici.'),
          value: (_a.leggi(TabellaDati.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(TabellaDati.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.travel_explore),
          title: const Text('Naviga con la mia connessione'),
          subtitle: const Text('Quando serve cercare sul web, il telefono cerca e apre le pagine con la tua connessione '
              'e a Mira passa solo il loro testo (niente cookie, niente accessi). Spento: cerca solo il server, '
              'che dai motori di ricerca viene spesso bloccato.'),
          value: (_a.leggi(Modello.kRicercaTelefono) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Modello.kRicercaTelefono, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.explore_outlined),
          title: const Text('Navigazione autonoma'),
          subtitle: const Text('Mira decide da sola quali pagine aprire, segue i link, cerca di nuovo con altre parole se non trova '
              'e si ferma quando ha abbastanza (al massimo 6 giri e un minuto). Spenta: legge solo i primi risultati di una ricerca.'),
          value: (_a.leggi(Modello.kNavigaAutonoma) ?? '1') != '0',
          onChanged: (_a.leggi(Modello.kRicercaTelefono) ?? '1') == '0'
              ? null
              : (v) async {
                  await _a.scrivi(Modello.kNavigaAutonoma, v ? '1' : '0');
                  if (mounted) setState(() {});
                },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.format_quote_outlined),
          title: const Text('Mostra il passo della fonte'),
          subtitle: const Text('Tocca [1], [2]… nella risposta (o la fonte sotto) e vedi il passo della pagina usato da Mira, '
              'evidenziato, con il link per aprirla. È il testo già letto: niente copia fuori dall\'app. Spento: il tocco apre subito la pagina.'),
          value: (_a.leggi(Modello.kFontePassi) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Modello.kFontePassi, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fact_check_outlined),
          title: const Text('Ricontrolla ciò che crea'),
          subtitle: const Text('Prima di dire «fatto» Mira guarda l’immagine che ha disegnato e riapre il file che ha creato '
              '(Word, PDF, Excel…): se manca qualcosa, per esempio la neve, o una tabella è storta, lo corregge una volta oppure te lo dice. '
              'Controlla anche video, grafici e fonti citate (i numeri devono comparire nel passo della pagina) e ti dice che controllo ha fatto. '
              'Ci mette qualche secondo in più. Spento: consegna subito.'),
          value: (_a.leggi(Modello.kControllaProdotti) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Modello.kControllaProdotti, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.wb_sunny_outlined),
          title: const Text('Buongiorno ogni mattina'),
          subtitle: Text('Alle ${(_a.leggi(Buongiorno.chiaveOra) ?? '8:00')} una notifica con gli impegni del calendario, i promemoria '
              'del giorno e un lavoro rimasto a metà. Toccandola Mira ti fa il riepilogo con il meteo. L’ora si cambia qui sotto.'),
          value: (_a.leggi(Buongiorno.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Buongiorno.chiave, v ? '1' : '0');
            await PromemoriaLocali.programmaBuongiorno(_a, lavori: widget.surrexi.lavori.lavori);
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          dense: true,
          leading: const SizedBox(width: 24),
          title: const Text('Ora del buongiorno'),
          trailing: Text(_a.leggi(Buongiorno.chiaveOra) ?? '8:00'),
          onTap: () async {
            final (h, m) = Buongiorno.ora(_a.leggi(Buongiorno.chiaveOra));
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: h, minute: m));
            if (t == null) return;
            await _a.scrivi(Buongiorno.chiaveOra, '${t.hour}:${t.minute.toString().padLeft(2, '0')}');
            await PromemoriaLocali.programmaBuongiorno(_a, lavori: widget.surrexi.lavori.lavori);
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.replay_outlined),
          title: const Text('Riprendi il filo quando apro l’app'),
          subtitle: const Text('Se non apri Mira da qualche ora e c’è un lavoro rimasto a metà, te lo ricorda con il tasto «Riprendi».'),
          value: (_a.leggi(RipresaFilo.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(RipresaFilo.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.computer_outlined),
          title: const Text('Mira sul PC'),
          subtitle: const Text('Collega il tuo PC Windows: Mira apre programmi, crea cartelle e file e lancia script, '
              'sempre con la tua conferma per le cose delicate.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaPC(surrexi: widget.surrexi))),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.event_available_outlined),
          title: const Text('Aggiungi eventi al calendario'),
          subtitle: const Text('«Mettimi in calendario il dentista giovedì alle 15» o «dalle 9 alle 11»: Mira ti mostra l’evento '
              'e, se tocchi Aggiungi, lo scrive nel calendario del telefono.'),
          value: (_a.leggi(EventoCalendario.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(EventoCalendario.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.savings_outlined),
          title: const Text('Spese delle macchine'),
          subtitle: const Text('Notifica se il saldo RunPod scende sotto una soglia o se le macchine accese costano troppo all’ora.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaSpeseMacchine(surrexi: widget.surrexi))),
        ),
        ListTile(
          leading: const Icon(Icons.visibility_outlined),
          title: const Text('Pagine sorvegliate'),
          subtitle: const Text('«Avvisami quando il prezzo di https://… scende sotto 50 €»: Mira ricontrolla la pagina ogni '
              'mezz’ora e ti manda una notifica. Qui vedi l’elenco e le togli.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaSorvegliate(surrexi: widget.surrexi))),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.travel_explore),
          title: const Text('Ricerca approfondita con rapporto'),
          subtitle: const Text('Scrivi «fai una ricerca approfondita su…» o «preparami un rapporto su…»: Mira fa fino a 6 ricerche, '
              'legge fino a 16 pagine e scrive un rapporto a sezioni con le fonti [n], dove le fonti non concordano e cosa resta '
              'da verificare. Serve la Ricerca web accesa.'),
          value: (_a.leggi(RicercaApprofondita.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(RicercaApprofondita.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fact_check),
          title: const Text('Verifica documenti e foto con fonti'),
          subtitle: const Text('Allega un PDF, un Word o una foto e scrivi «verifica con le fonti» o «è tutto vero?»: Mira sceglie i dati '
              'principali, li cerca sul web con la tua connessione e ti dice quali sono confermati o smentiti. Ogni dato ha il suo '
              'passo del documento (📎) e le pagine web [n]: toccali per vedere da dove viene. Serve la Ricerca web accesa.'),
          value: (_a.leggi(RevisioneConFonti.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(RevisioneConFonti.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('Avvisami quando finisce'),
          subtitle: const Text('Se chiudi l’app mentre Mira prepara un’immagine o un video, il server lo segue e ti manda '
              'una notifica appena è pronto. Riaprendo l’app lo trovi nella sua chat. Spento: lo vedi solo quando riapri.'),
          value: (_a.leggi(Modello.kAvvisoFineLavoro) ?? '1') != '0',
          onChanged: (v) async {
            await _a.scrivi(Modello.kAvvisoFineLavoro, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.vertical_split_outlined),
          title: const Text('Due cose affiancate'),
          subtitle: const Text('Apri insieme due file, due foto, due risposte o due fonti della chat (sopra e sotto, '
              'o di fianco col telefono girato) e chiedi a Mira di confrontarle. Si apre dal tasto sotto una risposta '
              'o da «Apri affiancati» quando alleghi due file o due foto.'),
          value: ConfrontoAffiancato.attivo(_a),
          onChanged: (v) async {
            await _a.scrivi(ConfrontoAffiancato.kAttivo, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.event_outlined),
          title: const Text('Il mio calendario'),
          subtitle: const Text('Alle domande come «cosa ho domani?» Mira legge gli eventi del periodo chiesto. '
              'Solo quelli partono verso Mira, e solo per quella domanda.'),
          value: CalendarioTelefono.attivo(_a),
          onChanged: _calendario,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.record_voice_over_outlined),
          title: const Text('Interrompi Mira parlando (prova)'),
          subtitle: const Text('Nella conversazione a voce il microfono resta acceso mentre Mira legge: se parli, si ferma e ti ascolta. '
              'Funziona meglio con le cuffie. Anche toccando il microfono mentre parla la interrompi.'),
          value: InterruzioneVoce.attiva(_a),
          onChanged: (v) async {
            await _a.scrivi(InterruzioneVoce.kAttiva, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.edit_note_rounded),
          title: const Text('Correggi Mira mentre risponde'),
          subtitle: const Text('Mentre Mira scrive, scrivi nella casella cosa cambiare e tocca il tasto ✎: '
              'la risposta si ferma e riparte tenendo conto della correzione. La risposta fermata resta in chat. '
              'Spento: il tasto ferma soltanto.'),
          value: CorrezioneInCorsa.attiva(_a),
          onChanged: (v) async {
            await _a.scrivi(CorrezioneInCorsa.kAttiva, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        sezione('Backup delle chat'),
        ListTile(
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Esporta tutte le chat'),
          subtitle: const Text('Un file da salvare in File o iCloud Drive'),
          onTap: _esporta,
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Importa chat da un backup'),
          subtitle: const Text('Le chat già presenti restano come sono'),
          onTap: _importa,
        ),
        sezione('Per te'),
        ListTile(
          leading: const Icon(Icons.insights_outlined),
          title: const Text('Statistiche personali'),
          subtitle: const Text('Calcolate solo sul telefono'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaStatistiche(surrexi: widget.surrexi))),
        ),
        const ListTile(
          leading: Icon(Icons.ios_share),
          title: Text('Condividi con Mira'),
          subtitle: Text('Da Safari, Note, Foto o File: tocca Condividi e scegli Surrexi. Il contenuto arriva nella chat pronto da mandare.'),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class PaginaStatistiche extends StatelessWidget {
  final Surrexi surrexi;
  const PaginaStatistiche({super.key, required this.surrexi});

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final c = surrexi.conversazioni;
    final s = Statistiche.calcola([...c.elenco(), ...c.elenco(archiviate: true)]);
    final uso = UsoFunzioni.leggi(surrexi.archivio);
    String sec(int? ms) => ms == null ? '—' : '${(ms / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';
    Widget numero(String etichetta, String valore) => Expanded(
          child: Semantics(
            label: '$etichetta: $valore',
            excludeSemantics: true,
            child: Container(
              margin: const EdgeInsets.all(4),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
              decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                Text(valore, style: TextStyle(color: t.testo, fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(etichetta, textAlign: TextAlign.center, style: TextStyle(color: t.testo3, fontSize: 12)),
              ]),
            ),
          ),
        );
    final massimo = s.ultimiGiorni.fold<int>(1, (m, x) => x > m ? x : m);
    const giorni = ['L', 'M', 'M', 'G', 'V', 'S', 'D'];
    final oggi = DateTime.now();
    return Scaffold(
      backgroundColor: t.sfondo,
      appBar: AppBar(backgroundColor: t.sfondo, title: const Text('Statistiche personali')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [numero('domande', '${s.domande}'), numero('chat', '${s.conversazioni}'), numero('foto mandate', '${s.foto}')]),
        Row(children: [numero('risposta media', sec(s.mediaMs)), numero('risposta tipica', sec(s.medianaMs)), numero('file creati', '${s.documenti}')]),
        const SizedBox(height: 16),
        Text('Domande negli ultimi 7 giorni', style: TextStyle(color: t.testo2, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Semantics(
          label: 'Domande negli ultimi 7 giorni: ${s.ultimiGiorni.join(', ')}',
          excludeSemantics: true,
          child: SizedBox(
            height: 120,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text('${s.ultimiGiorni[i]}', style: TextStyle(color: t.testo3, fontSize: 11)),
                    const SizedBox(height: 2),
                    Container(
                      height: 80 * s.ultimiGiorni[i] / massimo + 2,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: kViola, borderRadius: BorderRadius.circular(4)),
                    ),
                    const SizedBox(height: 4),
                    Text(giorni[oggi.subtract(Duration(days: 6 - i)).weekday - 1], style: TextStyle(color: t.testo3, fontSize: 11)),
                  ]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        if (s.oraPreferita != null)
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('Ora in cui scrivi di più'),
            trailing: Text('${s.oraPreferita}:00–${s.oraPreferita! + 1}:00'),
          ),
        for (final e in s.perPersonalita.entries.where((e) => e.value > 0))
          ListTile(leading: const Icon(Icons.chat_bubble_outline), title: Text('Domande a ${e.key}'), trailing: Text('${e.value}')),
        if (uso.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text('Funzioni più usate', style: TextStyle(color: t.testo2, fontWeight: FontWeight.w600)),
          ),
          for (final e in (uso.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
            ListTile(title: Text(UsoFunzioni.nomi[e.key] ?? e.key), trailing: Text('${e.value}')),
        ],
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Contano le chat salvate su questo telefono (al massimo le ultime ${Conversazioni.massimo}). '
              'Niente di questa pagina lascia il telefono.', style: TextStyle(color: t.testo3, fontSize: 12)),
        ),
      ]),
    );
  }
}
