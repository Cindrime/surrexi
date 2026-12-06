import 'package:flutter/material.dart';

/// Cosa caricare su una macchina appena comprata (RunPod o Thunder).
const modelliMacchina = {
  'entrambe': 'Surrexi e Mira',
  'surrexi': 'Solo Surrexi',
  'mira': 'Solo Mira',
};
String nomeModelli(String m) => switch (m) { 'surrexi' => 'Surrexi', 'mira' => 'Mira', _ => 'Surrexi e Mira' };

Future<String?> scegliModelli(BuildContext context) => showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
          title: const Text('Cosa caricare sulla nuova macchina?'),
          children: [
            for (final e in modelliMacchina.entries)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, e.key),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e.value))),
            const Padding(
                padding: EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Text('La chat non scelta resta sulla macchina dove si trova ora.', style: TextStyle(fontSize: 12))),
          ],
        ));

/// Data e ora locali, per esempio «05/12/2026 21:43».
String dataOra(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (d == null) return 'mai';
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)}/${d.year} ${due(d.hour)}:${due(d.minute)}';
}

/// Spegnimento automatico delle macchine Thunder senza lavoro (salva i file, poi cancella).
const minutiSpegnimento = {0: 'Mai', 15: 'Dopo 15 minuti', 30: 'Dopo 30 minuti', 60: 'Dopo un’ora', 120: 'Dopo 2 ore'};

const intervalliBackup = {0: 'Spento', 30: 'Ogni 30 minuti', 60: 'Ogni ora', 180: 'Ogni 3 ore', 360: 'Ogni 6 ore', 720: 'Ogni 12 ore', 1440: 'Ogni giorno'};

class IstanzeThunder extends StatefulWidget {
  final Map<String, dynamic> stato;
  final Future<Map<String, dynamic>> Function(String) leggi;
  final Future<(int, Map<String, dynamic>)> Function(
      String, Map<String, dynamic>) invia;
  final Future<void> Function() aggiorna;
  const IstanzeThunder(
      {super.key,
      required this.stato,
      required this.leggi,
      required this.invia,
      required this.aggiorna});

  @override
  State<IstanzeThunder> createState() => _IstanzeThunderState();
}

class _IstanzeThunderState extends State<IstanzeThunder> {
  bool occupato = false;
  void avviso(String testo) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(testo)));
  }

  Future<void> acquista() async {
    // Prima si sceglie cosa caricare, poi la GPU.
    final modelli = await scegliModelli(context);
    if (modelli == null || !mounted) return;
    final catalogo = await widget.leggi('/api/surrexi/istanze-offerte');
    if (!mounted) return;
    final offerte =
        (catalogo['offerte'] as List?)?.whereType<Map>().toList() ?? [];
    if (offerte.isEmpty) {
      avviso(catalogo['errore'] as String? ?? 'Nessuna GPU disponibile su Thunder in questo momento (servono almeno 40 GB di VRAM).');
      return;
    }
    final scelta = await showModalBottomSheet<Map>(
      context: context,
      builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
        for (final o in offerte)
          ListTile(
              title: Text('${o['nome']}'),
              subtitle: Text('${o['disco']} GB di disco'),
              trailing: Text('${o['prezzoOra']} USD/h'),
              onTap: () => Navigator.pop(ctx, o)),
      ])),
    );
    if (scelta == null || !mounted) return;
    final si = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Acquistare questa istanza Thunder?'),
              content: Text(
                  "${scelta['nome']} · ${scelta['prezzoOra']} USD/ora con disco. La fatturazione parte subito. "
                  "Ripristina i file dall’ultimo backup su Hugging Face e carica ${nomeModelli(modelli)}. La chat passa qui quando è pronta. La vecchia istanza può continuare a costare."),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Annulla')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Acquista')),
              ],
            ));
    if (si != true || !mounted) return;
    final (_, r) = await widget.invia('/api/surrexi/istanze-crea',
        {'gpu': scelta['gpu'], 'prezzoOra': scelta['prezzoOra'], 'modelli': modelli});
    avviso(r['ok'] == true
        ? 'Istanza acquistata. Ripristino dei file e preparazione di ${nomeModelli(modelli)} in corso.'
        : '${r['errore']}');
  }

  Future<void> elimina(Map p) async {
    final annulla = widget.stato['preparazione'] == p['id'];
    var conferma = '';
    final si = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, cambia) => AlertDialog(
                  title: Text(annulla ? 'Annullare Thunder #${p['numero']}?' : 'Eliminare Thunder #${p['numero']}?'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(annulla
                        ? 'L’istanza è ancora in preparazione: verrà chiusa subito, senza backup (non ha ancora file nuovi). Copia qui l’identificativo per confermare.'
                        : 'Le chat su questa istanza si fermeranno. Il server salverà e verificherà i file su Hugging Face prima di eliminarla. Copia qui l’identificativo per confermare.'),
                    SelectableText('${p['id']}'),
                    TextField(
                        autocorrect: false,
                        onChanged: (v) => cambia(() => conferma = v.trim())),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Annulla')),
                    TextButton(
                        onPressed: conferma == p['id']
                            ? () => Navigator.pop(ctx, true)
                            : null,
                        child: const Text('Elimina')),
                  ],
                )));
    if (si != true || !mounted) return;
    final (_, r) = await widget.invia(
        '/api/surrexi/istanze-elimina', {'id': p['id'], 'conferma': conferma});
    avviso(r['ok'] == true
        ? (r['annullata'] == true ? 'Preparazione annullata e istanza chiusa.' : 'Backup finale su Hugging Face richiesto. Puoi chiudere l’app.')
        : '${r['errore']}');
  }

  Future<void> esegui(Future<void> Function() azione) async {
    if (occupato) return;
    setState(() => occupato = true);
    try {
      await azione();
      if (mounted) await widget.aggiorna();
    } finally {
      if (mounted) setState(() => occupato = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stato;
    final attesa = s['preparazione'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (attesa != null)
        Text('Preparazione di Surrexi e Mira su $attesa'),
      if (attesa == null && s['surrexiSu'] != null && s['surrexiSu'] == s['miraSu'])
        Text("Surrexi e Mira sono su ${s['surrexiSu']}")
      else if (attesa == null) ...[
        if (s['surrexiSu'] != null) Text("Surrexi è su ${s['surrexiSu']}"),
        if (s['miraSu'] != null) Text("Mira è su ${s['miraSu']}"),
      ],
      if (s['ordineInCorso'] == true)
        const Text('Acquisto in verifica presso il provider.'),
      if (s['tokenConfigurato'] == false)
        const Text('Aggiungi il token Thunder nei secret del Worker come THUNDER_API_TOKEN.'),
      if (s['templateConfigurato'] == false)
        const Text('Configura sul server il nome dello snapshot privato di avvio.'),
      if (s['configurato'] == false && !s.containsKey('tokenConfigurato'))
        const Text('Thunder Compute richiede la configurazione sul server.'),
      if (s['archivioProvider'] == 'huggingface')
        Text(s['archivioDisponibile'] == true ? 'Archivio · Hugging Face collegato' : 'Archivio · Hugging Face non raggiungibile'),
      if (s['archivioProvider'] == 'icloud')
        Text(s['archivioDisponibile'] == true ? 'Archivio · iCloud Drive collegato' : 'Archivio · iCloud Drive non raggiungibile'),
      if (s['archivioDisponibile'] == false)
        const Text(
            'Collega l’archivio su Hugging Face (HF_ARCHIVIO_REPO e HF_ARCHIVIO_TOKEN sul server) per abilitare acquisto, backup e ripristino.'),
      if (s['archivioDisponibile'] == true) ...[
        Text('Ultimo backup eseguito: ${dataOra(s['ultimoBackup'] as String?)}'),
        Row(children: [
          const Text('Backup automatico: '),
          DropdownButton<int>(
            value: intervalliBackup.containsKey(s['intervalloBackup']) ? s['intervalloBackup'] as int : 30,
            items: [
              for (final e in intervalliBackup.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: occupato
                ? null
                : (v) => esegui(() async {
                      final (_, r) = await widget.invia('/api/surrexi/istanze-backup', {'intervalloMin': v});
                      if (r['ok'] != true) avviso('${r['errore']}');
                    }),
          ),
        ]),
        Row(children: [
          const Text('Spegni Thunder senza lavoro: '),
          DropdownButton<int>(
            value: minutiSpegnimento.containsKey(s['spegnimentoMin']) ? s['spegnimentoMin'] as int : 30,
            items: [
              for (final e in minutiSpegnimento.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: occupato
                ? null
                : (v) => esegui(() async {
                      final (_, r) = await widget.invia('/api/surrexi/istanze-spegnimento', {'minuti': v});
                      if (r['ok'] != true) avviso('${r['errore']}');
                    }),
          ),
        ]),
      ],
      if (s['cancellazione'] case final Map d)
        Text("Cancellazione di ${d['id']} · ${d['fase']}"),
      if ((s['copie'] as List? ?? []).isNotEmpty)
        DropdownButton<String>(
          isExpanded: true,
          value: s['copiaScelta'] as String? ?? '',
          items: [
            const DropdownMenuItem(
                value: '', child: Text('Prossima istanza · copia automatica')),
            for (final b in (s['copie'] as List).whereType<Map>())
              DropdownMenuItem(
                  value: '${b['id']}',
                  child: Text("${b['origine']} · ${b['quando']}",
                      overflow: TextOverflow.ellipsis)),
          ],
          onChanged: occupato || attesa != null
              ? null
              : (id) => esegui(() async {
                    final (_, r) = await widget
                        .invia('/api/surrexi/istanze-ripristino', {'id': id});
                    if (r['ok'] != true) avviso('${r['errore']}');
                  }),
        ),
      if (s['errore'] != null) Text('${s['errore']}'),
      for (final p in (s['istanze'] as List? ?? []).whereType<Map>())
        ListTile(
            title: Text("Thunder #${p['numero']} · ${p['gpu']}"),
            subtitle: Text('${p['fase']}'),
            trailing: IconButton(
                tooltip: 'Elimina istanza',
                icon: const Icon(Icons.delete_outline),
                onPressed: occupato ||
                        s['archivioDisponibile'] != true ||
                        (attesa != null && (attesa != p['id'] || s['puoAnnullarePreparazione'] != true)) ||
                        s['cancellazione'] != null
                    ? null
                    : () => esegui(() => elimina(p)))),
      OutlinedButton.icon(
          icon: const Icon(Icons.add_shopping_cart),
          // Dopo uno spegnimento automatico non c'è nessuna istanza: comprarne una la «riaccende»
          // con i file dell'ultimo backup.
          label: Text((s['istanze'] as List? ?? []).isEmpty && (s['copie'] as List? ?? []).isNotEmpty
              ? 'Riaccendi su Thunder (ripristina i file)'
              : 'Acquista su Thunder Compute'),
          onPressed: s['configurato'] == true &&
                  s['cancellazione'] == null &&
                  !occupato &&
                  attesa == null &&
                  s['ordineInCorso'] != true
              ? () => esegui(acquista)
              : null),
    ]);
  }
}
