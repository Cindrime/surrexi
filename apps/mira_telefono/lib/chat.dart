// Chat con Mira che gira sul telefono, con le misure (parole al secondo, memoria) sempre in vista.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mira_locale/mira_locale.dart';

import 'versioni.dart';

const _istruzioni = 'Sei Mira, la chatbot di Surrexi 2.0. Stai girando interamente sul telefono dell\'utente, '
    'senza internet. Dai precedenza alle correzioni successive dell’utente. Rispondi nella lingua dell’utente, '
    'in modo chiaro e conciso.';

class PaginaChat extends StatefulWidget {
  const PaginaChat({super.key, required this.versione});
  final VersioneMira versione;
  @override
  State<PaginaChat> createState() => _PaginaChatState();
}

class _PaginaChatState extends State<PaginaChat> {
  final _messaggi = <MessaggioLocale>[];
  final _campo = TextEditingController();
  final _scorri = ScrollController();
  StreamSubscription<String>? _scrive;
  Timer? _misure;
  Map<String, dynamic> _stato = {};
  String? _errore;

  bool get _occupata => _scrive != null;

  @override
  void initState() {
    super.initState();
    _misure = Timer.periodic(const Duration(seconds: 1), (_) => _leggiStato());
    _leggiStato();
  }

  @override
  void dispose() {
    _misure?.cancel();
    MiraLocale.istanza.ferma();
    _scrive?.cancel();
    super.dispose();
  }

  Future<void> _leggiStato() async {
    try {
      final s = await MiraLocale.istanza.stato();
      if (mounted) setState(() => _stato = s);
    } catch (_) {}
  }

  String _prompt() {
    final ora = DateTime.now();
    final data = '${ora.day}/${ora.month}/${ora.year} ${ora.hour}:${ora.minute.toString().padLeft(2, '0')}';
    // tiene solo gli ultimi scambi: la memoria della conversazione sul telefono è piccola
    final storia = _messaggi.length > 12 ? _messaggi.sublist(_messaggi.length - 12) : _messaggi;
    return promptQwen4([MessaggioLocale('system', '$_istruzioni Data e ora: $data.'), ...storia]);
  }

  void _invia() {
    final testo = _campo.text.trim();
    if (testo.isEmpty || _occupata) return;
    _campo.clear();
    setState(() {
      _errore = null;
      _messaggi.add(MessaggioLocale('user', testo));
    });
    final prompt = _prompt();
    final risposta = StringBuffer();
    _messaggi.add(const MessaggioLocale('assistant', ''));
    _scrive = MiraLocale.istanza.genera(prompt).listen(
      (pezzo) {
        risposta.write(pezzo);
        setState(() => _messaggi[_messaggi.length - 1] = MessaggioLocale('assistant', risposta.toString()));
        _giu();
      },
      onError: (Object e) => setState(() => _errore = e is ErroreMiraLocale ? '${e.messaggio}\n${e.log}' : '$e'),
      onDone: () {
        setState(() => _scrive = null);
        _leggiStato();
      },
    );
    setState(() {});
    _giu();
  }

  void _giu() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scorri.hasClients) _scorri.jumpTo(_scorri.position.maxScrollExtent);
      });

  String _num(String k, [int dec = 1]) {
    final v = _stato[k];
    return v is num ? v.toStringAsFixed(dec) : '–';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Mira · ${widget.versione.titolo}'),
        actions: [
          IconButton(
            tooltip: 'Nuova chat',
            onPressed: _occupata ? null : () => setState(() => _messaggi.clear()),
            icon: const Icon(Icons.edit_square),
          ),
        ],
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: t.colorScheme.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            'Scrive: ${_num('scrittura_tps')} parole/s · legge: ${_num('lettura_tps')} parole/s · '
            'memoria: ${_num('memoria_mb', 0)} MB (picco ${_num('picco_mb', 0)}) · '
            'libera: ${_num('disponibile_mb', 0)} MB · apertura: ${_num('carica_s')} s'
            '${_stato['disco'] == true ? ' · dal disco: ${_num('disco_mb_letti', 0)} MB in ${_num('disco_s')} s · '
                'esperti dal disco ${_num('esperti_letti', 0)}, dalla RAM ${_num('esperti_ram', 0)}, già pronti ${_num('esperti_trovati', 0)} · '
                'cache ${_num('cache_mb', 0)} MB · pagine rilette ${_num('pagine_rilette', 0)} · '
                'pesi comuni ${_num('comuni_mb', 0)} MB (modo ${_num('comuni_modo', 0)})' : ''}',
            style: t.textTheme.bodySmall,
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scorri,
            padding: const EdgeInsets.all(12),
            itemCount: _messaggi.length,
            itemBuilder: (_, i) {
              final m = _messaggi[i];
              final mia = m.ruolo == 'user';
              return Align(
                alignment: mia ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(10),
                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .82),
                  decoration: BoxDecoration(
                    color: mia ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: SelectableText(m.testo.isEmpty && _occupata ? 'Mira legge…' : m.testo),
                ),
              );
            },
          ),
        ),
        if (_errore != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: SelectableText(_errore!, style: TextStyle(color: t.colorScheme.error, fontSize: 12)),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _campo,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _invia(),
                  decoration: const InputDecoration(hintText: 'Scrivi a Mira', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              _occupata
                  ? IconButton.filledTonal(onPressed: MiraLocale.istanza.ferma, icon: const Icon(Icons.stop))
                  : IconButton.filled(onPressed: _invia, icon: const Icon(Icons.arrow_upward)),
            ]),
          ),
        ),
      ]),
    );
  }
}
