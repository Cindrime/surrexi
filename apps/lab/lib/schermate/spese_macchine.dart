import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Spese delle macchine con soglia (15/12/2026): il server controlla ogni 30 minuti il saldo RunPod
/// e la spesa all'ora e manda una notifica se si supera una soglia. Non spegne niente da solo.
class PaginaSpeseMacchine extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaSpeseMacchine({super.key, required this.surrexi});
  @override
  State<PaginaSpeseMacchine> createState() => _PaginaSpeseMacchineState();
}

class _PaginaSpeseMacchineState extends State<PaginaSpeseMacchine> {
  final _saldo = TextEditingController();
  final _ora = TextEditingController();
  bool _attivo = true;
  Map<String, dynamic>? _ultimo;
  String? _errore;
  bool _carica = true;

  @override
  void initState() {
    super.initState();
    _leggi();
  }

  @override
  void dispose() {
    _saldo.dispose();
    _ora.dispose();
    super.dispose();
  }

  Future<void> _leggi() async {
    try {
      final j = await widget.surrexi.modello.speseMacchine();
      final s = (j['soglie'] as Map?) ?? const {};
      if (!mounted) return;
      setState(() {
        _saldo.text = '${s['saldoMin'] ?? 10}';
        _ora.text = '${s['oraMax'] ?? 6}';
        _attivo = s['attivo'] != false;
        _ultimo = (j['ultimo'] as Map?)?.cast<String, dynamic>();
        _errore = null;
      });
    } catch (e) {
      if (mounted) setState(() => _errore = '$e');
    } finally {
      if (mounted) setState(() => _carica = false);
    }
  }

  Future<void> _salva() async {
    double n(String t) => double.tryParse(t.replaceAll(',', '.').trim()) ?? -1;
    try {
      await widget.surrexi.modello.speseMacchine({'saldoMin': n(_saldo.text), 'oraMax': n(_ora.text), 'attivo': _attivo});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soglie salvate.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _ultimo;
    String cifra(Object? v) => v is num ? v.toStringAsFixed(2) : '—';
    return Scaffold(
      appBar: AppBar(title: const Text('Spese delle macchine')),
      body: _carica
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Text('Ogni mezz’ora il server guarda il saldo RunPod e quanto costano all’ora le macchine accese. '
                  'Se si supera una soglia ti arriva una notifica (al massimo una ogni 6 ore). Non spegne niente da solo.'),
              if (_errore != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_errore!)),
              if (u != null)
                ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text('Saldo ${cifra(u['saldo'])} \$ · adesso ${cifra(u['spesaOra'])} \$/h'),
                  subtitle: const Text('Ultimo controllo del server'),
                ),
              SwitchListTile(
                title: const Text('Avvisami'),
                value: _attivo,
                onChanged: (v) => setState(() => _attivo = v),
              ),
              TextField(
                controller: _saldo,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Avvisami se il saldo scende sotto (\$)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ora,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Avvisami se le macchine costano più di (\$ all’ora)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _salva, child: const Text('Salva')),
            ]),
    );
  }
}
