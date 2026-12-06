import 'dart:async';

import 'package:flutter/material.dart';
import '../servizi/verbale.dart';
import '../servizi/voce.dart';
import '../tema.dart';

/// Registra una riunione con la dettatura dell'iPhone (6/12/2026). Restituisce la
/// trascrizione e la durata quando si tocca «Scrivi il verbale», null se si esce.
Future<({String testo, Duration durata})?> apriVerbale(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Theme(data: Theme.of(context), child: const _PaginaVerbale())));

class _PaginaVerbale extends StatefulWidget {
  const _PaginaVerbale();
  @override
  State<_PaginaVerbale> createState() => _PaginaVerbaleState();
}

class _PaginaVerbaleState extends State<_PaginaVerbale> with WidgetsBindingObserver {
  final _dettatura = DettaturaContinua();
  final _scroll = ScrollController();
  final _cronometro = Stopwatch();
  Timer? _orologio;
  String _testo = '';
  String? _avviso;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dettatura
      ..onTesto = (t) {
        if (!mounted) return;
        setState(() => _testo = t);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
      ..onBloccata = () {
        _cronometro.stop();
        if (mounted) setState(() => _avviso = 'Il riconoscimento vocale si è fermato. Tocca il microfono per riprovare.');
      };
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _orologio?.cancel();
    _dettatura.ferma();
    _scroll.dispose();
    super.dispose();
  }

  // Se il telefono si blocca o si cambia app, iOS ferma il riconoscimento: si segna
  // il buco nel testo e si riparte da soli al ritorno.
  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (!_dettatura.attiva) return;
    if (stato == AppLifecycleState.paused) {
      _dettatura.interruzione();
      _cronometro.stop();
      setState(() => _avviso = 'La registrazione si è interrotta mentre l\'app era chiusa o lo schermo bloccato.');
    } else if (stato == AppLifecycleState.resumed) {
      _cronometro.start();
      _dettatura.riprendi();
    }
  }

  Future<void> _alterna() async {
    if (_dettatura.attiva) {
      await _dettatura.ferma();
      _cronometro.stop();
      _orologio?.cancel();
      if (mounted) setState(() {});
      return;
    }
    if (!await _dettatura.avvia()) {
      if (mounted) {
        setState(() => _avviso = 'Per registrare consenti microfono e riconoscimento vocale in Impostazioni › Surrexi.');
      }
      return;
    }
    _cronometro.start();
    _orologio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    setState(() => _avviso = null);
  }

  Future<void> _fine() async {
    await _dettatura.ferma();
    _cronometro.stop();
    if (!mounted) return;
    final testo = _dettatura.testo.trim();
    if (testo.isEmpty) {
      setState(() => _avviso = 'Non ho ancora sentito niente da mettere nel verbale.');
      return;
    }
    Navigator.of(context).pop((testo: testo, durata: _cronometro.elapsed));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final attiva = _dettatura.attiva;
    final d = _cronometro.elapsed;
    String due(int n) => n.toString().padLeft(2, '0');
    final parole = _testo.trim().isEmpty ? 0 : _testo.trim().split(RegExp(r'\s+')).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Verbale di una riunione')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              'Appoggia il telefono vicino a chi parla e tieni lo schermo acceso: se si blocca, la registrazione si ferma. '
              'La trascrizione resta sul telefono finché non tocchi «Scrivi il verbale».',
              style: TextStyle(color: t.testo3, fontSize: 13),
            ),
            if (_avviso != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_avviso!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 13)),
              ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(14)),
                child: _testo.isEmpty
                    ? Center(child: Text(attiva ? 'Ti ascolto…' : 'Tocca il microfono per iniziare.', style: TextStyle(color: t.testo3)))
                    : SingleChildScrollView(controller: _scroll, child: Text(_testo, style: TextStyle(color: t.testo, height: 1.4))),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Text('${due(d.inHours)}:${due(d.inMinutes % 60)}:${due(d.inSeconds % 60)} · $parole parole',
                  style: TextStyle(color: t.testo2, fontFeatures: const [FontFeature.tabularFigures()])),
              const Spacer(),
              IconButton.filled(
                iconSize: 30,
                style: IconButton.styleFrom(backgroundColor: attiva ? Colors.redAccent : kViola),
                tooltip: attiva ? 'Pausa' : 'Registra',
                onPressed: _alterna,
                icon: Icon(attiva ? Icons.pause_rounded : Icons.mic_rounded, color: Colors.white),
              ),
            ]),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _testo.trim().isEmpty ? null : _fine,
              icon: const Icon(Icons.description_outlined),
              label: Text('Scrivi il verbale (${Verbale.durata(d)})'),
            ),
          ]),
        ),
      ),
    );
  }
}
