import 'package:flutter/material.dart';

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
    final catalogo = await widget.leggi('/api/surrexi/istanze-offerte');
    if (!mounted) return;
    final offerte =
        (catalogo['offerte'] as List?)?.whereType<Map>().toList() ?? [];
    if (offerte.isEmpty) {
      avviso(catalogo['errore'] as String? ?? 'Nessuna GPU disponibile.');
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
                  "Surrexi e Mira passeranno qui quando entrambe saranno pronte. La vecchia istanza può continuare a costare."),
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
        {'gpu': scelta['gpu'], 'prezzoOra': scelta['prezzoOra']});
    avviso(r['ok'] == true
        ? 'Istanza acquistata. Preparazione delle due chatbot in corso.'
        : '${r['errore']}');
  }

  Future<void> elimina(Map p) async {
    var conferma = '';
    final si = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, cambia) => AlertDialog(
                  title: Text('Eliminare Thunder #${p['numero']}?'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text(
                        'Le chat su questa istanza si fermeranno. Il server copierà e verificherà i file prima di eliminarla. Copia qui l’identificativo per confermare.'),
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
        ? 'Backup finale richiesto. Puoi chiudere l’app.'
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
      if (attesa == null && s['attiva'] != null)
        Text("Entrambe le chatbot sono su ${s['attiva']}"),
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
            'Collega l’archivio di Surrexi per abilitare acquisto, backup e ripristino.'),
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
          label: const Text('Acquista su Thunder Compute'),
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
