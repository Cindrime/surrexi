import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Scheda persone (15/12/2026): i ricordi raggruppati per persona, con la loro storia.
/// «Dimentica» cancella tutti i ricordi di quella persona.
class PaginaPersone extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaPersone({super.key, required this.surrexi});
  @override
  State<PaginaPersone> createState() => _PaginaPersoneState();
}

class _PaginaPersoneState extends State<PaginaPersone> {
  Surrexi get _s => widget.surrexi;
  late List<PersonaScheda> _persone = SchedaPersone.daCache(_s.archivio.leggi(SchedaPersone.cache));
  bool _lavora = false;
  String? _errore;

  @override
  void initState() {
    super.initState();
    if (_persone.isEmpty && _s.personale.voci.isNotEmpty) _aggiorna();
  }

  Future<void> _aggiorna() async {
    final voci = _s.personale.voci;
    if (voci.isEmpty || _lavora) return;
    setState(() {
      _lavora = true;
      _errore = null;
    });
    try {
      final r = await _s.modello.chiediMira(SchedaPersone.domanda([for (final v in voci) (id: v.id, testo: v.testo)]),
          maxToken: 1500, temperatura: 0, attesa: const Duration(seconds: 90));
      final l = SchedaPersone.leggi(r, {for (final v in voci) v.id});
      await _s.archivio.scrivi(SchedaPersone.cache, SchedaPersone.inCache(l));
      if (mounted) setState(() => _persone = l);
    } catch (e) {
      if (mounted) setState(() => _errore = 'Mira non è raggiungibile adesso: riprova più tardi.');
    } finally {
      if (mounted) setState(() => _lavora = false);
    }
  }

  Future<void> _dimentica(PersonaScheda p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Dimenticare ${p.nome}?'),
        content: Text('Mira cancella i ${p.ids.length} ricordi che riguardano ${p.nome}. Non si può annullare.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Dimentica')),
        ],
      ),
    );
    if (ok != true) return;
    for (final id in p.ids) {
      await _s.personale.cancella(id);
    }
    final l = [for (final x in _persone) if (x != p) x];
    await _s.archivio.scrivi(SchedaPersone.cache, SchedaPersone.inCache(l));
    if (mounted) setState(() => _persone = l);
  }

  @override
  Widget build(BuildContext context) {
    final voci = {for (final v in _s.personale.voci) v.id: v.testo};
    return Scaffold(
      appBar: AppBar(title: const Text('Persone della tua vita'), actions: [
        IconButton(tooltip: 'Aggiorna con i ricordi di adesso', icon: const Icon(Icons.refresh), onPressed: _lavora ? null : _aggiorna),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (_lavora) const LinearProgressIndicator(),
        if (_errore != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_errore!)),
        if (!_lavora && _persone.isEmpty)
          ListTile(
              title: Text(voci.isEmpty
                  ? 'Mira non ha ancora ricordi. Parlale delle persone della tua vita e compariranno qui.'
                  : 'Nei ricordi non ci sono ancora persone.')),
        for (final p in _persone)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(p.relazione.isEmpty ? p.nome : '${p.nome} · ${p.relazione}',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  TextButton(onPressed: () => _dimentica(p), child: const Text('Dimentica')),
                ]),
                if (p.storia.isNotEmpty) Text(p.storia),
                const SizedBox(height: 6),
                for (final id in p.ids)
                  if (voci[id] case final t?) Text('• $t', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
      ]),
    );
  }
}
