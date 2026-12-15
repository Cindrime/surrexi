import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import '../servizi/promemoria.dart';

/// Istruzioni personali fisse di Mira (6/12/2026): partono con ogni domanda,
/// separate dalla memoria personale. Restano solo su questo telefono.
class PaginaIstruzioniPersonali extends StatefulWidget {
  final Modello modello;
  const PaginaIstruzioniPersonali(this.modello, {super.key});
  @override
  State<PaginaIstruzioniPersonali> createState() => _PaginaIstruzioniPersonaliState();
}

class _PaginaIstruzioniPersonaliState extends State<PaginaIstruzioniPersonali> {
  late final _ctl = TextEditingController(text: widget.modello.istruzioniPersonali);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    await widget.modello.impostaIstruzioniPersonali(_ctl.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_ctl.text.trim().isEmpty ? 'Istruzioni personali tolte' : 'Istruzioni personali salvate')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Istruzioni personali'), actions: [
          TextButton(onPressed: _salva, child: const Text('Salva')),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Come vuoi che Mira ti risponda, in ogni chat. Per esempio: «Dammi del tu, vai dritta al punto '
              'e usa esempi pratici. Studio ingegneria.»'),
          const SizedBox(height: 6),
          Text('Sono diverse dalla memoria personale: le scrivi tu, valgono sempre e restano su questo telefono. '
              'Partono con ogni domanda a Mira.',
              style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
          const SizedBox(height: 14),
          TextField(
            controller: _ctl,
            minLines: 5,
            maxLines: 12,
            maxLength: Modello.maxIstruzioniPersonali,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Scrivi le tue istruzioni…'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(_ctl.clear),
              icon: const Icon(Icons.clear),
              label: const Text('Svuota'),
            ),
          ),
        ]),
      );
}

/// Promemoria chiesti a Mira e non ancora arrivati, con la possibilità di cancellarli.
class PaginaPromemoria extends StatefulWidget {
  const PaginaPromemoria({super.key});
  @override
  State<PaginaPromemoria> createState() => _PaginaPromemoriaState();
}

class _PaginaPromemoriaState extends State<PaginaPromemoria> {
  late Future<List<PromemoriaInAttesa>> _lista = PromemoriaLocali.inAttesa();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Promemoria')),
        body: FutureBuilder<List<PromemoriaInAttesa>>(
          future: _lista,
          builder: (context, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final lista = s.data!;
            final adesso = DateTime.now();
            return ListView(children: [
              if (lista.isEmpty)
                const ListTile(
                  title: Text('Nessun promemoria in attesa'),
                  subtitle: Text('Scrivi a Mira, per esempio: «ricordami alle 18 di chiamare Marco» '
                      'oppure «ricordami domani alle 9 di portare il pane». Si possono anche ripetere: '
                      '«ricordami ogni lunedì alle 9 di…», «ogni giorno alle 8», «il 5 di ogni mese».'),
                ),
              for (final p in lista)
                ListTile(
                  leading: Icon(p.ripeti == null ? Icons.alarm : Icons.repeat),
                  title: Text(p.testo),
                  subtitle: p.quando == null
                      ? null
                      : Text(p.ripeti == null
                          ? RichiestaPromemoria.descriviQuando(p.quando!, adesso)
                          : '${RichiestaPromemoria.descriviRipeti(p.quando!, p.ripeti!)} · prossima volta ${RichiestaPromemoria.descriviQuando(p.quando!, adesso)}'),
                  trailing: IconButton(
                    tooltip: 'Cancella promemoria',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await PromemoriaLocali.annulla(p.id);
                      if (mounted) setState(() => _lista = PromemoriaLocali.inAttesa());
                    },
                  ),
                ),
            ]);
          },
        ),
      );
}
