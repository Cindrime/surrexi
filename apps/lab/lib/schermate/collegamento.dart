import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import '../tema.dart';
import 'indietro.dart';

/// Pannello per collegare l'app al server dove gira il modello di Surrexi (RunPod).
/// Restituisce true se l'indirizzo è stato salvato.
Future<bool?> apriCollegamento(BuildContext context, Modello modello) => showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCarta,
      builder: (_) => ConIndietro(child: _Collegamento(modello)),
    );

class _Collegamento extends StatefulWidget {
  final Modello modello;
  const _Collegamento(this.modello);
  @override
  State<_Collegamento> createState() => _CollegamentoState();
}

class _CollegamentoState extends State<_Collegamento> {
  late final _url = TextEditingController(text: widget.modello.url);
  late final _chiave = TextEditingController(text: widget.modello.chiave);
  String? _esito;
  bool _provo = false;

  @override
  void dispose() {
    _url.dispose();
    _chiave.dispose();
    super.dispose();
  }

  Future<void> _salvaEProva() async {
    setState(() {
      _provo = true;
      _esito = 'Provo il collegamento…';
    });
    await widget.modello.imposta(url: _url.text, chiave: _chiave.text);
    _url.text = widget.modello.url;
    try {
      final id = await widget.modello.prova();
      if (mounted) setState(() => _esito = '✅ Surrexi è accesa ($id).');
    } catch (e) {
      if (mounted) setState(() => _esito = '❌ ${e is String ? e : 'Server non raggiungibile.'}');
    }
    if (mounted) setState(() => _provo = false);
  }

  InputDecoration _campo(String etichetta, String esempio) => InputDecoration(
        labelText: etichetta,
        hintText: esempio,
        filled: true,
        fillColor: kBarra,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Collegamento a Surrexi',
              style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('Di solito non serve niente: quando accendi il pod, Surrexi si collega da sola. Scrivi un indirizzo solo per provare un pod a mano.',
              style: TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 14),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: _campo('Indirizzo (lascia vuoto)', 'automatico'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _chiave,
            obscureText: true,
            autocorrect: false,
            decoration: _campo('Chiave (se l\'hai impostata)', 'facoltativa'),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
            onPressed: _provo ? null : _salvaEProva,
            child: const Text('Controlla'),
          ),
          if (_esito != null) ...[
            const SizedBox(height: 10),
            Text(_esito!, style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Chiudi')),
        ]),
      );
}
