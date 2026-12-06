import 'dart:async';
import 'dart:convert';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../tema.dart';

/// File d'addestramento di Surrexi caricati dall'app (1/12/2026).
///
/// L'admin sceglie un .jsonl (o uno .zip con dentro dei .jsonl); il server lo
/// controlla, toglie le righe che non vanno, sistema l'identità nel messaggio
/// di sistema e lo tiene privato. Entra nell'addestramento solo dopo
/// «Approva». «Addestra adesso» fa partire il lotto sul pod acceso, e qui sotto
/// si vede l'avanzamento in percentuale con l'ora di fine stimata.
class PannelloFileAddestramento extends StatefulWidget {
  final Surrexi surrexi;
  const PannelloFileAddestramento({super.key, required this.surrexi});
  @override
  State<PannelloFileAddestramento> createState() => _PannelloFileAddestramentoState();
}

class _PannelloFileAddestramentoState extends State<PannelloFileAddestramento> {
  final _http = http.Client();
  List<dynamic> _file = const [];
  Map<String, dynamic> _approvati = const {};
  Map<String, dynamic>? _prog;
  List<String> _righe = const []; // registro del lotto (lotto-stato), per la valutazione
  bool _carico = true, _invio = false;
  String? _errore;
  Timer? _timer;
  // 2/12/2026: salvataggio dell'adattatore sul server dal tasto «Salva sul server»
  Map<String, dynamic>? _salva;
  Timer? _timerSalva;
  // 2/12/2026: selezione di più file (elimina o segna addestrati in una volta)
  final Set<String> _sel = {};
  bool _lavoroMulti = false;

  String get _base => widget.surrexi.modello.serverBase;
  String get _chiave => widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
  Uri _u(String p, [Map<String, String>? q]) => Uri.parse('$_base$p').replace(queryParameters: {
        'k': _chiave,
        'chi': widget.surrexi.modello.nomeUtente,
        ...?q,
      });

  @override
  void initState() {
    super.initState();
    _aggiorna();
    // l'avanzamento si rilegge ogni 10 secondi finché il pannello è aperto
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _leggiProgresso());
    _leggiSalva();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timerSalva?.cancel();
    _http.close();
    super.dispose();
  }

  Future<void> _aggiorna() async {
    try {
      final r = await _http.get(_u('/api/surrexi/dati-elenco')).timeout(const Duration(seconds: 20));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _file = (j['file'] as List?) ?? const [];
      _approvati = (j['approvati'] as Map<String, dynamic>?) ?? const {};
      _errore = null;
    } catch (_) {
      _errore = 'Non riesco a leggere i file dal server.';
    }
    await _leggiProgresso(ridisegna: false);
    if (mounted) setState(() => _carico = false);
  }

  Future<void> _leggiProgresso({bool ridisegna = true}) async {
    try {
      final r = await _http.get(Uri.parse('$_base/api/surrexi/lotto-progresso')).timeout(const Duration(seconds: 15));
      final p = (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>)['progresso'] as Map<String, dynamic>?;
      final eraAttivo = _prog?['attivo'] == true;
      _prog = p;
      if (eraAttivo && p?['attivo'] != true) unawaited(_aggiorna()); // finito: rileggo lo stato dei file
      try {
        final rs = await _http.get(Uri.parse('$_base/api/surrexi/lotto-stato')).timeout(const Duration(seconds: 15));
        _righe = (((jsonDecode(utf8.decode(rs.bodyBytes)) as Map<String, dynamic>)['righe'] as List?) ?? const []).map((e) => e.toString()).toList();
      } catch (_) {}
      if (ridisegna && mounted) setState(() {});
    } catch (_) {}
  }

  /// Addestramento davvero in corso: «attivo» e aggiornato da meno di 10 minuti.
  /// Se il pod si spegne o viene migrato a metà, l'ultimo stato resta «attivo» per sempre:
  /// senza questo controllo il tasto «Addestra adesso» restava bloccato (2/12/2026).
  bool get _inCorso {
    final p = _prog;
    if (p == null || p['attivo'] != true) return false;
    final q = DateTime.tryParse(p['quando']?.toString() ?? '');
    return q == null || DateTime.now().difference(q.toLocal()).inMinutes < 10;
  }

  void _avviso(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  // ---------------- caricamento ----------------
  Future<void> _carica() async {
    // 2/12/2026: su iPhone l'estensione .jsonl non è un tipo conosciuto, e con il filtro per
    // estensione i file restavano grigi. Si lascia scegliere qualsiasi file e si filtra dopo.
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true, allowMultiple: true);
    if (r == null || r.files.isEmpty) return;
    final scartati = r.files.where((f) => !RegExp(r'\.(jsonl|zip|txt|json)$', caseSensitive: false).hasMatch(f.name)).map((f) => f.name).toList();
    if (scartati.length == r.files.length) return _avviso('Scegli file .jsonl o .zip (ignorati: ${scartati.join(', ')}).');
    // da uno .zip si prendono tutti i .jsonl che contiene
    final daMandare = <MapEntry<String, String>>[];
    for (final f in r.files) {
      if (scartati.contains(f.name)) continue;
      final b = f.bytes;
      if (b == null) continue;
      if (f.name.toLowerCase().endsWith('.zip')) {
        for (final a in ZipDecoder().decodeBytes(b)) {
          if (a.isFile && a.name.toLowerCase().endsWith('.jsonl') && !a.name.contains('__MACOSX')) {
            daMandare.add(MapEntry(a.name.split('/').last, utf8.decode(a.content as List<int>, allowMalformed: true)));
          }
        }
      } else {
        daMandare.add(MapEntry(f.name, utf8.decode(b, allowMalformed: true)));
      }
    }
    if (daMandare.isEmpty) return _avviso('Nessun file .jsonl trovato.');
    if (!mounted) return;
    // 2/12/2026: prima si sceglie il cervello (Surrexi o AFFINITY), poi il tipo di file
    final cervello = await _chiediCervello(daMandare.length);
    if (cervello == null || !mounted) return;
    final scelta = cervello == 'affinity' ? await _chiediTipoAffinity(daMandare.length) : await _chiediIdentita(daMandare.length);
    if (scelta == null) return;
    setState(() => _invio = true);
    final rapporti = <Map<String, dynamic>>[];
    for (final f in daMandare) {
      try {
        // l'esame di AFFINITY si riconosce dal nome (il lotto lo cerca così): «affinity_…»;
        // un esame di Surrexi non deve contenere «affinity» nel nome, se no finirebbe all'altro cervello
        final nomeEsame = cervello == 'affinity'
            ? (f.key.toLowerCase().contains('affinity') ? f.key : 'affinity_${f.key}')
            : f.key.replaceAll(RegExp('affinity', caseSensitive: false), 'aethra');
        final q = scelta == 'esame' ? {'nome': nomeEsame, 'tipo': 'esame'} : {'nome': f.key, 'identita': scelta};
        final res = await _http
            .post(_u('/api/surrexi/dati-carica', q), headers: const {'content-type': 'application/x-ndjson; charset=utf-8'}, body: utf8.encode(f.value))
            .timeout(const Duration(seconds: 90));
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        rapporti.add({'nome': f.key, ...j});
      } catch (_) {
        rapporti.add({'nome': f.key, 'ok': false, 'errore': 'Invio non riuscito: controlla la connessione.'});
      }
    }
    if (!mounted) return;
    setState(() => _invio = false);
    await _aggiorna();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (_) => _DialogoRapporti(rapporti));
  }

  Future<String?> _chiediCervello(int n) => showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          backgroundColor: kCarta,
          title: Text(n == 1 ? 'Per chi è questo file?' : 'Per chi sono questi file? ($n)', style: const TextStyle(color: kOro)),
          children: [
            _opzione(c, 'aethra', 'Surrexi (chat)', 'L\'adattatore della chat di tutti i giorni'),
            _opzione(c, 'affinity', 'AFFINITY (enigmi)', 'L\'adattatore che crea e corregge gli enigmi del gioco: la chat non viene toccata'),
          ],
        ),
      );

  Future<String?> _chiediTipoAffinity(int n) => showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          backgroundColor: kCarta,
          title: Text(n == 1 ? 'AFFINITY: che file è?' : 'AFFINITY: che file sono? ($n)', style: const TextStyle(color: kOro)),
          children: [
            _opzione(c, 'affinity', 'Addestramento', 'Esempi di enigmi da imparare (crea, correggi, classifica, difficoltà…)'),
            _opzione(c, 'esame', 'È un esame (non si addestra)', 'Enigmi da indovinare, usati solo per misurare l\'adattatore AFFINITY prima e dopo'),
          ],
        ),
      );

  Future<String?> _chiediIdentita(int n) => showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          backgroundColor: kCarta,
          title: Text(n == 1 ? 'Surrexi: che file è?' : 'Surrexi: che file sono? ($n)', style: const TextStyle(color: kOro)),
          children: [
            _opzione(c, 'quotidiana', 'Uso quotidiano (consigliato)', 'Surrexi come IA di tutti i giorni: scrivere, studiare, conti, vita quotidiana'),
            _opzione(c, 'originale', 'Lascia il messaggio di sistema', 'Tiene quello del file, togliendo solo il nome del creatore'),
            _opzione(c, 'esame', 'È un esame (non si addestra)', 'Domande con la risposta attesa, usate solo per misurare Surrexi prima e dopo'),
          ],
        ),
      );

  Widget _opzione(BuildContext c, String v, String t, String s) => SimpleDialogOption(
        onPressed: () => Navigator.pop(c, v),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(s, style: const TextStyle(fontSize: 12, color: Colors.white60)),
        ]),
      );

  // ---------------- decisioni ----------------
  Future<void> _esito(Map f, String azione) async {
    if (azione == 'elimina') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Eliminare il file?'),
          content: Text('«${f['nome']}» verrà cancellato dal server. Non si può annullare.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elimina')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      final r = await _http
          .post(_u('/api/surrexi/dati-esito'), headers: const {'content-type': 'application/json'}, body: jsonEncode({'id': f['id'], 'azione': azione}))
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (j['ok'] != true) _avviso(j['errore']?.toString() ?? 'Operazione non riuscita.');
    } catch (_) {
      _avviso('Operazione non riuscita: controlla la connessione.');
    }
    await _aggiorna();
  }

  /// La stessa azione su tutti i file selezionati.
  Future<void> _esitoMulti(String azione) async {
    final scelti = _file.whereType<Map>().where((f) => _sel.contains('${f['id']}')).toList();
    final daFare = azione == 'addestrato' ? scelti.where((f) => f['stato'] == 'approvato').toList() : scelti;
    if (daFare.isEmpty) return;
    if (azione == 'elimina') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Eliminare ${daFare.length} file?'),
          content: const Text('Verranno cancellati dal server. Non si può annullare.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elimina', style: TextStyle(color: Colors.redAccent))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _lavoroMulti = true);
    var falliti = 0;
    for (final f in daFare) {
      try {
        final r = await _http
            .post(_u('/api/surrexi/dati-esito'), headers: const {'content-type': 'application/json'}, body: jsonEncode({'id': f['id'], 'azione': azione}))
            .timeout(const Duration(seconds: 20));
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        if (j['ok'] != true) falliti++;
      } catch (_) {
        falliti++;
      }
    }
    if (!mounted) return;
    setState(() {
      _lavoroMulti = false;
      _sel.clear();
    });
    _avviso(falliti == 0 ? 'Fatto su ${daFare.length} file.' : 'Fatto, ma $falliti file non sono riusciti: riprova.');
    await _aggiorna();
  }

  Widget _barraSelezione() {
    final scelti = _file.whereType<Map>().where((f) => _sel.contains('${f['id']}')).toList();
    final approvati = scelti.where((f) => f['stato'] == 'approvato').length;
    final addestrati = _file.whereType<Map>().where((f) => f['stato'] == 'addestrato').map((f) => '${f['id']}').toSet();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(color: kOro.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
      child: _lavoroMulti
          ? const Padding(padding: EdgeInsets.all(10), child: LinearProgressIndicator())
          : Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 2, children: [
              Text('${_sel.length} selezionati', style: const TextStyle(color: kOro, fontWeight: FontWeight.w700)),
              TextButton(
                onPressed: addestrati.isEmpty ? null : () => setState(() => _sel.addAll(addestrati)),
                child: const Text('+ tutti gli addestrati'),
              ),
              if (approvati > 0) TextButton(onPressed: () => _esitoMulti('addestrato'), child: Text('Segna addestrati ($approvati)')),
              TextButton(onPressed: () => _esitoMulti('elimina'), child: const Text('Elimina', style: TextStyle(color: Colors.redAccent))),
              TextButton(onPressed: () => setState(_sel.clear), child: const Text('Annulla')),
            ]),
    );
  }

  Widget _schedaSelezione(Map f) {
    final id = '${f['id']}';
    final stato = f['stato']?.toString() ?? '';
    final scelto = _sel.contains(id);
    void cambia() => setState(() => scelto ? _sel.remove(id) : _sel.add(id));
    return Card(
      color: scelto ? kOro.withValues(alpha: .15) : kCarta,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: cambia,
        onLongPress: cambia,
        leading: Checkbox(value: scelto, onChanged: (_) => cambia()),
        title: Text(f['nome']?.toString() ?? '', style: const TextStyle(fontSize: 14)),
        subtitle: Text('${f['esempi']} esempi · ${_cervello(f)}', style: const TextStyle(fontSize: 12, color: Colors.white60)),
        trailing: Text(stato, style: TextStyle(color: _colori[stato] ?? Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Future<void> _addestraAdesso() async {
    final a = _approvati;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Addestrare adesso?'),
        content: Text('${a['file']} file approvati, ${a['esempi']} esempi.\n'
            'Durata stimata su A100: circa ${a['minuti']} minuti'
            '${(a['tariffa'] as num? ?? 0) > 0 ? ', costo circa ${(a['costo'] as num).toStringAsFixed(2).replaceAll('.', ',')} \$ (pod a ${(a['tariffa'] as num).toStringAsFixed(2).replaceAll('.', ',')} \$/ora)' : ''}.\n\n'
            'Il pod deve essere acceso. Se Surrexi peggiora all\'esame, il sistema rimette da solo la versione di prima.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Addestra')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await _http.post(_u('/api/surrexi/addestra-adesso')).timeout(const Duration(seconds: 40));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _avviso(j['ok'] == true ? 'Addestramento partito: l\'avanzamento compare qui sotto.' : (j['errore']?.toString() ?? 'Non è partito.'));
    } catch (_) {
      _avviso('Il server non risponde.');
    }
    await _leggiProgresso();
  }

  Future<void> _soloEsame() async {
    // 3/12/2026: si sceglie quale cervello esaminare (prima partiva sempre Surrexi)
    final c = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Fare solo l\'esame?'),
        content: const Text('Risponde alle domande dell\'esame così com\'è adesso: niente addestramento, l\'adattatore non si tocca. '
            'Dura qualche minuto e la chat resta attiva. Il risultato compare in «Com\'è andata».\n\nQuale cervello vuoi esaminare?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annulla')),
          OutlinedButton(onPressed: () => Navigator.pop(c, 'affinity'), child: const Text('AFFINITY')),
          FilledButton(onPressed: () => Navigator.pop(c, 'aethra'), child: const Text('Surrexi')),
        ],
      ),
    );
    if (c == null) return;
    try {
      final r = await _http.post(_u('/api/surrexi/esame-adesso', {'c': c})).timeout(const Duration(seconds: 40));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _avviso(j['ok'] == true ? 'Esame di ${c == 'affinity' ? 'AFFINITY' : 'Surrexi'} partito: il risultato compare qui sotto.' : (j['errore']?.toString() ?? 'Non è partito.'));
    } catch (_) {
      _avviso('Il server non risponde.');
    }
    await _leggiProgresso();
  }

  // ---------------- salvataggio sul server ----------------
  bool get _salvaInCorso {
    final f = _salva?['fase']?.toString() ?? '';
    if (f != 'preparo' && f != 'carico' && f != 'controllo' && f != 'salvato') return false;
    final q = DateTime.tryParse(_salva?['quando']?.toString() ?? '');
    return q == null || DateTime.now().difference(q.toLocal()).inMinutes < 10;
  }

  Future<void> _leggiSalva() async {
    try {
      final r = await _http.get(_u('/api/surrexi/salva-stato')).timeout(const Duration(seconds: 25));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (j['ok'] == false && j['errore'] != null) return; // pod spento o vecchio: niente barra
      if (!mounted) return;
      setState(() => _salva = j);
      if (_salvaInCorso) {
        _timerSalva ??= Timer.periodic(const Duration(seconds: 3), (_) => _leggiSalva());
      } else {
        _timerSalva?.cancel();
        _timerSalva = null;
      }
    } catch (_) {}
  }

  Future<void> _salvaSulServer() async {
    // 2/12/2026: un tocco salva tutto: Surrexi nel suo posto e AFFINITY nel suo, uno dopo l'altro
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Salvare sul server?'),
        content: const Text('Copio dal pod al server l\'adattatore di Surrexi e quello di AFFINITY, ognuno nel suo posto, '
            'e ricontrollo che le copie siano identiche. Dura una ventina di minuti; la chat resta attiva.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salva')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await _http.post(_u('/api/surrexi/salva-adesso', {'c': 'tutti'})).timeout(const Duration(seconds: 40));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (j['ok'] != true) {
        _avviso(j['errore']?.toString() ?? 'Non è partito.');
        return;
      }
      _avviso('Salvataggio partito: segui la barra qui sotto.');
    } catch (_) {
      _avviso('Il server non risponde.');
      return;
    }
    await _leggiSalva();
    _timerSalva ??= Timer.periodic(const Duration(seconds: 3), (_) => _leggiSalva());
  }

  Widget _barraSalva() {
    final s = _salva;
    final fase = s?['fase']?.toString() ?? '';
    if (s == null || fase.isEmpty || fase == 'nessuno') return const SizedBox.shrink();
    final q = DateTime.tryParse(s['quando']?.toString() ?? '');
    if (!_salvaInCorso && (q == null || DateTime.now().difference(q.toLocal()).inHours > 12)) return const SizedBox.shrink();
    final fatti = (s['fatti'] as num?)?.toDouble() ?? 0, tot = (s['totale'] as num?)?.toDouble() ?? 0;
    final parte = (s['parte'] as num?)?.toInt() ?? 1, di = (s['di'] as num?)?.toInt() ?? 1;
    final pezzo = tot > 0 ? (fatti / tot).clamp(0.0, 1.0) : 0.0;
    final perc = fase == 'salvato' ? parte / di : ((parte - 1 + pezzo) / di).clamp(0.0, 1.0);
    final chi = switch (s['adattatore']) { 'affinity' => 'AFFINITY', 'aethra' => 'Surrexi', _ => 'Surrexi e AFFINITY' };
    final fermo = (fase == 'preparo' || fase == 'carico' || fase == 'controllo' || fase == 'salvato') && !_salvaInCorso;
    final (colore, titolo) = switch (fase) {
      'fatto' => (Colors.greenAccent, 'Salvato sul server · $chi'),
      'errore' => (Colors.orangeAccent, 'Salvataggio non riuscito · $chi'),
      _ when fermo => (Colors.orangeAccent, 'Salvataggio interrotto · $chi (il pod non manda più notizie)'),
      _ => (kOro, 'Salvataggio sul server · $chi'),
    };
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: colore.withValues(alpha: 0.5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(titolo, style: TextStyle(color: colore, fontWeight: FontWeight.w700))),
          if (_salvaInCorso) Text('${(perc * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        ]),
        if (_salvaInCorso || fase == 'fatto') ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: fase == 'preparo' ? null : (fase == 'fatto' ? 1 : perc), minHeight: 8, color: colore),
          ),
        ],
        const SizedBox(height: 6),
        Text('${_salvaInCorso && di > 1 ? '($parte di $di) ' : ''}${s['messaggio'] ?? ''} · ${_ora(s['quando']?.toString())}',
            style: const TextStyle(fontSize: 12, color: Colors.white60)),
      ]),
    );
  }

  // ---------------- disegno ----------------
  String _ora(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '—';
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Widget _barraProgresso() {
    final p = _prog;
    if (p == null) return const SizedBox.shrink();
    final attivo = _inCorso;
    final fermo = p['attivo'] == true && !attivo; // diceva «in corso» ma il pod non manda più notizie
    final perc = (p['percentuale'] as num?)?.toDouble() ?? 0;
    final quando = DateTime.tryParse(p['quando']?.toString() ?? '');
    final vecchio = quando != null && DateTime.now().difference(quando.toLocal()).inMinutes > 3;
    if (!attivo && (quando == null || DateTime.now().difference(quando.toLocal()).inHours > 12)) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kCarta, borderRadius: BorderRadius.circular(12), border: Border.all(color: kOro.withValues(alpha: .35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(attivo ? 'Addestramento in corso${(p['pezzo'] ?? '') != '' ? ' · ${p['pezzo']}' : ''}' : fermo ? 'Ultimo addestramento: interrotto (il pod non risponde più)' : 'Ultimo addestramento: ${p['fase']}',
                style: const TextStyle(color: kOro, fontWeight: FontWeight.w700)),
          ),
          Text('${perc.toStringAsFixed(perc >= 10 ? 0 : 1).replaceAll('.', ',')}%', style: const TextStyle(color: kOro, fontWeight: FontWeight.w800, fontSize: 18)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: (perc / 100).clamp(0, 1), minHeight: 10, backgroundColor: Colors.white12, color: kOro),
        ),
        const SizedBox(height: 8),
        if (attivo) ...[
          Text('Fase ${p['fase_n']} di ${p['fasi']}: ${p['fase']}${(p['dettaglio'] ?? '') != '' ? ' · ${p['dettaglio']}' : ''}',
              style: const TextStyle(fontSize: 13)),
          Text('Fine stimata alle ${_ora(p['fine_stimata']?.toString())} · mancano circa ${((p['restano_min'] as num?) ?? 0).round()} min',
              style: const TextStyle(fontSize: 13, color: Colors.white70)),
          if (vecchio) const Text('Nessun aggiornamento da qualche minuto: il pod potrebbe essersi fermato.', style: TextStyle(fontSize: 12, color: Colors.orangeAccent)),
        ] else
          Text('Concluso alle ${_ora(p['quando']?.toString())}', style: const TextStyle(fontSize: 13, color: Colors.white70)),
      ]),
    );
  }

  // ---------------- valutazione (2/12/2026) ----------------
  // Com'è andato l'ultimo addestramento: esame prima e dopo, perdita, materie, verdetto.
  Widget _schedaValutazione(Valutazione? v, String chi) {
    if (v == null) return const SizedBox.shrink();
    if (v.quando != null && DateTime.now().difference(v.quando!).inDays >= 3) return const SizedBox.shrink();
    // l'ultimo registro non arriva alla fine e il pod non lavora più: si è fermato a metà
    if (v.esito == 'in corso' && !_inCorso) v.esito = 'interrotto';
    final (Color colore, String titolo) = switch (v.esito) {
      'esame' => (kOro, 'Solo esame: nessun addestramento, adattatore non toccato'),
      'interrotto' => (Colors.orangeAccent, 'Interrotto prima della fine (pod spento o migrato): l\'ultimo esame resta valido'),
      // la fase vera arriva dalla barra di avanzamento; il registro può perdere qualche riga
      'in corso' => (kOro, 'In corso: ${(_inCorso && (_prog?['fase'] ?? '').toString().isNotEmpty) ? _prog!['fase'].toString().toLowerCase() : v.passo}'),
      'migliorata' => (Colors.lightGreenAccent, 'Sta andando bene: è migliorata'),
      'stabile' => (Colors.lightGreenAccent, 'Bene: non ha perso niente'),
      'tenuta' => (Colors.amberAccent, 'Un po\' giù, ma entro il margine: tenuta'),
      'peggiorata' => (Colors.redAccent, 'Peggiorata: rimessa la versione di prima'),
      'niente' => (Colors.white54, 'Niente da addestrare'),
      _ => (Colors.redAccent, 'Errore: ${v.errore ?? 'si è fermato'}'),
    };
    String n(num x) => x.toStringAsFixed(2).replaceAll('.', ',');
    final righe = <Widget>[];
    if (v.prima != null) {
      final d = v.dopo == null ? null : v.dopo!.$1 - v.prima!.$1;
      righe.add(Text(
          'Esame: ${v.prima!.$1} su ${v.prima!.$2}'
          '${v.dopo == null ? (v.esito == 'esame' ? '' : ' (prima dell\'addestramento)') : ' → ${v.dopo!.$1} su ${v.dopo!.$2}  (${d! > 0 ? '+' : ''}$d)'}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)));
    }
    final dett = [
      if (v.esempi != null) '${v.esempi} esempi',
      if (v.minuti != null) '${v.minuti!.round()} min',
      if (v.perdita != null) 'perdita ${n(v.perdita!)}${v.perdita! <= .5 ? ' (buona)' : v.perdita! <= 1 ? ' (discreta)' : ' (alta: ha imparato poco)'}',
    ];
    if (dett.isNotEmpty) righe.add(Text(dett.join(' · '), style: const TextStyle(fontSize: 13, color: Colors.white70)));
    if (v.salvato == false) righe.add(const Text('Attenzione: adattatore non salvato sul server.', style: TextStyle(fontSize: 12, color: Colors.orangeAccent)));
    if (v.aree.isNotEmpty) {
      righe.add(const SizedBox(height: 6));
      for (final a in v.aree) {
        final c = a.dopo > a.prima ? Colors.lightGreenAccent : a.dopo < a.prima ? Colors.redAccent : Colors.white60;
        righe.add(Row(children: [
          Expanded(child: Text(a.nome, style: const TextStyle(fontSize: 13))),
          Text('${a.prima} → ${a.dopo} / ${a.totale}', style: TextStyle(fontSize: 13, color: c, fontWeight: FontWeight.w600)),
        ]));
      }
    }
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kCarta, borderRadius: BorderRadius.circular(12), border: Border.all(color: colore.withValues(alpha: .5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Com\'è andata · $chi${v.quando != null ? ' · ${_ora(v.quando!.toIso8601String())}' : ''}',
            style: const TextStyle(color: kOro, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(titolo, style: TextStyle(color: colore, fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 6),
        ...righe,
      ]),
    );
  }

  static const _colori = {'da approvare': Colors.orangeAccent, 'approvato': Colors.lightGreenAccent, 'addestrato': Colors.lightBlueAccent, 'scartato': Colors.white38, 'esame': Colors.purpleAccent};

  Widget _schedaFile(Map f) {
    final rap = (f['rapporto'] as Map?) ?? const {};
    final tolte = (rap['tolte'] as Map?) ?? const {};
    final nTolte = tolte.values.fold<num>(0, (a, b) => a + (b as num));
    final stato = f['stato']?.toString() ?? '';
    return Card(
      color: kCarta,
      margin: const EdgeInsets.symmetric(vertical: 4),
      // 2/12/2026: tenendo premuto il file compaiono subito i tasti (elimina compreso)
      child: GestureDetector(
        onLongPress: () => _menuFile(f),
        child: ExpansionTile(
        title: Text(f['nome']?.toString() ?? '', style: const TextStyle(fontSize: 14)),
        subtitle: Text('${f['esempi']} esempi${nTolte > 0 ? ' · $nTolte righe tolte' : ''} · ${_identita(f['identita'])} · ${_cervello(f)}',
            style: const TextStyle(fontSize: 12, color: Colors.white60)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(stato, style: TextStyle(color: _colori[stato] ?? Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          const Icon(Icons.expand_more, size: 18, color: Colors.white38), // si tocca per i tasti (approva, scarta, elimina)
        ]),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RapportoFile(rap),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            if (stato == 'da approvare') FilledButton(onPressed: () => _esito(f, 'approva'), child: const Text('Approva')),
            if (stato == 'da approvare') OutlinedButton(onPressed: () => _esito(f, 'scarta'), child: const Text('Scarta')),
            // 2/12/2026: un file già studiato ma rimasto «approvato» (pod fermato prima di segnarlo)
            // si toglie dal prossimo addestramento senza perderne la traccia
            if (stato == 'approvato') OutlinedButton(onPressed: () => _esito(f, 'addestrato'), child: const Text('Segna già addestrato')),
            TextButton(onPressed: () => _esito(f, 'elimina'), child: const Text('Elimina', style: TextStyle(color: Colors.redAccent))),
          ]),
        ],
      ),
      ),
    );
  }

  Future<void> _menuFile(Map f) async {
    HapticFeedback.mediumImpact();
    final stato = f['stato']?.toString() ?? '';
    final scelta = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kCarta,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(f['nome']?.toString() ?? '', style: const TextStyle(color: kOro, fontWeight: FontWeight.w600)),
          ),
          if (stato == 'da approvare') ListTile(leading: const Icon(Icons.check), title: const Text('Approva'), onTap: () => Navigator.pop(c, 'approva')),
          if (stato == 'da approvare') ListTile(leading: const Icon(Icons.block), title: const Text('Scarta'), onTap: () => Navigator.pop(c, 'scarta')),
          if (stato == 'approvato') ListTile(leading: const Icon(Icons.done_all), title: const Text('Segna già addestrato'), onTap: () => Navigator.pop(c, 'addestrato')),
          ListTile(leading: const Icon(Icons.checklist), title: const Text('Seleziona più file'), onTap: () => Navigator.pop(c, 'seleziona')),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
            title: const Text('Elimina', style: TextStyle(color: Colors.redAccent)),
            onTap: () => Navigator.pop(c, 'elimina'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (scelta == 'seleziona') {
      if (mounted) setState(() => _sel.add('${f['id']}'));
      return;
    }
    if (scelta != null && mounted) await _esito(f, scelta);
  }

  /// A quale adattatore va il file: AFFINITY se è «regista di AFFINITY» o un esame con «affinity» nel nome.
  String _cervello(Map f) {
    final aff = f['identita'] == 'affinity' || (f['identita'] == 'esame' && '${f['nome']}'.toLowerCase().contains('affinity'));
    return aff ? '→ AFFINITY' : '→ Surrexi';
  }

  String _identita(dynamic v) => switch (v) {
        'quotidiana' => 'uso quotidiano',
        'affinity' => 'regista di AFFINITY',
        'originale' => 'sistema del file',
        'esame' => 'esame',
        _ => '—',
      };

  @override
  Widget build(BuildContext context) {
    if (_chiave.isEmpty) return const SizedBox.shrink();
    final esempi = (_approvati['esempi'] as num?) ?? 0;
    final attivo = _inCorso;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(
        padding: EdgeInsets.only(top: 14, bottom: 6),
        child: Text('File d\'addestramento', style: TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15)),
      ),
      const Text('Carica un .jsonl o uno .zip: il server lo controlla e lo tiene privato. Entra nell\'addestramento solo dopo «Approva».',
          style: TextStyle(fontSize: 12, color: Colors.white60)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(
          icon: _invio ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.upload_file, size: 18),
          onPressed: _invio ? null : _carica,
          label: Text(_invio ? 'Invio e controllo…' : 'Carica file'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.model_training, size: 18),
          onPressed: esempi > 0 && !attivo ? _addestraAdesso : null,
          label: Text(attivo ? 'Addestramento in corso' : 'Addestra adesso ($esempi esempi)'),
        ),
        // 2/12/2026: solo l'esame di Surrexi, per vedere come va senza addestrarla
        OutlinedButton.icon(
          icon: const Icon(Icons.fact_check_outlined, size: 18),
          onPressed: attivo ? null : _soloEsame,
          label: const Text('Fai solo l\'esame'),
        ),
        // 2/12/2026: copia dell'adattatore sul server, con la sua barra
        OutlinedButton.icon(
          icon: _salvaInCorso ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_upload_outlined, size: 18),
          onPressed: attivo || _salvaInCorso ? null : _salvaSulServer,
          label: Text(_salvaInCorso ? 'Salvataggio in corso…' : 'Salva sul server'),
        ),
      ]),
      _barraSalva(),
      _barraProgresso(),
      _schedaValutazione(Valutazione.daRegistro(_righe, affinity: false), 'Surrexi'),
      _schedaValutazione(Valutazione.daRegistro(_righe, affinity: true), 'AFFINITY'),
      if (_carico) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
      if (_errore != null) Text(_errore!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
      if (_sel.isNotEmpty) _barraSelezione(),
      for (final f in _file) _sel.isNotEmpty ? _schedaSelezione(f as Map) : _schedaFile(f as Map),
    ]);
  }
}

/// Resoconto del controllo di un file: righe tolte con il motivo, avvisi, esempi a caso da leggere.
class _RapportoFile extends StatelessWidget {
  final Map rap;
  const _RapportoFile(this.rap);
  @override
  Widget build(BuildContext context) {
    final tolte = (rap['tolte'] as Map?) ?? const {};
    final avvisi = (rap['avvisi'] as Map?) ?? const {};
    final campioni = (rap['campioni'] as List?) ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Righe nel file: ${rap['righe']} · tenute: ${rap['valide']}', style: const TextStyle(fontSize: 13)),
      for (final e in tolte.entries) Text('✗ ${e.value} tolte: ${e.key}', style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
      for (final e in avvisi.entries) Text('⚠ ${e.value}: ${e.key}', style: const TextStyle(fontSize: 12, color: Colors.amberAccent)),
      if (campioni.isNotEmpty) ...[
        const SizedBox(height: 6),
        const Text('Esempi presi a caso, da rileggere prima di approvare:', style: TextStyle(fontSize: 12, color: Colors.white60)),
        for (final c in campioni)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('D: ${(c as Map)['domanda']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text('R: ${c['risposta']}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ]),
          ),
      ],
    ]);
  }
}

class _DialogoRapporti extends StatelessWidget {
  final List<Map<String, dynamic>> rapporti;
  const _DialogoRapporti(this.rapporti);
  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Controllo dei file', style: TextStyle(color: kOro)),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            for (final r in rapporti) ...[
              Text(r['nome']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (r['ok'] == true)
                _RapportoFile(((r['file'] as Map?)?['rapporto'] as Map?) ?? const {})
              else ...[
                Text(r['errore']?.toString() ?? 'Non caricato.', style: const TextStyle(color: Colors.orangeAccent, fontSize: 13)),
                if (r['rapporto'] is Map) _RapportoFile(r['rapporto'] as Map),
              ],
              const Divider(),
            ],
            const Text('I file caricati restano «da approvare»: aprili nell\'elenco per leggerli e approvarli.', style: TextStyle(fontSize: 12, color: Colors.white60)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      );
}

/// Una materia dell'esame: risposte giuste prima e dopo l'addestramento.
class Materia {
  final String nome;
  final int prima, dopo, totale;
  const Materia(this.nome, this.prima, this.dopo, this.totale);
}

/// L'ultimo addestramento letto dal registro del pod (righe di /api/surrexi/lotto-stato).
/// Le righe sono «AAAA-MM-GG hh:mm:ss testo» (ora del pod, UTC); quelle di AFFINITY iniziano con «[AFFINITY]».
class Valutazione {
  String esito = 'in corso', passo = 'preparazione';
  String? errore;
  DateTime? quando;
  (int, int)? prima, dopo;
  int? esempi;
  double? perdita, minuti;
  bool? salvato;
  final List<Materia> aree = [];

  static (int, int)? _voto(String t) {
    // «prima: 0 su 0 | quotidiano 56 su 64»: vale l'esame di uso comune se c'è, se no quello principale
    final q = RegExp(r'quotidiano (\d+) su (\d+)').firstMatch(t);
    if (q != null && int.parse(q[2]!) > 0) return (int.parse(q[1]!), int.parse(q[2]!));
    final m = RegExp(r'(\d+) su (\d+)').firstMatch(t);
    if (m != null && int.parse(m[2]!) > 0) return (int.parse(m[1]!), int.parse(m[2]!));
    return null;
  }

  static Valutazione? daRegistro(List<String> tutte, {required bool affinity}) {
    const eti = '[AFFINITY] ';
    final mie = <(DateTime?, String)>[];
    for (final r in tutte) {
      if (r.length < 20) continue;
      var t = r.substring(20);
      if (t.startsWith(eti) != affinity) continue;
      if (affinity) t = t.substring(eti.length);
      mie.add((DateTime.tryParse('${r.substring(0, 10)}T${r.substring(11, 19)}Z')?.toLocal(), t));
    }
    final inizio = mie.lastIndexWhere((x) => x.$2 == 'inizio' || x.$2.startsWith('inizio pezzo'));
    if (inizio < 0) return null;
    final v = Valutazione()..quando = mie[inizio].$1;
    for (final (_, t) in mie.sublist(inizio)) {
      RegExpMatch? m;
      if ((m = RegExp(r'totale (\d+)\)').firstMatch(t)) != null || (m = RegExp(r'^esempi: (\d+)').firstMatch(t)) != null) {
        v.esempi = int.parse(m![1]!);
        v.passo = 'esame prima dell\'addestramento';
      } else if (t.startsWith('prima:')) {
        v.prima = _voto(t);
        v.passo = 'addestramento';
      } else if (t.startsWith('parto') || t.startsWith('copia dell\'adattatore')) {
        v.passo = 'addestramento';
      } else if (t.startsWith('addestramento finito')) {
        v.perdita = double.tryParse(RegExp(r'perdita ([\d.]+)').firstMatch(t)?[1] ?? '');
        v.minuti = double.tryParse(RegExp(r'trascorsi ([\d.]+) min').firstMatch(t)?[1] ?? '');
        v.passo = 'esame dopo l\'addestramento';
      } else if (t.startsWith('dopo:')) {
        v.dopo = _voto(t);
      } else if (t.startsWith('aree: ')) {
        for (final a in t.substring(6).split(', ')) {
          final x = RegExp(r'^(.+) (\d+)->(\d+)/(\d+)$').firstMatch(a.trim());
          if (x != null) v.aree.add(Materia(x[1]!, int.parse(x[2]!), int.parse(x[3]!), int.parse(x[4]!)));
        }
      } else if (t == 'SOLO ESAME') {
        v.esito = 'esame';
      } else if (t.contains('TENUTA')) {
        final p = v.prima?.$1 ?? 0, d = v.dopo?.$1 ?? p;
        v.esito = d > p ? 'migliorata' : d == p ? 'stabile' : 'tenuta';
      } else if (t.contains('PEGGIORATA')) {
        v.esito = 'peggiorata';
      } else if (t.contains('adattatore nuovo salvato')) {
        v.salvato = true;
      } else if (t.contains('adattatore non salvato')) {
        v.salvato = false;
      } else if (t.contains('niente da fare')) {
        v.esito = 'niente';
      } else if (t.startsWith('ERRORE')) {
        v.esito = 'errore';
        v.errore = t.replaceFirst(RegExp(r'^ERRORE:?\s*'), '');
      }
    }
    // un lotto senza esame (affinity senza file) non va mostrato come valutazione
    if (v.esito == 'niente' && v.prima == null) return affinity ? null : v;
    return v;
  }
}

