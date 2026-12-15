import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

import '../servizi/lettore_file.dart';

/// Progetto (15/12/2026): istruzioni fisse e documenti di una cartella di chat.
/// Restituisce 'nuova' se si tocca «Nuova chat nel progetto».
class PaginaProgetto extends StatefulWidget {
  final Surrexi surrexi;
  final String nome;
  const PaginaProgetto({super.key, required this.surrexi, required this.nome});
  @override
  State<PaginaProgetto> createState() => _PaginaProgettoState();
}

class _PaginaProgettoState extends State<PaginaProgetto> {
  late final Progetto _p = Progetto.leggi(widget.surrexi.archivio, widget.nome);
  late final _istruzioni = TextEditingController(text: _p.istruzioni);

  @override
  void dispose() {
    _salva();
    _istruzioni.dispose();
    super.dispose();
  }

  Future<void> _salva() {
    _p.istruzioni = _istruzioni.text;
    return _p.salva(widget.surrexi.archivio);
  }

  Future<void> _aggiungi() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: LettoreFile.estensioni, withData: true);
    final f = r?.files.single;
    if (f?.bytes == null) return;
    String? errore;
    try {
      errore = _p.aggiungi(f!.name, LettoreFile.leggi(f.name, f.bytes!));
    } catch (e) {
      errore = 'Non sono riuscita a leggere ${f!.name}.';
    }
    await _salva();
    if (!mounted) return;
    setState(() {});
    if (errore != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errore)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Progetto «${widget.nome}»')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Le istruzioni e i documenti valgono per tutte le chat di questa cartella: Mira li usa a ogni domanda, '
            'prendendo dai documenti solo le parti utili. Restano sul telefono.'),
        const SizedBox(height: 16),
        TextField(
          controller: _istruzioni,
          maxLines: 6,
          minLines: 3,
          maxLength: Progetto.maxIstruzioni,
          decoration: const InputDecoration(
            labelText: 'Istruzioni fisse del progetto',
            hintText: 'Es. «Sto ristrutturando casa: budget 30.000 €, rispondi con liste di cose da fare.»',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => _salva(),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Documenti (${_p.documenti.length} di ${Progetto.maxDocumenti})', style: Theme.of(context).textTheme.titleSmall)),
          TextButton.icon(
            onPressed: _p.documenti.length >= Progetto.maxDocumenti ? null : _aggiungi,
            icon: const Icon(Icons.attach_file),
            label: const Text('Aggiungi'),
          ),
        ]),
        if (_p.documenti.isEmpty) const ListTile(title: Text('Nessun documento: PDF, Word, Excel, CSV o testo.')),
        for (final d in List.of(_p.documenti))
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(d.nome),
            subtitle: Text('${d.testo.length} caratteri'),
            trailing: IconButton(
              tooltip: 'Togli dal progetto',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                _p.documenti.remove(d);
                await _salva();
                if (mounted) setState(() {});
              },
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () async {
            await _salva();
            if (context.mounted) Navigator.pop(context, 'nuova');
          },
          icon: const Icon(Icons.add_comment_outlined),
          label: const Text('Nuova chat nel progetto'),
        ),
      ]),
    );
  }
}
