import 'dart:convert';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../servizi/voce.dart';
import '../tema.dart';
import '../servizi/senza_chiavi.dart';

/// Personalità di Surrexi (30/11/2026, pannello admin): il carattere con cui
/// risponde in chat e la voce con cui parla. Valgono per tutti; si salvano sul
/// server (/api/surrexi/personalita). Il carattere vale dal messaggio dopo; la
/// voce nuova viene preparata dal pod entro qualche minuto.
class PersonalitaPage extends StatefulWidget {
  final Surrexi surrexi;
  const PersonalitaPage({super.key, required this.surrexi});
  @override
  State<PersonalitaPage> createState() => _PersonalitaPageState();
}

class _PersonalitaPageState extends State<PersonalitaPage> {
  final _http = http.Client();
  final _carattere = TextEditingController();
  final _voce = TextEditingController();
  late final Lettore _lettore = Lettore(widget.surrexi.modello)
    ..onCambio = () {
      if (mounted) setState(() {});
    };
  bool _carico = true;
  bool _salvo = false;
  String? _errore;
  int _versioneVoce = 1;
  String _statoVoce = '';

  static const _caratteri = {
    'Giocosa': 'Gentile, curiosa e un po\' giocosa. Risposte chiare e naturali, con qualche tocco di ironia leggera.',
    'Seria e precisa': 'Seria, precisa e professionale. Va dritta al punto, niente battute, spiega con ordine.',
    'Ironica': 'Spiritosa e ironica, ama le battute e i giochi di parole, ma resta sempre gentile e utile.',
    'Affettuosa': 'Calda, affettuosa e incoraggiante. Fa sentire a proprio agio chi scrive e lo sprona con dolcezza.',
    'Misteriosa': 'Enigmatica e un po\' misteriosa, parla per immagini e indizi, ama le domande più delle risposte.',
    'Breve': 'Risponde sempre in poche frasi brevi, essenziali, senza giri di parole.',
  };
  static const _voci = {
    'Calda e giocosa': 'Voce femminile giovane e calda, italiana senza accento straniero, chiara e naturale. Tono gentile, curioso e un po\' giocoso, con un filo di mistero. Ritmo fluido e scorrevole.',
    'Misteriosa': 'Voce femminile adulta, bassa e vellutata, italiana, pacata e misteriosa. Parla lentamente, con pause espressive.',
    'Energica': 'Voce femminile giovane, squillante ed energica, italiana, allegra e sorridente. Ritmo vivace.',
    'Autorevole': 'Voce femminile matura, profonda e sicura, italiana, autorevole e rassicurante. Pronuncia nitida, ritmo calmo.',
    'Dolce': 'Voce femminile giovane, dolce e morbida, italiana, tono affettuoso e tranquillo, ritmo lento e rilassato.',
  };

  String get _chiave => widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
  String get _base => widget.surrexi.modello.serverBase;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  @override
  void dispose() {
    _lettore.chiudi();
    _http.close();
    _carattere.dispose();
    _voce.dispose();
    super.dispose();
  }

  Future<void> _carica() async {
    try {
      final r = await _http.get(Uri.parse('$_base/api/surrexi/personalita')).timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _carattere.text = (j['carattere'] as String?) ?? '';
      _voce.text = (j['voce'] as String?) ?? '';
      _versioneVoce = (j['versioneVoce'] as num?)?.toInt() ?? 1;
      await _aggiornaStatoVoce();
      setState(() => _carico = false);
    } catch (e) {
      setState(() {
        _carico = false;
        _errore = 'Non riesco a leggere la personalità: ${senzaChiavi(e)}';
      });
    }
  }

  Future<void> _aggiornaStatoVoce() async {
    try {
      final r = await _http.get(Uri.parse('$_base/api/surrexi/salute')).timeout(const Duration(seconds: 10));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final v = j['voce'] as Map<String, dynamic>?;
      String s;
      if (j['acceso'] != true) {
        s = 'Pod spento: la voce si prepara alla prossima accensione.';
      } else if (v == null) {
        s = 'Il pod non ha ancora il servizio voce: riavvialo una volta.';
      } else if (v['cambio'] != null) {
        s = 'Sul pod: ${v['cambio']}…';
      } else if (v['pronta'] == true) {
        final attiva = (v['versioneVoce'] as num?)?.toInt();
        s = attiva == _versioneVoce
            ? 'Voce pronta (versione $attiva).'
            : 'Il pod usa ancora la voce $attiva: passa alla $_versioneVoce entro qualche minuto.';
      } else {
        s = (v['errore'] as String?) ?? 'La voce si sta caricando sul pod…';
      }
      if (mounted) setState(() => _statoVoce = s);
    } catch (_) {}
  }

  Future<void> _salva() async {
    setState(() => _salvo = true);
    try {
      final r = await _http
          .post(Uri.parse('$_base/api/surrexi/personalita?k=${Uri.encodeComponent(_chiave)}&chi=Andrei'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({'carattere': _carattere.text.trim(), 'voce': _voce.text.trim()}))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw 'errore ${r.statusCode}';
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _versioneVoce = (j['versioneVoce'] as num?)?.toInt() ?? _versioneVoce;
      await _aggiornaStatoVoce();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Salvato. Il carattere vale dal prossimo messaggio; la voce nuova è pronta tra qualche minuto.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Non salvato: ${senzaChiavi(e)}')));
    } finally {
      if (mounted) setState(() => _salvo = false);
    }
  }

  Future<void> _ascolta() async {
    if (_lettore.parlando) return _lettore.ferma();
    final errore = await _lettore.leggi('Ciao, sono Surrexi. Questa è la mia voce: ti piace come suono?');
    if (errore != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errore)));
    _aggiornaStatoVoce();
  }

  Widget _titolo(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: const TextStyle(color: kOro, fontSize: 17, fontWeight: FontWeight.w700)),
      );

  Widget _scelte(Map<String, String> elenco, TextEditingController ctl) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in elenco.entries)
          ChoiceChip(
            label: Text(e.key),
            selected: ctl.text.trim() == e.value,
            selectedColor: kOro.withValues(alpha: 0.35),
            backgroundColor: kCarta,
            onSelected: (_) => setState(() => ctl.text = e.value),
          ),
      ]);

  Widget _campo(TextEditingController ctl, String suggerimento) => TextField(
        controller: ctl,
        minLines: 3,
        maxLines: 6,
        style: const TextStyle(color: Colors.white),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: suggerimento,
          filled: true,
          fillColor: kBarra,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kCarta,
        appBar: AppBar(
          backgroundColor: const Color(0xE01A1540),
          title: const Text('Personalità di Surrexi', style: TextStyle(color: kOro)),
          iconTheme: const IconThemeData(color: kOro),
        ),
        body: _carico
            ? const Center(child: CircularProgressIndicator(color: kOro))
            : _errore != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_errore!, style: const TextStyle(color: Colors.white70))))
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                    _titolo('Carattere'),
                    const Text('Come risponde in chat: tono, stile, lunghezza. Vale per tutti, dal prossimo messaggio.',
                        style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const SizedBox(height: 10),
                    _scelte(_caratteri, _carattere),
                    const SizedBox(height: 10),
                    _campo(_carattere, 'Oppure descrivilo tu… (vuoto = carattere di base)'),
                    _titolo('Voce'),
                    const Text('Come suona: descrivi timbro, età, tono e ritmo. Il pod crea la voce da questa descrizione '
                        '(qualche minuto) e la usa su tutti i pod.',
                        style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const SizedBox(height: 10),
                    _scelte(_voci, _voce),
                    const SizedBox(height: 10),
                    _campo(_voce, 'Oppure descrivila tu… (vuoto = voce di base)'),
                    const SizedBox(height: 10),
                    if (_statoVoce.isNotEmpty) Text(_statoVoce, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _ascolta,
                          icon: Icon(_lettore.parlando ? Icons.stop : Icons.play_arrow, color: kOro),
                          label: Text(_lettore.parlando ? 'Ferma' : 'Ascolta la voce attuale', style: const TextStyle(color: kOro)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: kOro, foregroundColor: const Color(0xFF10091F)),
                          onPressed: _salvo ? null : _salva,
                          child: Text(_salvo ? 'Salvo…' : 'Salva'),
                        ),
                      ),
                    ]),
                  ]),
      );
}
