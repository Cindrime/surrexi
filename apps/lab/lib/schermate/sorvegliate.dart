import 'package:flutter/material.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Pagine sorvegliate (15/12/2026): l'interruttore, l'elenco con l'ultimo controllo e il tasto per toglierle.
class PaginaSorvegliate extends StatefulWidget {
  final Surrexi surrexi;
  const PaginaSorvegliate({super.key, required this.surrexi});
  @override
  State<PaginaSorvegliate> createState() => _PaginaSorvegliateState();
}

class _PaginaSorvegliateState extends State<PaginaSorvegliate> {
  Modello get _m => widget.surrexi.modello;
  Archivio get _a => widget.surrexi.archivio;
  List<Map<String, dynamic>>? _voci;
  String? _errore;

  @override
  void initState() {
    super.initState();
    _aggiorna();
  }

  Future<void> _aggiorna() async {
    try {
      final v = await _m.sorvegliate();
      if (mounted) setState(() { _voci = v; _errore = null; });
    } catch (e) {
      if (mounted) setState(() => _errore = '$e');
    }
  }

  Future<void> _togli(Map<String, dynamic> v) async {
    try {
      await _m.sorvegliaTogli('${v['id']}');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _aggiorna();
  }

  static String _quando(Object? ms) {
    if (ms is! num || ms <= 0) return 'mai';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    final m = DateTime.now().difference(d).inMinutes;
    if (m < 1) return 'adesso';
    if (m < 60) return '$m min fa';
    return '${d.day}/${d.month} alle ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _riga(Map<String, dynamic> v) {
    final s = (v['stato'] as Map?)?.cast<String, dynamic>() ?? const {};
    final parti = [
      SorvegliaPagina.descrivi(v),
      if (v['modo'] == 'prezzo' && s['valore'] is num) 'ora ${SorvegliaPagina.euro(s['valore'] as num)}',
      'controllata ${_quando(s['ultimo'])}',
      if (s['errore'] != null) 'ultimo errore: ${s['errore']}',
    ];
    return parti.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final attiva = (_a.leggi(SorvegliaPagina.chiave) ?? '1') != '0';
    final voci = _voci;
    return Scaffold(
      appBar: AppBar(title: const Text('Pagine sorvegliate')),
      body: RefreshIndicator(
        onRefresh: _aggiorna,
        child: ListView(
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.visibility_outlined),
              title: const Text('Sorveglia una pagina'),
              subtitle: const Text('Scrivi a Mira per esempio «avvisami quando il prezzo di https://… scende sotto 50 €», '
                  '«avvisami quando su https://… compare "disponibile"» o «tienimi d’occhio https://…». Il server la '
                  'ricontrolla ogni mezz’ora per 30 giorni e ti manda una notifica. Al massimo 10 pagine.'),
              value: attiva,
              onChanged: (v) async {
                await _a.scrivi(SorvegliaPagina.chiave, v ? '1' : '0');
                if (mounted) setState(() {});
              },
            ),
            const Divider(),
            if (_errore != null) ListTile(leading: const Icon(Icons.error_outline), title: Text(_errore!)),
            if (voci == null && _errore == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (voci != null && voci.isEmpty)
              const ListTile(title: Text('Nessuna pagina sorvegliata.')),
            for (final v in voci ?? const <Map<String, dynamic>>[])
              ListTile(
                leading: const Icon(Icons.language),
                title: Text('${v['nome'] ?? v['url']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(_riga(v)),
                onTap: () => launchUrl(Uri.parse('${v['url']}'), mode: LaunchMode.externalApplication),
                trailing: IconButton(
                  tooltip: 'Smetti di sorvegliare',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _togli(v),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
