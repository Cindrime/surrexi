import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Il quaderno di Mira (6/12/2026): le note che Mira scrive da sola, una per argomento.
/// Si leggono, si correggono e si cancellano qui. Restano solo su questo telefono.
class PaginaQuaderno extends StatefulWidget {
  final Quaderno quaderno;
  const PaginaQuaderno(this.quaderno, {super.key});
  @override
  State<PaginaQuaderno> createState() => _PaginaQuadernoState();
}

class _PaginaQuadernoState extends State<PaginaQuaderno> {
  Future<void> _apri(NotaQuaderno n) async {
    var testo = n.testo;
    final azione = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(n.titolo),
        content: TextFormField(
          initialValue: testo,
          minLines: 4,
          maxLines: 12,
          maxLength: Quaderno.maxTesto,
          onChanged: (v) => testo = v,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancella'),
              child: const Text('Cancella', style: TextStyle(color: Colors.redAccent))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'salva'), child: const Text('Salva')),
        ],
      ),
    );
    if (azione == 'salva') await widget.quaderno.modifica(n.argomento, testo);
    if (azione == 'cancella') await widget.quaderno.cancella(n.argomento);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quaderno;
    final note = q.note..sort((a, b) => b.aggiornata.compareTo(a.aggiornata));
    return Scaffold(
      appBar: AppBar(title: const Text('Quaderno di Mira')),
      body: ListView(children: [
        SwitchListTile(
          title: const Text('Mira tiene un quaderno'),
          subtitle: const Text(
              'Dopo le risposte Mira annota da sola progetti, decisioni e lavori in corso, e rilegge l’indice all’inizio '
              'di ogni chat. Puoi anche dirle «annota che…». Funziona con la memoria personale accesa.'),
          value: q.attivo,
          onChanged: (v) async {
            await q.impostaAttivo(v);
            if (mounted) setState(() {});
          },
        ),
        if (note.isEmpty)
          const ListTile(
            title: Text('Ancora nessuna nota'),
            subtitle: Text('Parla a Mira di un progetto o di un lavoro in corso: quello che annota compare qui.'),
          ),
        for (final n in note)
          ListTile(
            leading: const Icon(Icons.sticky_note_2_outlined),
            title: Text(n.titolo),
            subtitle: Text(n.descrizione.isEmpty ? n.testo : n.descrizione, maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: () => _apri(n),
          ),
        if (note.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
            title: const Text('Cancella tutto il quaderno', style: TextStyle(color: Colors.redAccent)),
            onTap: () async {
              await q.cancellaTutto();
              if (mounted) setState(() {});
            },
          ),
      ]),
    );
  }
}
