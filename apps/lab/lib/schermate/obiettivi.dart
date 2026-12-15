import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import '../servizi/promemoria.dart';

/// Obiettivi a tappe (15/12/2026): spunta le tappe fatte o togli un obiettivo (con le sue notifiche).
class PaginaObiettivi extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaObiettivi({super.key, required this.surrexi});
  @override
  State<PaginaObiettivi> createState() => _PaginaObiettiviState();
}

class _PaginaObiettiviState extends State<PaginaObiettivi> {
  late final _o = Obiettivi(widget.surrexi.archivio);

  Future<void> _togli(Obiettivo o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Togliere «${o.titolo}»?'),
        content: const Text('Spariscono anche le notifiche delle tappe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Togli')),
        ],
      ),
    );
    if (ok != true) return;
    for (final p in await PromemoriaLocali.inAttesa()) {
      if (p.testo.contains('«${o.titolo}»')) await PromemoriaLocali.annulla(p.id);
    }
    await _o.togli(o.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = _o.elenco;
    return Scaffold(
      appBar: AppBar(title: const Text('Obiettivi')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (l.isEmpty)
          const ListTile(
              title: Text('Nessun obiettivo. Scrivi a Mira per esempio «Il mio obiettivo è correre 10 km entro marzo» '
                  'e ti prepara le tappe.')),
        for (final o in l)
          Card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ListTile(
                title: Text(o.titolo, style: Theme.of(context).textTheme.titleMedium),
                subtitle: Text('${o.fatte} di ${o.tappe.length} tappe fatte'),
                trailing: IconButton(tooltip: 'Togli l’obiettivo', icon: const Icon(Icons.delete_outline), onPressed: () => _togli(o)),
              ),
              for (var i = 0; i < o.tappe.length; i++)
                CheckboxListTile(
                  dense: true,
                  value: o.tappe[i].fatta,
                  title: Text(o.tappe[i].testo),
                  subtitle: Text('entro il ${o.tappe[i].entro.day}/${o.tappe[i].entro.month}/${o.tappe[i].entro.year}'),
                  onChanged: (v) async {
                    await _o.segna(o.id, i, v == true);
                    if (mounted) setState(() {});
                  },
                ),
            ]),
          ),
      ]),
    );
  }
}
