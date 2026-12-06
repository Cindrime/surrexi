import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../servizi/impostazioni.dart';
import '../tema.dart';
import 'indietro.dart';
import 'memoria_personale.dart';

String _quando(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final ora = DateTime.now();
  String due(int n) => n.toString().padLeft(2, '0');
  if (d.year == ora.year && d.month == ora.month && d.day == ora.day) return 'oggi ${due(d.hour)}:${due(d.minute)}';
  final ieri = ora.subtract(const Duration(days: 1));
  if (d.year == ieri.year && d.month == ieri.month && d.day == ieri.day) return 'ieri';
  return '${due(d.day)}/${due(d.month)}/${d.year}';
}

/// Chiede conferma prima di cancellare qualcosa (2/12/2026).
Future<bool> confermaCancella(BuildContext context, String titolo, String testo) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titolo),
      content: Text(testo),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Cancella'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Condivide (o esporta) una conversazione come testo.
Future<void> condividiTesto(BuildContext context, String testo, {String? oggetto}) async {
  final box = context.findRenderObject() as RenderBox?;
  await Share.share(testo,
      subject: oggetto, sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size);
}

/// Storico delle conversazioni: si apre scorrendo dal bordo sinistro o dal
/// menu. Ricerca per parola, archivio, esporta e cancella (con conferma).
class StoricoChat extends StatefulWidget {
  final Surrexi surrexi;
  final String apertaId;
  final void Function(Conversazione c) onApri;
  final VoidCallback onNuova;
  final void Function(String id) onEliminata;
  const StoricoChat(
      {super.key, required this.surrexi, required this.apertaId, required this.onApri, required this.onNuova, required this.onEliminata});
  @override
  State<StoricoChat> createState() => _StoricoChatState();
}

class _StoricoChatState extends State<StoricoChat> {
  final _cerca = TextEditingController();
  bool _archiviate = false;

  @override
  void dispose() {
    _cerca.dispose();
    super.dispose();
  }

  Conversazioni get _c => widget.surrexi.conversazioni;

  List<Conversazione> get _lista {
    final q = _cerca.text.trim();
    if (q.isNotEmpty) return _c.cerca(q);
    return _c.elenco(archiviate: _archiviate);
  }

  Future<void> _azioni(Conversazione c) async {
    final t = Tinte.di(context);
    final scelta = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: t.barra,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: Text(c.titolo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.testo, fontWeight: FontWeight.w600)),
          ),
          ListTile(
            leading: Icon(c.archiviata ? Icons.unarchive_outlined : Icons.archive_outlined),
            title: Text(c.archiviata ? 'Togli dall\'archivio' : 'Archivia'),
            subtitle: const Text('Non la vedi più nell\'elenco, ma resta salvata'),
            onTap: () => Navigator.pop(s, 'archivia'),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Esporta come testo'),
            onTap: () => Navigator.pop(s, 'esporta'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
            title: const Text('Cancella', style: TextStyle(color: Colors.redAccent)),
            onTap: () => Navigator.pop(s, 'cancella'),
          ),
        ]),
      ),
    );
    if (!mounted || scelta == null) return;
    if (scelta == 'archivia') {
      c.archiviata = !c.archiviata;
      await _c.salva(c);
    } else if (scelta == 'esporta') {
      await condividiTesto(context, c.comeTesto(), oggetto: c.titolo);
    } else if (scelta == 'cancella') {
      if (!await confermaCancella(context, 'Cancellare la conversazione?', '«${c.titolo}» verrà cancellata da questo telefono. Non si può annullare.')) return;
      await _c.elimina(c.id);
      widget.onEliminata(c.id);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final lista = _lista;
    return Drawer(
      backgroundColor: t.sfondo,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(children: [
              Expanded(child: Text('Conversazioni', style: TextStyle(color: t.testo, fontSize: 19, fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: 'Nuova chat',
                icon: Icon(Icons.edit_square, color: t.testo2),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onNuova();
                },
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: TextField(
              controller: _cerca,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: t.testo),
              decoration: InputDecoration(
                hintText: 'Cerca nelle conversazioni',
                hintStyle: TextStyle(color: t.testo3),
                prefixIcon: Icon(Icons.search, color: t.testo3),
                suffixIcon: _cerca.text.isEmpty
                    ? null
                    : IconButton(icon: Icon(Icons.close, color: t.testo3), onPressed: () => setState(_cerca.clear)),
                filled: true,
                fillColor: t.barra,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          if (_cerca.text.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                ChoiceChip(label: const Text('Recenti'), selected: !_archiviate, onSelected: (_) => setState(() => _archiviate = false)),
                const SizedBox(width: 8),
                ChoiceChip(label: const Text('Archiviate'), selected: _archiviate, onSelected: (_) => setState(() => _archiviate = true)),
              ]),
            ),
          Expanded(
            child: lista.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_cerca.text.isNotEmpty ? 'Nessuna conversazione con «${_cerca.text}».' : 'Ancora nessuna conversazione.',
                          textAlign: TextAlign.center, style: TextStyle(color: t.testo3)),
                    ),
                  )
                : ListView.builder(
                    itemCount: lista.length,
                    itemBuilder: (_, i) {
                      final c = lista[i];
                      final aperta = c.id == widget.apertaId;
                      return ListTile(
                        selected: aperta,
                        selectedTileColor: t.barra,
                        title: Text(c.titolo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.testo, fontSize: 14.5)),
                        subtitle: Text('${_quando(c.aggiornata)} · ${c.messaggi.length} messaggi', style: TextStyle(color: t.testo3, fontSize: 12)),
                        trailing: IconButton(icon: Icon(Icons.more_horiz, color: t.testo3), onPressed: () => _azioni(c)),
                        onLongPress: () => _azioni(c),
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onApri(c);
                        },
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Menu a pannello (2/12/2026): un solo tasto in alto a destra apre questo
/// pannello dal basso. La chat resta sotto, in primo piano.
Future<void> apriMenuChat(
  BuildContext context, {
  required Surrexi surrexi,
  required Impostazioni imp,
  required bool admin,
  required bool voceDisponibile,
  required bool voceAttiva,
  required VoidCallback nuovaChat,
  required VoidCallback storico,
  required VoidCallback riepilogo,
  required VoidCallback esporta,
  required VoidCallback cambiaVoce,
  required VoidCallback account,
  required VoidCallback piano,
  required VoidCallback pannelloAdmin,
  required VoidCallback cambiato,
}) async {
  final t = Tinte.di(context);
  final scelta = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: t.barra,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (s) {
      Widget voce(IconData i, String titolo, String valore, {String? sotto}) => ListTile(
            leading: Icon(i, color: t.testo2),
            title: Text(titolo, style: TextStyle(color: t.testo)),
            subtitle: sotto == null ? null : Text(sotto, style: TextStyle(color: t.testo3, fontSize: 12)),
            trailing: Icon(Icons.chevron_right, color: t.testo3),
            onTap: () => Navigator.pop(s, valore),
          );
      Widget sezione(String n) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
            child: Text(n.toUpperCase(), style: TextStyle(color: t.testo3, fontSize: 11.5, letterSpacing: .8, fontWeight: FontWeight.w600)),
          );
      final nome = surrexi.modello.nomeUtente;
      return ConIndietro(tasto: false, child: SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // 2/12/2026: in modalità amministratore il pannello admin sta in cima
            if (admin) ...[
              sezione('Admin'),
              voce(Icons.admin_panel_settings_outlined, 'Pannello admin', 'admin'),
              SwitchListTile(
                secondary: Icon(Icons.science_outlined, color: t.testo2),
                title: Text('Modalità prova', style: TextStyle(color: t.testo)),
                subtitle: Text('Le risposte non vanno nei feedback e la chat non si salva', style: TextStyle(color: t.testo3, fontSize: 12)),
                value: surrexi.prova,
                onChanged: (v) => Navigator.pop(s, v ? 'prova-on' : 'prova-off'),
              ),
            ],
            sezione('Nuova chat e storico'),
            voce(Icons.edit_square, 'Nuova chat', 'nuova'),
            voce(Icons.history, 'Storico delle conversazioni', 'storico', sotto: 'Anche scorrendo dal bordo sinistro'),
            voce(Icons.summarize_outlined, 'Riepilogo di questa chat', 'riepilogo'),
            voce(Icons.ios_share, 'Esporta questa chat', 'esporta'),
            sezione('Impostazioni'),
            if (surrexi.personalita == 'surrexi2') voce(Icons.person_outline, 'Memoria personale', 'personale'),
            voce(Icons.tune, 'Risposte', 'risposte', sotto: 'Lunghezza, tono, tipo, lingua, voce'),
            voce(Icons.palette_outlined, 'Aspetto', 'aspetto', sotto: 'Tema, dimensione del testo, vibrazioni'),
            voce(Icons.shield_outlined, 'Dati e privacy', 'dati', sotto: 'Cosa resta salvato sul telefono'),
            // la voce resta solo finché le novità di questa versione non sono state viste
            if (novitaPer(admin).isNotEmpty && !imp.novitaViste) voce(Icons.auto_awesome_outlined, 'Novità', 'novita', sotto: 'Versione $kVersioneApp'),
            voce(Icons.help_outline, 'Come funziona Surrexi', 'tutorial'),
            sezione('Account'),
            voce(Icons.person_outline, nome.isNotEmpty ? 'Account · $nome' : 'Accedi', 'account'),
            voce(Icons.workspace_premium_outlined, 'Il tuo piano', 'piano'),
            const SizedBox(height: 8),
          ]),
        ),
      ));
    },
  );
  if (!context.mounted || scelta == null) return;
  switch (scelta) {
    case 'nuova':
      nuovaChat();
    case 'storico':
      storico();
    case 'riepilogo':
      riepilogo();
    case 'esporta':
      esporta();
    case 'account':
      account();
    case 'piano':
      piano();
    case 'admin':
      pannelloAdmin();
    case 'prova-on':
    case 'prova-off':
      surrexi.prova = scelta == 'prova-on';
      cambiato();
    case 'novita':
      await mostraNovita(context, imp, admin: admin);
    case 'tutorial':
      await mostraTutorial(context, imp);
    case 'personale':
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaMemoriaPersonale(surrexi.personale, significato: surrexi.modello.significato, quaderno: surrexi.quaderno)));
    case 'risposte':
    case 'aspetto':
    case 'dati':
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Theme(
                data: Theme.of(context),
                child: _PaginaImpostazioni(
                  quale: scelta,
                  surrexi: surrexi,
                  imp: imp,
                  voceDisponibile: voceDisponibile,
                  voceAttiva: voceAttiva,
                  cambiaVoce: cambiaVoce,
                  cambiato: cambiato,
                ),
              )));
      cambiato();
  }
}

class _PaginaImpostazioni extends StatefulWidget {
  final String quale;
  final Surrexi surrexi;
  final Impostazioni imp;
  final bool voceDisponibile;
  final bool voceAttiva;
  final VoidCallback cambiaVoce;
  final VoidCallback cambiato;
  const _PaginaImpostazioni(
      {required this.quale,
      required this.surrexi,
      required this.imp,
      required this.voceDisponibile,
      required this.voceAttiva,
      required this.cambiaVoce,
      required this.cambiato});
  @override
  State<_PaginaImpostazioni> createState() => _PaginaImpostazioniState();
}

class _PaginaImpostazioniState extends State<_PaginaImpostazioni> {
  late bool _voce = widget.voceAttiva;

  Stile get _s => widget.surrexi.stile;

  Widget _scelta(String titolo, Map<String, String> opzioni, String attuale, Future<void> Function(String) imposta) {
    final t = Tinte.di(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titolo, style: TextStyle(color: t.testo2, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in opzioni.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: attuale == e.key,
              onSelected: (_) async {
                await imposta(e.key);
                widget.cambiato();
                if (mounted) setState(() {});
              },
            ),
        ]),
      ]),
    );
  }

  List<Widget> _risposte() => [
        _scelta('Lunghezza', Stile.lunghezze, _s.lunghezza, _s.impostaLunghezza),
        _scelta('Tono', Stile.toni, _s.tono, _s.impostaTono),
        _scelta('Tipo di risposta', Stile.tipi, _s.tipo, _s.impostaTipo),
        _scelta('Lingua delle risposte', Stile.lingue, _s.lingua, _s.impostaLingua),
        if (widget.surrexi.personalita == 'surrexi2') ..._stileMira(),
        const SizedBox(height: 10),
        SwitchListTile(
          title: const Text('Leggi le risposte ad alta voce'),
          subtitle: Text(widget.voceDisponibile
              ? 'Con la voce di Surrexi'
              : 'Con la voce del telefono (quella di Surrexi si accende con il pod)'),
          value: _voce,
          onChanged: (v) {
            widget.cambiaVoce();
            setState(() => _voce = v);
          },
        ),
      ];

  /// Stile di scrittura di Mira e domande di chiarimento (6/12/2026).
  List<Widget> _stileMira() {
    final t = Tinte.di(context);
    final esempio = _s.esempioStile;
    return [
      _scelta('Stile di Mira', Stile.stiliMira, _s.stileMira, (v) async {
        await _s.impostaStileMira(v);
        if (v == 'imitato' && _s.esempioStile.isEmpty) await _testoDaImitare();
      }),
      if (_s.stileMira == 'imitato')
        ListTile(
          leading: const Icon(Icons.format_quote_outlined),
          title: Text(esempio.isEmpty ? 'Incolla un tuo testo da imitare' : 'Testo da imitare'),
          subtitle: Text(
              esempio.isEmpty
                  ? 'Mira copia la forma (parole, ritmo, tono), non il contenuto.'
                  : (esempio.length > 90 ? '${esempio.substring(0, 90)}…' : esempio),
              style: TextStyle(color: t.testo3)),
          onTap: _testoDaImitare,
        ),
      SwitchListTile(
        title: const Text('Domande prima dei compiti lunghi'),
        subtitle: const Text('Per lettere, piani, codice e documenti Mira chiede prima i dettagli che mancano'),
        value: _s.chiarimenti,
        onChanged: (v) async {
          await _s.impostaChiarimenti(v);
          widget.cambiato();
          setState(() {});
        },
      ),
    ];
  }

  Future<void> _testoDaImitare() async {
    var testo = _s.esempioStile;
    final nuovo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Testo da imitare'),
        content: TextFormField(
          initialValue: testo,
          autofocus: true,
          minLines: 5,
          maxLines: 10,
          maxLength: Stile.maxEsempio,
          decoration: const InputDecoration(hintText: 'Incolla un messaggio, una mail o un post scritto da te'),
          onChanged: (v) => testo = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, testo), child: const Text('Salva')),
        ],
      ),
    );
    if (nuovo == null) return;
    await _s.impostaEsempioStile(nuovo);
    widget.cambiato();
    if (mounted) setState(() {});
  }

  List<Widget> _aspetto() {
    final imp = widget.imp;
    return [
      _scelta('Tema', const {'auto': 'Automatico', 'chiaro': 'Chiaro', 'scuro': 'Scuro'}, imp.tema, imp.impostaTema),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        child: Text('Dimensione del testo', style: TextStyle(color: Tinte.di(context).testo2, fontWeight: FontWeight.w600)),
      ),
      Slider(
        min: 0.85,
        max: 1.4,
        divisions: 11,
        value: imp.testo.clamp(0.85, 1.4),
        label: '${(imp.testo * 100).round()}%',
        onChanged: (v) async {
          await imp.impostaTesto(v);
          widget.cambiato();
          setState(() {});
        },
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text('Così appariranno le risposte di Surrexi.', style: TextStyle(fontSize: 16 * imp.testo)),
      ),
      const SizedBox(height: 14),
      SwitchListTile(
        title: const Text('Modalità silenziosa'),
        subtitle: const Text('Niente vibrazioni quando arriva la risposta'),
        value: imp.silenziosa,
        onChanged: (v) async {
          await imp.impostaSilenziosa(v);
          widget.cambiato();
          setState(() {});
        },
      ),
    ];
  }

  List<Widget> _dati() {
    final a = widget.surrexi;
    final c = a.conversazioni;
    final kb = (c.dimensione / 1024).toStringAsFixed(1);
    final t = Tinte.di(context);
    Widget riga(String titolo, String valore) => ListTile(
          title: Text(titolo),
          trailing: Text(valore, style: TextStyle(color: t.testo3)),
        );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
            'Queste cose restano solo su questo telefono. Le domande e le risposte arrivano anche al server di Surrexi '
            'per migliorarla, senza il tuo nome.',
            style: TextStyle(color: t.testo3, fontSize: 13)),
      ),
      riga('Conversazioni salvate', '${c.numero} · $kb KB'),
      riga('Nome che hai detto a Surrexi', a.nome.isEmpty ? 'nessuno' : a.nome),
      riga('Cose che Surrexi ricorda senza collegamento', '${a.memoria.quante}'),
      riga('Bozza del messaggio', widget.imp.bozza.isEmpty ? 'vuota' : '${widget.imp.bozza.length} caratteri'),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.person_remove_outlined),
        title: const Text('Dimentica il mio nome'),
        enabled: a.nome.isNotEmpty,
        onTap: () async {
          a.impostaNome('');
          setState(() {});
        },
      ),
      ListTile(
        leading: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
        title: const Text('Cancella tutte le conversazioni', style: TextStyle(color: Colors.redAccent)),
        enabled: c.numero > 0,
        onTap: () async {
          if (!await confermaCancella(context, 'Cancellare tutte le conversazioni?',
              'Verranno cancellate da questo telefono tutte le ${c.numero} conversazioni salvate. Non si può annullare.')) {
            return;
          }
          await c.eliminaTutte();
          a.nuovaChat();
          await widget.imp.impostaConversazioneAperta('');
          widget.cambiato();
          if (mounted) setState(() {});
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final titolo = switch (widget.quale) { 'risposte' => 'Risposte', 'aspetto' => 'Aspetto', _ => 'Dati e privacy' };
    final figli = switch (widget.quale) { 'risposte' => _risposte(), 'aspetto' => _aspetto(), _ => _dati() };
    return ConIndietro(
      tasto: false,
      child: Scaffold(
        appBar: AppBar(title: Text(titolo)),
        body: ListView(padding: const EdgeInsets.only(bottom: 30), children: figli),
      ),
    );
  }
}

/// Tutorial di prima apertura: tre schermate, si può saltare.
Future<void> mostraTutorial(BuildContext context, Impostazioni imp) async {
  const pagine = [
    ('👋', 'Ciao, sono Surrexi', 'Un\'intelligenza artificiale per tutti i giorni: scrivere, spiegare, fare conti, organizzare, tradurre.'),
    ('📷', 'Foto e file', 'Col tasto + mandi fino a 3 foto (puoi ritagliarle) o un file. Puoi continuare a chiedermi della foto anche dopo: «Altro?», «Cosa c\'è scritto?».'),
    ('⚙️', 'Su misura per te', 'Dal menu in alto a destra scegli lunghezza, tono e lingua delle risposte. Scorri dal bordo sinistro per lo storico. Sotto ogni risposta: 👍 👎, copia, ascolta, chiedi di nuovo.'),
  ];
  final ctl = PageController();
  var pagina = 0;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, aggiorna) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        content: SizedBox(
          width: 320,
          height: 260,
          child: PageView(
            controller: ctl,
            onPageChanged: (i) => aggiorna(() => pagina = i),
            children: [
              for (final (icona, titolo, testo) in pagine)
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(icona, style: const TextStyle(fontSize: 46)),
                  const SizedBox(height: 14),
                  Text(titolo, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  Text(testo, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, height: 1.4)),
                ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Salta')),
          FilledButton(
            onPressed: () {
              if (pagina < pagine.length - 1) {
                ctl.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
              } else {
                Navigator.pop(c);
              }
            },
            child: Text(pagina < pagine.length - 1 ? 'Avanti (${pagina + 1}/${pagine.length})' : 'Inizia'),
          ),
        ],
      ),
    ),
  );
  ctl.dispose();
  await imp.segnaTutorial();
  await imp.segnaNovita(); // chi ha appena visto il tutorial non ha bisogno delle novità
}

/// Schermata «Novità»: cosa è cambiato in questa versione.
Future<void> mostraNovita(BuildContext context, Impostazioni imp, {bool admin = false}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Novità della versione $kVersioneApp', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          for (final n in kNovita) _rigaNovita(n),
          if (admin && kNovitaAdmin.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Solo per te (admin): sistema', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kOro)),
            const SizedBox(height: 6),
            for (final n in kNovitaAdmin) _rigaNovita(n),
          ],
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Ok'))),
        ]),
      ),
    ),
  );
  await imp.segnaNovita();
}

Widget _rigaNovita(String n) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('•  ', style: TextStyle(fontSize: 15)),
        Expanded(child: Text(n, style: const TextStyle(fontSize: 14.5, height: 1.35))),
      ]),
    );
