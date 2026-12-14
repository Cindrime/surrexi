import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Il Diario di Mira (14/12/2026): una pagina per giorno, scritta da Mira quando le chiedi
/// «cosa ho imparato oggi su di te?». Resta solo su questo telefono; si rilegge e si cancella una pagina alla volta.
class SchermataDiarioMira extends StatefulWidget {
  final Surrexi surrexi;
  /// Aperta da «cosa ho imparato oggi su di te?» in chat: scrive subito la pagina di oggi.
  final bool scriviSubito;
  const SchermataDiarioMira(this.surrexi, {this.scriviSubito = false, super.key});
  @override
  State<SchermataDiarioMira> createState() => _SchermataDiarioMiraState();
}

class _SchermataDiarioMiraState extends State<SchermataDiarioMira> {
  bool _scrive = false;

  @override
  void initState() {
    super.initState();
    if (widget.scriviSubito && widget.surrexi.diario.attivo) WidgetsBinding.instance.addPostFrameCallback((_) => _chiedi());
  }

  Future<void> _chiedi() async {
    setState(() => _scrive = true);
    String? errore;
    try {
      final p = await widget.surrexi.scriviDiario();
      if (p == null) errore = 'Oggi non c’è niente da scrivere.';
    } catch (_) {
      errore = 'Mira non risponde adesso. Riprova tra poco.';
    }
    if (!mounted) return;
    setState(() => _scrive = false);
    if (errore != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errore)));
  }

  Future<void> _cancella(PaginaDiarioMira p) async {
    await widget.surrexi.diario.cancella(p.giorno);
    if (mounted) setState(() {});
  }

  Future<void> _cancellaTutte() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Cancellare tutto il diario?'),
              content: const Text('Tutte le pagine spariscono dal telefono. Non si può annullare.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancella tutto')),
              ],
            ));
    if (ok != true) return;
    await widget.surrexi.diario.cancellaTutte();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.surrexi.diario;
    final pagine = d.pagine;
    return Scaffold(
      appBar: AppBar(title: const Text('Diario di Mira')),
      body: ListView(children: [
        SwitchListTile(
          title: const Text('Diario di Mira'),
          subtitle: const Text(
              'A fine giornata puoi chiederle «cosa ho imparato oggi su di te?»: Mira scrive una breve pagina con i ricordi '
              'che ha usato e cosa ha capito di te. Le pagine restano solo su questo telefono e le cancelli quando vuoi.'),
          value: d.attivo,
          onChanged: (v) async {
            await d.impostaAttivo(v);
            if (mounted) setState(() {});
          },
        ),
        if (d.attivo)
          ListTile(
            leading: _scrive
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.edit_note),
            title: const Text('Cosa ho imparato oggi su di te?'),
            subtitle: const Text('Mira scrive la pagina di oggi (se c’è già, la riscrive).'),
            onTap: _scrive ? null : _chiedi,
          ),
        if (pagine.isEmpty)
          const ListTile(title: Text('Nessuna pagina'), subtitle: Text('Le pagine che Mira scrive compaiono qui.')),
        for (final p in pagine)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(p.dataLeggibile, style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(
                      tooltip: 'Cancella pagina',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _cancella(p)),
                ]),
                SelectableText(p.testo),
                if (p.ricordi.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Ricordi usati (${p.ricordi.length})', style: Theme.of(context).textTheme.labelMedium),
                  for (final r in p.ricordi) Text('• $r', style: Theme.of(context).textTheme.bodySmall),
                ],
              ]),
            ),
          ),
        if (pagine.isNotEmpty)
          ListTile(
              leading: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
              title: const Text('Cancella tutto il diario', style: TextStyle(color: Colors.redAccent)),
              onTap: _cancellaTutte),
      ]),
    );
  }
}
