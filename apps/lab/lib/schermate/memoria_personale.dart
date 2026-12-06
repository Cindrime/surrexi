import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import 'quaderno_mira.dart';

class PaginaMemoriaPersonale extends StatefulWidget {
  final MemoriaPersonale memoria;
  final MemoriaSignificato? significato;
  final Quaderno? quaderno;
  const PaginaMemoriaPersonale(this.memoria, {this.significato, this.quaderno, super.key});
  @override
  State<PaginaMemoriaPersonale> createState() => _PaginaMemoriaPersonaleState();
}

class _PaginaMemoriaPersonaleState extends State<PaginaMemoriaPersonale> {
  Future<void> _modifica(VocePersonale voce) async {
    var valore = voce.valore;
    final nuovo = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Correggi voce'),
              content: TextFormField(
                  initialValue: valore,
                  autofocus: true,
                  maxLength: 80,
                  onChanged: (v) => valore = v),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Annulla')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, valore.trim()),
                    child: const Text('Salva')),
              ],
            ));
    if (nuovo == null || nuovo.isEmpty) return;
    final modifica = await widget.memoria.correggi(voce.id, nuovo);
    if (!mounted || modifica == null) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Voce aggiornata'),
        action: SnackBarAction(
            label: 'Annulla',
            onPressed: () async {
              await widget.memoria.annulla(modifica);
              if (mounted) setState(() {});
            })));
  }

  @override
  Widget build(BuildContext context) {
    final memoria = widget.memoria;
    final attiva = memoria.attiva;
    final voci = attiva ? memoria.vociDisponibili : const <VocePersonale>[];
    return Scaffold(
        appBar: AppBar(title: const Text('Memoria personale')),
        body: ListView(children: [
          SwitchListTile(
              title: const Text('Memoria personale'),
              subtitle: const Text(
                  'Ricorda su questo dispositivo i fatti personali che dichiari e usa quelli pertinenti anche nelle nuove chat di Mira.'),
              value: attiva,
              onChanged: (v) async {
                await memoria.attivaMemoria(v);
                if (mounted) setState(() {});
              }),
          if (widget.quaderno case final q?)
            ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Quaderno di Mira'),
                subtitle: Text(q.attivo ? '${q.note.length} note' : 'Spento'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaQuaderno(q)));
                  if (mounted) setState(() {});
                }),
          if (widget.significato case final sig?)
            SwitchListTile(
                title: const Text('Ritrova le chat passate'),
                subtitle: const Text(
                    'Mira cerca per significato nelle tue chat salvate e nei ricordi, anche se usi parole diverse. '
                    'Testi e vettori restano su questo telefono; il pod calcola i vettori e non salva nulla.'),
                value: sig.attiva,
                onChanged: (v) async {
                  await sig.impostaAttiva(v);
                  if (!v) sig.eliminaTutto();
                  if (mounted) setState(() {});
                }),
          if (voci == null)
            const ListTile(
                title: Text(
                    'Impossibile leggere la memoria salvata su questo dispositivo.'))
          else if (attiva && voci.isEmpty)
            const ListTile(
              title: Text('Nessuna voce salvata'),
              subtitle: Text('Racconta a Mira qualcosa di te, oppure scrivi «Ricordati che …». Quello che ricorda compare qui. I vecchi messaggi non vengono importati.'),
            ),
          for (final voce in voci ?? const <VocePersonale>[])
            ListTile(
                title: Text(voce.testo),
                subtitle: voce.scade == null ? null : Text('Vale fino al ${voce.scade!.split('-').reversed.join('/')}'),
                onTap: () => _modifica(voce),
                trailing: IconButton(
                    tooltip: 'Cancella voce',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await memoria.cancella(voce.id);
                      if (mounted) setState(() {});
                    })),
        ]));
  }
}
