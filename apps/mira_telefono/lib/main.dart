// Mira Telefono: Mira che gira tutta sull'iPhone, senza server né GPU noleggiate.
// Prima fase: scaricare il modello, aprirlo dal disco e misurare velocità e memoria.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mira_locale/mira_locale.dart';

import 'chat.dart';
import 'scaricamento.dart';
import 'versioni.dart';

void main() => runApp(const AppMiraTelefono());

const kColoreMira = Color(0xFFD9A066);

class AppMiraTelefono extends StatelessWidget {
  const AppMiraTelefono({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Mira Telefono',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: kColoreMira, brightness: Brightness.dark),
          scaffoldBackgroundColor: const Color(0xFF1E1A17),
          useMaterial3: true,
        ),
        home: const PaginaInizio(),
      );
}

class PaginaInizio extends StatefulWidget {
  const PaginaInizio({super.key});
  @override
  State<PaginaInizio> createState() => _PaginaInizioState();
}

class _PaginaInizioState extends State<PaginaInizio> {
  final _byte = <String, int>{};
  Scaricamento? _incorso;
  String? _errore;
  String _log = '';
  bool _apertura = false;
  bool _gpu = false;
  bool _pezzi = true;
  int _contesto = 2048;
  String? _chiusura; // ultime righe del registro se l'app si è chiusa da sola
  File? _registro;
  File? _segno;
  double _spazio = -1;

  @override
  void initState() {
    super.initState();
    _preparaRegistro();
    _aggiorna();
    // se i file arrivano dal PC mentre l'app è aperta, la lista si aggiorna da sola
    _controllo = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_incorso == null && !_apertura) _aggiorna();
    });
  }

  Timer? _controllo;

  @override
  void dispose() {
    _controllo?.cancel();
    super.dispose();
  }

  // Registro che resta anche se iOS chiude l'app: se c'è il segno «al lavoro», l'ultima volta si è chiusa da sola.
  Future<void> _preparaRegistro() async {
    try {
      final doc = await getApplicationDocumentsDirectory();
      final dir = Directory('${doc.path}/Mira');
      await dir.create(recursive: true);
      final reg = File('${dir.path}/registro.txt');
      final segno = File('${dir.path}/al-lavoro');
      if (await segno.exists() && await reg.exists()) {
        _chiusura = _ultimeRighe(await reg.readAsString(), 70);
        await reg.copy('${dir.path}/registro-precedente.txt');
      }
      if (await segno.exists()) await segno.delete();
      _registro = reg;
      _segno = segno;
      MiraLocale.apriRegistro(reg.path);
      MiraLocale.escludiDalBackup(dir.path);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  static String _ultimeRighe(String testo, int n) {
    final r = testo.split('\n').where((x) => x.trim().isNotEmpty).toList();
    return r.sublist(r.length > n ? r.length - n : 0).join('\n');
  }

  Future<void> _copia(String testo) async {
    await Clipboard.setData(ClipboardData(text: testo));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiato: incollalo nella chat con Claude')));
    }
  }

  Future<void> _copiaRegistro() async {
    final r = _registro;
    if (r == null || !await r.exists()) return;
    await _copia(_ultimeRighe(await r.readAsString(), 80));
  }

  Future<void> _aggiorna() async {
    if (_incorso == null) {
      try {
        await sistemaFileCopiati();
      } catch (_) {}
    }
    for (final v in versioni) {
      _byte[v.id] = await byteScaricati(v);
    }
    _spazio = MiraLocale.spazioLiberoMb();
    if (mounted) setState(() {});
  }

  Future<void> _scarica(VersioneMira v) async {
    if (_incorso != null) return;
    final s = _incorso = Scaricamento(v);
    final sub = s.avanzamento.listen((b) => setState(() => _byte[v.id] = b));
    setState(() => _errore = null);
    try {
      await s.avvia();
    } catch (e) {
      _errore = 'Scaricamento interrotto: $e. Tocca di nuovo «Scarica» per riprendere.';
    } finally {
      await sub.cancel();
      _incorso = null;
      await _aggiorna();
    }
  }

  Future<void> _apri(VersioneMira v) async {
    setState(() {
      _apertura = true;
      _errore = null;
      _log = '';
    });
    try {
      final percorso = await primoPezzo(v);
      await _segno?.writeAsString('${DateTime.now()}');
      if (MiraLocale.istanza.percorsoCaricato != percorso) {
        await MiraLocale.istanza.libera();
        if (_pezzi) {
          // memoria scritta davvero dall'app: area degli esperti + conversazione + calcolo (~600 MB)
          final st = MiraLocale.stima(percorso);
          final serve = ((st['area_esperti_mb'] as num?) ?? 0) + 600;
          final libera = (st['disponibile_mb'] as num?) ?? 0;
          if (libera > 0 && serve > libera) {
            throw ErroreMiraLocale('Memoria libera insufficiente: servono circa ${serve.round()} MB, liberi ${libera.round()} MB. '
                'Chiudi le altre app e riprova.', '$st');
          }
        }
        await MiraLocale.istanza.carica(percorso, opzioni: OpzioniMiraLocale(gpu: _gpu, contesto: _contesto, letturaAPezzi: _pezzi));
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaChat(versione: v)));
      await _segno?.delete().catchError((_) => File(''));
    } on ErroreMiraLocale catch (e) {
      _errore = e.messaggio;
      _log = e.log;
    } catch (e) {
      _errore = '$e';
    } finally {
      if (_errore != null) {
        try {
          await _segno?.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _apertura = false);
    }
  }

  Future<void> _diagnosi(VersioneMira v) async {
    final d = await cartellaVersione(v);
    final r = '${MiraLocale.diagnosiMmap([for (final f in v.file) '${d.path}/${f.nome}'])}\n'
        'stima lettura a pezzi: ${MiraLocale.stima('${d.path}/${v.file.first.nome}')}';
    setState(() {
      _errore = 'Prova memoria (mandala a Claude):';
      _log = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mira Telefono')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Mira gira tutta su questo iPhone: niente server, niente schede noleggiate. '
            'Il modello resta sul disco e il telefono legge solo i pezzi che servono a ogni parola.',
            style: t.textTheme.bodyMedium),
        const SizedBox(height: 8),
        if (_spazio >= 0) Text('Spazio libero: ${(_spazio / 1024).toStringAsFixed(1)} GB', style: t.textTheme.bodySmall),
        const SizedBox(height: 16),
        for (final v in versioni) _schedaVersione(v),
        const SizedBox(height: 8),
        SwitchListTile(
          title: const Text('Lettura a pezzi dal disco'),
          subtitle: const Text('Accesa = Mira legge dal disco solo gli esperti che le servono (consigliato sull\'iPhone). '
              'Spenta = vecchio metodo che mappa il file intero.'),
          value: _pezzi,
          onChanged: _apertura ? null : (x) => setState(() => _pezzi = x),
        ),
        SwitchListTile(
          title: const Text('Usa anche la grafica (Metal)'),
          subtitle: const Text('Spenta = solo processore. Utile per confrontare le velocità.'),
          value: _gpu && !_pezzi,
          onChanged: _apertura || _pezzi ? null : (x) => setState(() => _gpu = x),
        ),
        ListTile(
          title: const Text('Memoria della conversazione'),
          subtitle: Text('$_contesto token: più è grande, più RAM usa'),
          trailing: DropdownButton<int>(
            value: _contesto,
            items: const [2048, 4096, 8192].map((c) => DropdownMenuItem(value: c, child: Text('$c'))).toList(),
            onChanged: _apertura ? null : (c) => setState(() => _contesto = c ?? 2048),
          ),
        ),
        if (_chiusura != null) ...[
          const SizedBox(height: 12),
          Card(
            color: t.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('L\'ultima volta Mira si è chiusa da sola. Tocca «Copia diagnosi» e incollala nella chat con Claude.'),
                const SizedBox(height: 8),
                Row(children: [
                  FilledButton(onPressed: () => _copia(_chiusura!), child: const Text('Copia diagnosi')),
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => setState(() => _chiusura = null), child: const Text('Nascondi')),
                ]),
                const SizedBox(height: 8),
                SizedBox(
                  height: 220,
                  child: SingleChildScrollView(
                    reverse: true,
                    child: SelectableText(_chiusura!, style: const TextStyle(fontFamily: 'Courier', fontSize: 10)),
                  ),
                ),
              ]),
            ),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _copiaRegistro, icon: const Icon(Icons.copy, size: 16), label: const Text('Copia registro')),
        ),
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(color: t.colorScheme.error)),
        ],
        if (_log.isNotEmpty) ...[
          const SizedBox(height: 8),
          SelectableText(_log, style: const TextStyle(fontFamily: 'Courier', fontSize: 11)),
        ],
        const SizedBox(height: 24),
        Text('Più veloce dal PC: scarica i 3 file da huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF, poi app '
            '«Dispositivi Apple» → iPhone → File → Mira Telefono e trascinali lì. L\'app li mette a posto da sola.',
            style: t.textTheme.bodySmall),
      ]),
    );
  }

  Widget _schedaVersione(VersioneMira v) {
    final fatti = _byte[v.id] ?? 0;
    final pronta = fatti == v.byteTotali;
    final staScaricando = _incorso?.versione.id == v.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${v.titolo} · ${v.gb} GB', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(v.descrizione),
          const SizedBox(height: 10),
          if (!pronta) ...[
            LinearProgressIndicator(value: fatti / v.byteTotali),
            const SizedBox(height: 4),
            Text('${(fatti / 1e9).toStringAsFixed(2)} di ${v.gb} GB'
                '${staScaricando ? ' · tieni l\'app aperta, lo schermo resta acceso' : ''}'),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (pronta) ...[
              FilledButton(
                onPressed: _apertura ? null : () => _apri(v),
                child: Text(_apertura ? 'Apro Mira…' : 'Parla con Mira'),
              ),
              OutlinedButton(
                onPressed: _apertura ? null : () => _diagnosi(v),
                child: const Text('Prova memoria'),
              ),
            ]
            else if (staScaricando)
              OutlinedButton(onPressed: () => _incorso?.ferma(), child: const Text('Pausa'))
            else
              FilledButton(
                onPressed: _incorso != null ? null : () => _scarica(v),
                child: Text(fatti > 0 ? 'Riprendi' : 'Scarica'),
              ),
          ]),
        ]),
      ),
    );
  }
}
