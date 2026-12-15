import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Canvas (15/12/2026): la risposta diventa un documento. Si modifica a mano oppure si chiede a
/// Mira di cambiare tutto o solo il pezzo selezionato. «Annulla» torna alla versione prima.
/// Restituisce il testo finale se si tocca «Metti in chat».
class SchermataCanvas extends StatefulWidget {
  final Surrexi surrexi;
  final String testo;
  final String nomeModo;
  const SchermataCanvas({super.key, required this.surrexi, required this.testo, this.nomeModo = 'Mira'});
  @override
  State<SchermataCanvas> createState() => _SchermataCanvasState();
}

class _SchermataCanvasState extends State<SchermataCanvas> {
  late final _doc = TextEditingController(text: widget.testo);
  final _richiesta = TextEditingController();
  final _versioni = <String>[];
  bool _lavora = false;

  @override
  void dispose() {
    _doc.dispose();
    _richiesta.dispose();
    super.dispose();
  }

  Future<void> _modifica(String istruzione) async {
    final i = istruzione.trim();
    if (i.isEmpty || _lavora) return;
    final testo = _doc.text;
    final sel = _doc.selection;
    final pezzo = sel.isValid && !sel.isCollapsed;
    if (!pezzo && testo.length > Canvas.maxCaratteri) {
      _avviso('Il documento è lungo: seleziona il pezzo da cambiare e riprova.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _lavora = true);
    try {
      final domanda = pezzo ? Canvas.pezzo(testo, sel.start, sel.end, i) : Canvas.tutto(testo, i);
      final r = Canvas.pulisci(await widget.surrexi.modello
          .chiediMira(domanda, maxToken: pezzo ? 1200 : 3500, temperatura: 0.3, attesa: const Duration(seconds: 150)));
      if (!mounted) return;
      if (r.isEmpty) throw 'risposta vuota';
      _versioni.add(testo);
      final nuovo = pezzo ? testo.replaceRange(sel.start, sel.end, r) : r;
      setState(() {
        _doc.value = TextEditingValue(
          text: nuovo,
          selection: pezzo ? TextSelection(baseOffset: sel.start, extentOffset: sel.start + r.length) : const TextSelection.collapsed(offset: 0),
        );
        _richiesta.clear();
      });
    } catch (e) {
      _avviso('${widget.nomeModo} non è riuscita a modificarlo: $e');
    } finally {
      if (mounted) setState(() => _lavora = false);
    }
  }

  void _avviso(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  Widget build(BuildContext context) {
    final selezione = _doc.selection.isValid && !_doc.selection.isCollapsed;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Canvas'),
        actions: [
          IconButton(
            tooltip: 'Annulla l’ultima modifica di Mira',
            icon: const Icon(Icons.undo),
            onPressed: _versioni.isEmpty || _lavora ? null : () => setState(() => _doc.text = _versioni.removeLast()),
          ),
          IconButton(
            tooltip: 'Copia',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _doc.text));
              _avviso('Copiato.');
            },
          ),
          IconButton(tooltip: 'Condividi', icon: const Icon(Icons.ios_share), onPressed: () => Share.share(_doc.text)),
          TextButton(onPressed: _lavora ? null : () => Navigator.pop(context, _doc.text), child: const Text('Metti in chat')),
        ],
      ),
      body: Column(children: [
        if (_lavora) const LinearProgressIndicator(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _doc,
              readOnly: _lavora,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(border: InputBorder.none),
              onChanged: (_) => setState(() {}),
              onTap: () => setState(() {}),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final e in Canvas.rapide.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(label: Text(e.key), onPressed: _lavora ? null : () => _modifica(e.value)),
                    ),
                ]),
              ),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _richiesta,
                    enabled: !_lavora,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _modifica,
                    decoration: InputDecoration(
                      hintText: selezione ? 'Cosa cambio nel pezzo selezionato?' : 'Cosa cambio nel documento?',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Chiedi a ${widget.nomeModo}',
                  icon: const Icon(Icons.auto_fix_high),
                  onPressed: _lavora ? null : () => _modifica(_richiesta.text),
                ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}
