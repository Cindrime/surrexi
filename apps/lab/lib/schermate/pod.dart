import 'dart:convert';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../tema.dart';
import 'indietro.dart';

/// Pannello per accendere o spegnere il pod che ospita Surrexi, senza passare
/// dal sito di RunPod. Solo per Andrei: serve la chiave admin del sito.
Future<void> apriPod(BuildContext context, Surrexi surrexi) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCarta,
      builder: (_) => ConIndietro(child: _Pod(surrexi)),
    );

enum _StatoPod { sconosciuto, acceso, spento, transizione }

class _Pod extends StatefulWidget {
  final Surrexi surrexi;
  const _Pod(this.surrexi);
  @override
  State<_Pod> createState() => _PodState();
}

class _PodState extends State<_Pod> {
  static const _kChiave = 'pod-chiave-admin';
  static const _base = 'https://surrexi.giveme1m.it';

  late final _chiave = TextEditingController(text: widget.surrexi.archivio.leggi(_kChiave) ?? '');
  final _http = http.Client();
  _StatoPod _stato = _StatoPod.sconosciuto;
  String? _statoGrezzo;
  String? _errore;
  bool _occupato = false;

  @override
  void initState() {
    super.initState();
    if (_chiave.text.trim().isNotEmpty) _leggiStato();
  }

  @override
  void dispose() {
    _chiave.dispose();
    _http.close();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _chiamata(Uri uri, {bool post = false}) async {
    try {
      final r = post
          ? await _http.post(uri).timeout(const Duration(seconds: 15))
          : await _http.get(uri).timeout(const Duration(seconds: 15));
      Map<String, dynamic> j;
      try {
        j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        if (mounted) setState(() => _errore = 'Il sito risponde con errore ${r.statusCode}.');
        return null;
      }
      if (r.statusCode != 200 || j['errore'] != null) {
        if (mounted) setState(() => _errore = (j['errore'] as String?) ?? 'Errore ${r.statusCode}.');
        return null;
      }
      return j;
    } catch (_) {
      if (mounted) setState(() => _errore = 'Connessione non riuscita.');
      return null;
    }
  }

  Future<void> _leggiStato({bool silenzioso = false}) async {
    final k = _chiave.text.trim();
    if (k.isEmpty) return;
    await widget.surrexi.archivio.scrivi(_kChiave, k);
    if (!silenzioso && mounted) setState(() => _errore = null);
    final j = await _chiamata(Uri.parse('$_base/api/surrexi/pod-stato-macchina?k=${Uri.encodeComponent(k)}'));
    if (j == null) {
      if (mounted) setState(() => _stato = _StatoPod.sconosciuto);
      return;
    }
    final s = j['stato'] as String?;
    _statoGrezzo = s;
    if (!mounted) return;
    setState(() {
      _errore = null;
      _stato = s == 'RUNNING'
          ? _StatoPod.acceso
          : (s == 'EXITED' || s == 'TERMINATED')
              ? _StatoPod.spento
              : _StatoPod.transizione;
    });
    if (_stato == _StatoPod.transizione) {
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) _leggiStato(silenzioso: true);
      });
    }
  }

  Future<void> _azione() async {
    final k = _chiave.text.trim();
    if (k.isEmpty) {
      setState(() => _errore = 'Metti prima la chiave admin.');
      return;
    }
    await widget.surrexi.archivio.scrivi(_kChiave, k);
    setState(() {
      _occupato = true;
      _errore = null;
    });

    // Non ci si fida di quello che è a schermo (potrebbe non essere mai
    // stato letto, per esempio se la chiave è stata incollata dopo aver
    // aperto il pannello): si controlla lo stato vero appena prima di
    // decidere se accendere o spegnere, così il tasto fa sempre la cosa
    // giusta anche se il pallino è ancora grigio.
    final statoJ = await _chiamata(Uri.parse('$_base/api/surrexi/pod-stato-macchina?k=${Uri.encodeComponent(k)}'));
    if (statoJ == null) {
      if (mounted) setState(() => _occupato = false);
      return;
    }
    final statoVero = statoJ['stato'] as String?;
    _statoGrezzo = statoVero;
    if (mounted) {
      setState(() => _stato = statoVero == 'RUNNING'
          ? _StatoPod.acceso
          : (statoVero == 'EXITED' || statoVero == 'TERMINATED')
              ? _StatoPod.spento
              : _StatoPod.transizione);
    }
    if (_stato == _StatoPod.transizione) {
      // Il pod sta già passando da uno stato all'altro: niente da fare,
      // si aspetta solo che si stabilizzi.
      if (mounted) setState(() => _occupato = false);
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) _leggiStato(silenzioso: true);
      });
      return;
    }

    final percorso = statoVero == 'RUNNING' ? 'pod-spegni' : 'pod-accendi';
    final chi = Uri.encodeComponent(widget.surrexi.modello.nomeUtente);
    final j = await _chiamata(Uri.parse('$_base/api/surrexi/$percorso?k=${Uri.encodeComponent(k)}&chi=$chi'), post: true);
    if (mounted) setState(() => _occupato = false);
    if (j != null) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) _leggiStato(silenzioso: true);
      });
    }
  }

  Color get _colore => switch (_stato) {
        _StatoPod.acceso => Colors.greenAccent,
        _StatoPod.spento => Colors.redAccent,
        _StatoPod.transizione => kOro,
        _StatoPod.sconosciuto => Colors.white38,
      };

  String get _testoStato => switch (_stato) {
        _StatoPod.acceso => 'ON',
        _StatoPod.spento => 'OFF',
        _StatoPod.transizione => _statoGrezzo ?? '…',
        _StatoPod.sconosciuto => '—',
      };

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Pod Surrexi', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('Accendi o spegni la macchina che ospita Surrexi, senza passare dal sito di RunPod.',
              style: TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 14),
          if (_chiave.text.trim().isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Manca la chiave: accedi con l\'account Google dell\'admin (menu ⋯ → Account).',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
            ),
          const SizedBox(height: 10),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              title: const Text('Controllo del pod', style: TextStyle(color: kOro, fontWeight: FontWeight.w700)),
              collapsedBackgroundColor: kBarra,
              backgroundColor: kBarra,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onExpansionChanged: (aperto) {
                if (aperto) _leggiStato();
              },
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                          width: 12, height: 12, decoration: BoxDecoration(color: _colore, shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Text(_testoStato, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
                        onPressed: (_occupato || _stato == _StatoPod.transizione) ? null : _azione,
                        child: Text(_occupato
                            ? 'Un attimo…'
                            : (_stato == _StatoPod.acceso ? 'Spegni il pod' : 'Accendi il pod')),
                      ),
                    ),
                    if (_errore != null) ...[
                      const SizedBox(height: 8),
                      Text('❌ $_errore', style: const TextStyle(fontSize: 13, color: Colors.white70)),
                    ],
                  ]),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        ]),
      );
}
