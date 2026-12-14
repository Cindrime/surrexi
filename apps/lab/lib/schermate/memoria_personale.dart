import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import 'diario_mira.dart';
import 'quaderno_mira.dart';

class PaginaMemoriaPersonale extends StatefulWidget {
  final MemoriaPersonale memoria;
  final MemoriaSignificato? significato;
  final Quaderno? quaderno;
    final Archivio? archivio;
  final Surrexi? surrexi;
  const PaginaMemoriaPersonale(this.memoria, {this.significato, this.quaderno, this.archivio, this.surrexi, super.key});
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
          if (widget.surrexi case final s?)
            ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text('Diario di Mira'),
                subtitle: Text(s.diario.attivo ? '${s.diario.pagine.length} pagine' : 'Spento'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SchermataDiarioMira(s)));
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
          if (widget.archivio case final arc?)
            SwitchListTile(
                title: const Text('Dimmi quando uso un ricordo'),
                subtitle: const Text(
                    'Sotto la risposta compare «Ho usato dei ricordi» con l’elenco, e Mira dice «mi avevi detto che…» invece di '
                    'mescolare il ricordo con il resto.'),
                value: arc.leggi(Modello.kDichiaraRicordi) != '0',
                onChanged: (v) async {
                  await arc.scrivi(Modello.kDichiaraRicordi, v ? '1' : '0');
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
          if (widget.surrexi?.lavori case final lv?) ...[
            SwitchListTile(
                secondary: const Icon(Icons.pending_actions_outlined),
                title: const Text('Ricorda i lavori in corso'),
                subtitle: const Text(
                    'Quando apri una chat nuova Mira ti ricorda cosa era rimasto a metà («l’altra volta stavamo… vuoi riprendere?»), '
                    'senza imporlo. Restano solo su questo telefono.'),
                value: lv.attivo,
                onChanged: (v) async {
                  await lv.impostaAttivo(v);
                  if (mounted) setState(() {});
                }),
            if (lv.attivo)
              for (final l in lv.lavori..sort((a, b) => b.aggiornata.compareTo(a.aggiornata)))
                ListTile(
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    title: Text(l.richiesta),
                    subtitle: Text([if (l.stato.isNotEmpty) l.stato, if (l.prossimoPasso.isNotEmpty) 'Poi: ${l.prossimoPasso}'].join('\n')),
                    isThreeLine: l.stato.isNotEmpty && l.prossimoPasso.isNotEmpty,
                    trailing: IconButton(
                        tooltip: 'Cancella lavoro',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await lv.cancella(l.argomento);
                          if (mounted) setState(() {});
                        })),
          ],
          if (attiva && voci != null && voci.isNotEmpty || (widget.quaderno?.note.isNotEmpty ?? false) || (widget.surrexi?.lavori?.lavori.isNotEmpty ?? false))
            ListTile(
                leading: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
                title: const Text('Cancella tutta la memoria', style: TextStyle(color: Colors.redAccent)),
                subtitle: const Text('Voci personali, quaderno, lavori in corso e ricordi delle chat passate. Le chat restano.'),
          if (attiva && voci != null && voci.isNotEmpty || (widget.quaderno?.note.isNotEmpty ?? false) || (widget.surrexi?.diario.pagine.isNotEmpty ?? false))
            ListTile(
                leading: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
                title: const Text('Cancella tutta la memoria', style: TextStyle(color: Colors.redAccent)),
                subtitle: const Text('Voci personali, quaderno, diario e ricordi delle chat passate. Le chat restano.'),
                onTap: _cancellaTutto),
        ]));
  }

  Future<void> _cancellaTutto() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Cancellare tutta la memoria?'),
              content: const Text('Mira dimentica le voci personali, le note del quaderno, i lavori in corso, le pagine del diario e i ricordi per significato. Non si può annullare.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancella tutto')),
              ],
            ));
    if (ok != true) return;
    await widget.memoria.cancellaTutte();
    await widget.quaderno?.cancellaTutto();
    await widget.surrexi?.lavori?.cancellaTutto();
    await widget.surrexi?.diario.cancellaTutte();
    widget.significato?.eliminaTutto();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Memoria cancellata')));
  }
}
