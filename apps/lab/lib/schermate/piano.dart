import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import '../tema.dart';
import 'indietro.dart';

/// «Il tuo piano»: piano attuale, quanto hai usato oggi e il listino dei
/// piani (vedi PIANI_AEHTRA sul server). I limiti li fa rispettare il server.
Future<void> apriPiano(BuildContext context, Surrexi surrexi) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCarta,
      builder: (_) => ConIndietro(child: _Piano(surrexi)),
    );

class _Piano extends StatefulWidget {
  final Surrexi surrexi;
  const _Piano(this.surrexi);
  @override
  State<_Piano> createState() => _PianoState();
}

class _PianoState extends State<_Piano> {
  Map<String, dynamic>? _d;
  bool _errore = false;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    final d = await widget.surrexi.modello.piano();
    if (!mounted) return;
    setState(() {
      _d = d;
      _errore = d == null;
    });
  }

  String _prezzo(num p) => p <= 0 ? 'Gratis' : '${p.toStringAsFixed(2).replaceAll('.', ',')} €/mese';
  String _tetto(num n) => n < 0 ? 'senza limite' : '$n';

  Future<void> _scegli(Map p) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: Text('Piano ${p['nome']}', style: const TextStyle(color: kOro)),
        content: const Text(
          'Il pagamento dentro l\'app non è ancora attivo. Per ora il piano lo attiva l\'amministratore '
          'sul tuo account: scrivigli il nome o l\'email con cui accedi.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Ok'))],
      ),
    );
  }

  Widget _barra(String etichetta, num usati, num tetto) {
    final frazione = tetto <= 0 ? 0.0 : (usati / tetto).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(etichetta, style: const TextStyle(color: Colors.white70, fontSize: 13))),
          Text(tetto < 0 ? '$usati' : '$usati / $tetto', style: const TextStyle(color: Colors.white, fontSize: 13)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: tetto < 0 ? 0 : frazione,
            minHeight: 6,
            backgroundColor: const Color(0x22FFFFFF),
            color: frazione >= 1 ? Colors.redAccent : kOro,
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final attuale = d?['piano'] as String?;
    final limiti = (d?['limiti'] as Map?) ?? const {};
    final usati = (d?['usati'] as Map?) ?? const {};
    final piani = ((d?['piani'] as List?) ?? const []).whereType<Map>().where((p) => p['id'] != 'ospite').toList();
    final nomeAttuale = attuale == 'admin'
        ? 'Admin'
        : ((d?['piani'] as List?) ?? const []).whereType<Map>().firstWhere((p) => p['id'] == attuale, orElse: () => const {})['nome'];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Il tuo piano', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (d == null && !_errore) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
            if (_errore) const Text('Non riesco a leggere il piano: controlla la connessione.', style: TextStyle(color: Colors.white70)),
            if (d != null) ...[
              Text('${nomeAttuale ?? attuale}${attuale == 'ospite' ? ' (senza account)' : ''}',
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
              if (d['scade'] is num)
                Text('Attivo fino al ${DateTime.fromMillisecondsSinceEpoch((d['scade'] as num).toInt()).toLocal().toString().substring(0, 10)}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 12),
              const Text('Oggi', style: TextStyle(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 6),
              _barra('Messaggi', (usati['msg'] as num?) ?? 0, (limiti['msg'] as num?) ?? 0),
              _barra('Foto e file', (usati['allegati'] as num?) ?? 0, (limiti['allegati'] as num?) ?? 0),
              const Text('I contatori si azzerano ogni giorno a mezzanotte.', style: TextStyle(color: Colors.white38, fontSize: 11)),
              if (attuale == 'ospite')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Accedi con un account (menu ⋯ → Accedi) per passare al piano Gratis.',
                      style: TextStyle(color: kOro, fontSize: 12)),
                ),
              const SizedBox(height: 16),
              for (final p in piani)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kBarra,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p['id'] == attuale ? kOro : const Color(0x22FFFFFF)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${p['nome']}', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(_prezzo((p['prezzo'] as num?) ?? 0), style: const TextStyle(color: kOro, fontSize: 13)),
                        const SizedBox(height: 6),
                        Text('${_tetto((p['msg'] as num?) ?? 0)} messaggi al giorno · ${_tetto((p['allegati'] as num?) ?? 0)} foto e file',
                            style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                    ),
                    if (p['id'] == attuale)
                      const Text('Attuale', style: TextStyle(color: kOro, fontSize: 12, fontWeight: FontWeight.w700))
                    else if (((p['prezzo'] as num?) ?? 0) > 0 && attuale != 'admin')
                      TextButton(onPressed: () => _scegli(p), child: const Text('Scegli')),
                  ]),
                ),
            ],
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
          ]),
        ),
      ),
    );
  }
}
