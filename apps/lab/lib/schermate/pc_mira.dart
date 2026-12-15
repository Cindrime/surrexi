import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Pagina «Mira sul PC» (15/12/2026): collega il PC Windows con un codice di 6 cifre,
/// mostra se è acceso e il registro delle azioni fatte.
class PaginaPC extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaPC({super.key, required this.surrexi});
  @override
  State<PaginaPC> createState() => _PaginaPCState();
}

class _PaginaPCState extends State<PaginaPC> {
  Modello get _m => widget.surrexi.modello;
  Map<String, dynamic>? _stato;
  String? _errore;
  ({String codice, DateTime scade})? _codice;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _aggiorna();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _aggiorna());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _aggiorna() async {
    try {
      final s = await _m.pcStato();
      if (!mounted) return;
      setState(() {
        _stato = s;
        _errore = null;
        // Appena il PC si collega il codice non serve più.
        if (_codice != null && (s['collegati'] as List? ?? const []).isNotEmpty) {
          final ultimo = (s['collegati'] as List).last;
          if (ultimo is Map && (ultimo['creato'] as num? ?? 0) > DateTime.now().subtract(const Duration(minutes: 11)).millisecondsSinceEpoch) {
            _codice = null;
          }
        }
      });
    } catch (e) {
      if (mounted) setState(() => _errore = '$e');
    }
  }

  Future<void> _abbina() async {
    try {
      final c = await _m.pcAbbina();
      if (mounted) setState(() => _codice = c);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _scollega() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Scollegare il PC?'),
        content: const Text('Mira non potrà più mandare comandi al PC finché non lo colleghi di nuovo con un codice.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Scollega')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _m.pcScollega();
    } catch (_) {}
    _aggiorna();
  }

  static String _quando(num? ms) {
    if (ms == null) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    String due(int v) => v.toString().padLeft(2, '0');
    return '${due(d.day)}/${due(d.month)} ${due(d.hour)}:${due(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.surrexi.archivio;
    final collegati = (_stato?['collegati'] as List? ?? const []).whereType<Map>().toList();
    final registro = (_stato?['registro'] as List? ?? const []).whereType<Map>().toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Mira sul PC')),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        SwitchListTile(
          secondary: const Icon(Icons.computer_outlined),
          title: const Text('Mira sul PC'),
          subtitle: const Text('Scrivi in chat «sul PC crea una cartella Progetti sul desktop» o «sul PC apri Excel»: '
              'Mira prepara le azioni, tu le approvi qui e il programma sul PC le fa. Script, file che si eseguono, '
              'file sovrascritti o letti: sul PC compare anche una finestra di conferma. Mira non cancella nulla.'),
          value: (a.leggi(AzioniPC.chiave) ?? '1') != '0',
          onChanged: (v) async {
            await a.scrivi(AzioniPC.chiave, v ? '1' : '0');
            if (mounted) setState(() {});
          },
        ),
        const Divider(),
        if (_errore != null) ListTile(leading: const Icon(Icons.cloud_off), title: Text(_errore!)),
        for (final p in collegati)
          ListTile(
            leading: Icon(p['acceso'] == true ? Icons.circle : Icons.circle_outlined, color: p['acceso'] == true ? Colors.green : null, size: 16),
            title: Text('${p['nome']}'),
            subtitle: Text(p['acceso'] == true ? 'Acceso: Mira sul PC è in ascolto' : 'Spento o programma chiuso · visto ${_quando(p['visto'] as num?)}'),
          ),
        if (_codice != null)
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('1. Sul PC scarica e apri il programma:', style: TextStyle(fontWeight: FontWeight.w600)),
                Row(children: [
                  const Expanded(child: SelectableText(AzioniPC.download)),
                  IconButton(
                    tooltip: 'Copia il link',
                    icon: const Icon(Icons.copy),
                    onPressed: () => Clipboard.setData(const ClipboardData(text: AzioniPC.download)),
                  ),
                ]),
                const Text('Se Windows avvisa «PC protetto», tocca «Ulteriori informazioni» › «Esegui comunque».'),
                const SizedBox(height: 12),
                const Text('2. Scrivi questo codice nella finestra del programma:', style: TextStyle(fontWeight: FontWeight.w600)),
                SelectableText(_codice!.codice, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: 6)),
                Text('Vale fino alle ${_quando(_codice!.scade.millisecondsSinceEpoch).split(' ').last}, una volta sola.'),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton.icon(onPressed: _abbina, icon: const Icon(Icons.link), label: Text(collegati.isEmpty ? 'Collega un PC' : 'Collega un altro PC')),
            if (collegati.isNotEmpty) OutlinedButton.icon(onPressed: _scollega, icon: const Icon(Icons.link_off), label: const Text('Scollega')),
          ]),
        ),
        if (registro.isNotEmpty) ...[
          const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Registro delle azioni', style: TextStyle(fontWeight: FontWeight.w600))),
          for (final r in registro)
            ListTile(
              dense: true,
              leading: Text(switch ('${r['stato']}') { 'fatto' => '✓', 'rifiutato' => '✋', 'errore' => '✗', 'scaduto' => '⌛', _ => '…' },
                  style: const TextStyle(fontSize: 18)),
              title: Text('${r['azione']} ${r['percorso'] ?? r['tipo'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_quando(r['creato'] as num?)} · ${r['stato']}'),
            ),
        ],
      ]),
    );
  }
}
