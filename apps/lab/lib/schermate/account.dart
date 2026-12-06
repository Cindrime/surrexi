import 'dart:io' show Platform;

import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import '../servizi/google_account.dart';
import '../tema.dart';
import 'indietro.dart';

/// Pannello "chi sei": facoltativo. Se ti registri, Surrexi impara il tuo nome
/// e lo usa in chat; se non lo fai, resta vaga su chi le sta scrivendo (va
/// bene lo stesso). Una password serve solo a evitare che un altro telefono
/// rubi un nome già preso, non è un vero sistema di permessi.
Future<bool?> apriAccount(BuildContext context, Surrexi surrexi) => showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCarta,
      builder: (_) => ConIndietro(child: _Account(surrexi)),
    );

class _Account extends StatefulWidget {
  final Surrexi surrexi;
  const _Account(this.surrexi);
  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  final _nome = TextEditingController();
  final _password = TextEditingController();
  final _recupero = TextEditingController();
  String? _esito;
  bool _occupata = false;
  bool _recuperaPassword = false;

  @override
  void dispose() {
    _nome.dispose();
    _password.dispose();
    _recupero.dispose();
    super.dispose();
  }

  /// Mostra una sola volta il codice di recupero appena ricevuto, con un
  /// avviso chiaro che non ricompare più: chi non lo salva ora non potrà
  /// recuperare la password in futuro se la dimentica.
  Future<void> _mostraCodiceRecupero(String codice) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Il tuo codice di recupero', style: TextStyle(color: kOro)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'Se un giorno dimentichi la password, questo codice te la fa resettare. '
            'Viene mostrato una sola volta: salvalo da qualche parte adesso.',
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 14),
          SelectableText(codice, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ]),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('L\'ho salvato'),
          ),
        ],
      ),
    );
  }

  Future<void> _invia(String azione) async {
    final nome = _nome.text.trim();
    final password = _password.text;
    if (nome.length < 2) {
      setState(() => _esito = '❌ Scrivi un nome di almeno 2 lettere.');
      return;
    }
    if (password.length < 4) {
      setState(() => _esito = '❌ La password deve avere almeno 4 caratteri.');
      return;
    }
    setState(() {
      _occupata = true;
      _esito = azione == 'registrati' ? 'Registrazione…' : 'Accesso…';
    });
    final r = await registratiOAccedi(
      Server(base: widget.surrexi.modello.serverBase),
      azione: azione,
      nome: nome,
      password: password,
    );
    if (!mounted) return;
    if (r.ok) {
      await widget.surrexi.modello.impostaNomeUtente(r.nome ?? nome);
      if (r.sessione != null) await widget.surrexi.modello.impostaSessione(r.sessione!);
      await widget.surrexi.archivio.scrivi('pod-chiave-admin', ''); // un account a password non è mai admin
      setState(() => _esito = '✅ Fatto, ciao ${r.nome ?? nome}!');
      if (r.recupero != null) await _mostraCodiceRecupero(r.recupero!);
      if (mounted) {
        await Future.delayed(const Duration(milliseconds: 700));
        if (mounted) Navigator.pop(context, true);
      }
      return;
    }
    setState(() {
      _esito = '❌ ${r.errore}';
      _occupata = false;
    });
  }

  Future<void> _recupera() async {
    final nome = _nome.text.trim();
    final codice = _recupero.text.trim();
    final password = _password.text;
    if (nome.length < 2) {
      setState(() => _esito = '❌ Scrivi un nome di almeno 2 lettere.');
      return;
    }
    if (codice.isEmpty) {
      setState(() => _esito = '❌ Scrivi il codice di recupero.');
      return;
    }
    if (password.length < 4) {
      setState(() => _esito = '❌ La nuova password deve avere almeno 4 caratteri.');
      return;
    }
    setState(() {
      _occupata = true;
      _esito = 'Recupero…';
    });
    final r = await registratiOAccedi(
      Server(base: widget.surrexi.modello.serverBase),
      azione: 'recupera',
      nome: nome,
      password: password,
      recupero: codice,
    );
    if (!mounted) return;
    if (r.ok) {
      await widget.surrexi.modello.impostaNomeUtente(r.nome ?? nome);
      if (r.sessione != null) await widget.surrexi.modello.impostaSessione(r.sessione!);
      await widget.surrexi.archivio.scrivi('pod-chiave-admin', '');
      setState(() => _esito = '✅ Password cambiata, ciao ${r.nome ?? nome}!');
      if (r.recupero != null) await _mostraCodiceRecupero(r.recupero!);
      if (mounted) {
        await Future.delayed(const Duration(milliseconds: 700));
        if (mounted) Navigator.pop(context, true);
      }
      return;
    }
    setState(() {
      _esito = '❌ ${r.errore}';
      _occupata = false;
    });
  }

  Future<void> _conGoogle() async {
    setState(() {
      _occupata = true;
      _esito = 'Accesso con Google…';
    });
    final r = await accediConGoogle(Server(base: widget.surrexi.modello.serverBase));
    if (!mounted) return;
    if (r.ok) {
      await widget.surrexi.modello.impostaNomeUtente(r.nome ?? '');
      if (r.sessione != null) await widget.surrexi.modello.impostaSessione(r.sessione!);
      // Solo per l'account Google di Andrei: il server la manda solo a lui,
      // così il pannello admin (e la chiave già pronta nel pannello del pod)
      // compaiono da soli, senza che nessun altro li veda mai.
      await widget.surrexi.archivio.scrivi('pod-chiave-admin', r.chiaveAdmin ?? '');
      setState(() => _esito = '✅ Fatto, ciao ${r.nome}!');
      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.pop(context, true);
      return;
    }
    setState(() {
      // Se l'utente ha solo annullato la scelta dell'account, niente messaggio d'errore.
      if (r.errore != null) _esito = '❌ ${r.errore}';
      _occupata = false;
    });
  }

  Future<void> _esci() async {
    // Revoca la sessione lato server PRIMA di dimenticarla in locale: dopo,
    // quel token non farà più accendere il pod da nessun telefono.
    await esciAccount(Server(base: widget.surrexi.modello.serverBase), widget.surrexi.modello.sessione);
    await widget.surrexi.modello.dimenticaNomeUtente();
    await widget.surrexi.modello.dimenticaSessione();
    await widget.surrexi.archivio.scrivi('pod-chiave-admin', ''); // uscendo spariscono pannello admin e pod
    if (mounted) Navigator.pop(context, true);
  }

  InputDecoration _campo(String etichetta) => InputDecoration(
        labelText: etichetta,
        filled: true,
        fillColor: kBarra,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    final registrata = widget.surrexi.modello.nomeUtente.isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Chi sei', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
          'Surrexi conosce il tuo nome solo se glielo dici in chat («mi chiamo…»). '
          'Il nome resta salvato solo su questo telefono, mai sul server.',
          style: TextStyle(color: Colors.white60, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Text(
              widget.surrexi.nome.isEmpty ? 'Surrexi non sa come ti chiami.' : 'Surrexi ti chiama: ${widget.surrexi.nome}',
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          if (widget.surrexi.nome.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => widget.surrexi.impostaNome('')),
              child: const Text('Dimentica'),
            ),
        ]),
        const SizedBox(height: 14),
        if (registrata) ...[
          Text('Registrata/o come ${widget.surrexi.modello.nomeUtente}.',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          TextButton(onPressed: _esci, child: const Text('Esci (torna anonima)')),
        ] else if (_recuperaPassword) ...[
          const Text(
            'Scrivi il tuo nome, il codice di recupero che hai salvato alla registrazione e la nuova password.',
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 10),
          TextField(controller: _nome, autocorrect: false, decoration: _campo('Il tuo nome')),
          const SizedBox(height: 10),
          TextField(controller: _recupero, autocorrect: false, textCapitalization: TextCapitalization.characters, decoration: _campo('Codice di recupero')),
          const SizedBox(height: 10),
          TextField(controller: _password, obscureText: true, autocorrect: false, decoration: _campo('Nuova password')),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
            onPressed: _occupata ? null : _recupera,
            child: const Text('Cambia password'),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _occupata ? null : () => setState(() { _recuperaPassword = false; _esito = null; }),
            child: const Text('Torna indietro'),
          ),
        ] else ...[
          TextField(controller: _nome, autocorrect: false, decoration: _campo('Il tuo nome')),
          const SizedBox(height: 10),
          TextField(controller: _password, obscureText: true, autocorrect: false, decoration: _campo('Password (la scegli tu)')),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _occupata ? null : () => _invia('accedi'),
                child: const Text('Accedi'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
                onPressed: _occupata ? null : () => _invia('registrati'),
                child: const Text('Registrati'),
              ),
            ),
          ]),
          if (Platform.isIOS) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _occupata ? null : _conGoogle,
              icon: const Icon(Icons.login),
              label: const Text('Accedi con Google'),
            ),
          ],
          const SizedBox(height: 6),
          TextButton(
            onPressed: _occupata ? null : () => setState(() { _recuperaPassword = true; _esito = null; }),
            child: const Text('Password dimenticata?'),
          ),
        ],
        if (_esito != null) ...[
          const SizedBox(height: 12),
          Text(_esito!, style: const TextStyle(fontSize: 13, color: Colors.white)),
        ],
        const SizedBox(height: 6),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
      ]),
    );
  }
}
