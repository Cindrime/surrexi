import 'dart:async';
import 'dart:convert';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../tema.dart';
import 'personalita.dart';
import 'file_addestramento.dart';
import '../servizi/dispositivo.dart';
import 'indietro.dart';
import 'istanze_thunder.dart';
import '../servizi/senza_chiavi.dart';

/// Pannello admin dell'app Surrexi Lab: visibile solo a chi ha la chiave admin
/// in archivio (arriva da sola accedendo con Google col tuo account, vedi
/// schermate/account.dart). Diviso in schede (Pod, Addestramento, Sicurezza,
/// Utenti) invece di un unico elenco lunghissimo, perché con tutte le voci
/// aggiunte nel tempo uno scroll solo era diventato confusionario.
Future<void> apriAdmin(BuildContext context, Surrexi surrexi) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // sfondo trasparente: il tasto «Indietro» finirebbe fuori dal pannello (c'è già «Chiudi»), resta il gesto
      builder: (_) => pannelloConMessaggi(ConIndietro(tasto: false, child: _Admin(surrexi))),
    );

/// Il pannello è un foglio dal basso: senza un suo ScaffoldMessenger i messaggi
/// (SnackBar) comparivano dietro il foglio e non si vedevano, per esempio
/// l'errore dell'acquisto su Thunder. Toccando fuori dal pannello si chiude ancora.
Widget pannelloConMessaggi(Widget pannello) => ScaffoldMessenger(
      child: Builder(
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(children: [
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => Navigator.of(ctx).maybePop()),
            ),
            Align(alignment: Alignment.bottomCenter, child: pannello),
          ]),
        ),
      ),
    );

class _Admin extends StatefulWidget {
  final Surrexi surrexi;
  const _Admin(this.surrexi);
  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> with SingleTickerProviderStateMixin {
  static const _kTema = 'admin-tema-chiaro';
  final _http = http.Client();
  late final TabController _tab;
  Map<String, dynamic>? _dati;
  List<dynamic> _feedback = const [];
  List<dynamic> _daApprovare = const [];
  List<dynamic> _file = const [];
  String? _errore;
  bool _carico = true;
  bool _chiaro = false;
  final _cercaCtl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
    _chiaro = widget.surrexi.archivio.leggi(_kTema) == '1';
    _cercaCtl.addListener(() => setState(() => _query = _cercaCtl.text.trim().toLowerCase()));
    _carica();
    // Si aggiorna da solo ogni minuto mentre è aperto (stato, costi, spazio).
    _aggiorna = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_carico) _carica(silenzioso: true);
    });
  }

  Timer? _aggiorna;
  bool _riavviando = false;
  List<Map<String, dynamic>>? _podElenco;
  String? _podElencoErrore;
  // Elenco pod a tendina con filtri (2/12/2026): chiuso di base, si apre col tocco sul titolo.
  bool _podAperto = false;
  String _podOrdine = 'costo'; // 'costo' (dal più economico) o 'vram' (dalla più capiente)
  int _podVramMin = 0; // GB: 0 = tutte
  int _podCostoMax = 0; // centesimi di $/h: 0 = nessun limite
  Map<String, dynamic>? _saldo;
  Map<String, dynamic> _istanze = {};

  @override
  void dispose() {
    _aggiorna?.cancel();
    _http.close();
    _tab.dispose();
    _cercaCtl.dispose();
    super.dispose();
  }

  // Colori del contenuto del pannello (non dei dialoghi, che restano sempre
  // scuri): così chi preferisce leggere su sfondo chiaro può passare qui,
  // senza cambiare il tema di tutto il resto dell'app.
  Color get _cSfondo => _chiaro ? const Color(0xFFF5F0E6) : kCarta;
  Color get _cTesto => _chiaro ? const Color(0xFF2B2420) : Colors.white;
  Color get _cTesto70 => _chiaro ? const Color(0xFF4A4038) : Colors.white70;
  Color get _cTesto60 => _chiaro ? const Color(0xFF5B5248) : Colors.white60;
  Color get _cTesto38 => _chiaro ? const Color(0xFF9A9083) : Colors.white38;

  Future<void> _cambiaTema() async {
    setState(() => _chiaro = !_chiaro);
    await widget.surrexi.archivio.scrivi(_kTema, _chiaro ? '1' : '0');
  }

  Future<void> _carica({bool silenzioso = false}) async {
    if (!silenzioso) {
      setState(() {
        _carico = true;
        _errore = null;
      });
    }
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) {
      setState(() {
        _carico = false;
        _errore = 'Manca la chiave admin: accedi di nuovo con Google.';
      });
      return;
    }
    // 2/12/2026: il riepilogo può metterci molto mentre il pod si avvia o RunPod risponde piano.
    // Se non arriva, il pannello si apre lo stesso (pod, file, saldo si caricano a parte)
    // e in cima si vede il motivo vero, non un generico «connessione non riuscita».
    final base = widget.surrexi.modello.serverBase;
    String? problema;
    try {
      final r = await _http
          .get(Uri.parse('$base/api/surrexi/admin?k=${Uri.encodeComponent(chiave)}'),
              headers: {'x-surrexi-dispositivo': await Dispositivo.intestazione()})
          .timeout(const Duration(seconds: 60));
      final testo = utf8.decode(r.bodyBytes);
      Map<String, dynamic>? j;
      try {
        j = jsonDecode(testo) as Map<String, dynamic>;
      } catch (_) {}
      if (j == null) {
        problema = r.statusCode == 403
            ? 'Il server non accetta la chiave admin (403): esci e accedi di nuovo con Google.'
            : 'Il server ha risposto in modo strano (errore ${r.statusCode}): ${testo.length > 80 ? testo.substring(0, 80) : testo}';
      } else if (r.statusCode != 200 || j['errore'] != null) {
        problema = (j['errore'] as String?) ?? 'Errore ${r.statusCode}.';
      } else if (mounted) {
        setState(() => _dati = j);
      }
    } on TimeoutException {
      problema = 'Il riepilogo non è arrivato in 60 secondi (il pod si sta avviando o RunPod è lento): riprova con ↻ tra poco.';
    } catch (e) {
      problema = 'Connessione non riuscita (${senzaChiavi(e)}).';
    }
    if (!mounted) return;
    setState(() {
      _carico = false;
      _errore = problema;
      _dati ??= problema != null ? <String, dynamic>{} : null;
    });
    for (final passo in [() => _caricaFeedback(base, chiave), _caricaDaApprovare, _caricaFile, _caricaPod]) {
      try {
        await passo();
      } catch (_) {}
    }
  }

  /// Gli ultimi feedback ricevuti da Surrexi in chat (conferme e correzioni
  /// di chi le scrive, e scambi salvati per il suo addestramento): stesso
  /// flusso /api/fb/eventi usato anche dal gioco per i suoi enigmi, ma qui
  /// teniamo solo gli eventi di tipo "chat"/"conferma"/"correzione", cioè
  /// quelli che riguardano Surrexi stessa.
  /// Elenco dei pod dell'account RunPod (nome, stato, GPU, VRAM, RAM): i
  /// disponibili arrivano già per primi dal server.
  Future<void> _caricaPod() async {
    final j = await _getAdmin('/api/surrexi/pod-elenco');
    final saldo = await _getAdmin('/api/surrexi/pod-saldo');
    final istanze = await _getAdmin('/api/surrexi/istanze-stato');
    if (!mounted) return;
    _istanze = istanze;
    if (saldo.containsKey('saldo')) _saldo = saldo;
    final lista = (j['pods'] as List?)?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    setState(() {
      if (lista != null) {
        _podElenco = lista;
        _podElencoErrore = null;
      } else {
        _podElencoErrore = (j['errore'] as String?) ?? 'Non riesco a leggere i pod.';
      }
    });
  }

  Future<void> _caricaFeedback(String base, String chiave) async {
    try {
      final k = Uri.encodeComponent(chiave);
      final picco = await _http
          .get(Uri.parse('$base/api/fb/eventi?k=$k&da=999999999'))
          .timeout(const Duration(seconds: 15));
      final jPicco = jsonDecode(utf8.decode(picco.bodyBytes)) as Map<String, dynamic>;
      final totale = (jPicco['totale'] as num?)?.toInt() ?? 0;
      final da = totale > 500 ? totale - 500 : 0;
      final r = await _http
          .get(Uri.parse('$base/api/fb/eventi?k=$k&da=$da'))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final eventi = (j['eventi'] as List?) ?? const [];
      final soloSurrexi = eventi
          .whereType<Map>()
          .where((e) => const {'chat', 'conferma', 'correzione'}.contains(e['tipo']))
          .toList()
          .reversed
          .take(20)
          .toList();
      if (!mounted) return;
      setState(() => _feedback = soloSurrexi);
    } catch (_) {
      // Niente di grave: il resto del pannello resta comunque utilizzabile.
    }
  }

  /// Correzioni e conferme della chat in attesa di OK: diventano esempi di
  /// addestramento solo se le approvi (scheda Addestramento).
  Future<void> _caricaDaApprovare() async {
    final j = await _getAdmin('/api/surrexi/feedback-da-approvare');
    if (!mounted) return;
    setState(() => _daApprovare = (j['eventi'] as List?) ?? const []);
  }

  /// File e foto mandati a Surrexi (da tutti gli utenti), con il tasto Elimina.
  Future<void> _caricaFile() async {
    final j = await _getAdmin('/api/surrexi/file-elenco');
    if (!mounted) return;
    setState(() => _file = (j['file'] as List?) ?? const []);
  }

  Future<void> _eliminaFile(Map f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminare?'),
        content: Text('«${f['nome']}» sparisce dalla memoria di Surrexi. Non si può annullare.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Elimina')),
        ],
      ),
    );
    if (ok != true) return;
    if (await _postAdmin('/api/surrexi/file-elimina', {'id': f['id']})) await _caricaFile();
  }

  Widget _fileRiga(Map f) {
    final foto = f['tipo'] == 'foto';
    final chi = f['globale'] == true ? 'tuo (vale per tutti)' : 'di un utente (${(f['utente'] as String? ?? '').padRight(6).substring(0, 6)}…)';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(foto ? Icons.photo : Icons.description, color: kOro, size: 20),
      title: Text('${f['nome']}', style: const TextStyle(fontSize: 12)),
      subtitle: Text('$chi · ${_data(f['quando'])} · ${f['pezzi']} pezzi${foto ? '' : (f['studiato'] == true ? ' · studiato' : ' · da studiare')}',
          style: TextStyle(fontSize: 11, color: _cTesto.withOpacity(0.6))),
      trailing: IconButton(icon: const Icon(Icons.delete_outline, size: 20), tooltip: 'Elimina', onPressed: () => _eliminaFile(f)),
    );
  }

  Future<void> _valutaFeedback(Map e, String azione, {String? testo}) async {
    final ok = await _postAdmin('/api/surrexi/feedback-approva', {
      'id': e['id'],
      'azione': azione,
      if (testo != null) 'testo': testo,
    });
    if (ok) await _caricaDaApprovare();
  }

  Future<void> _modificaEApprova(Map e) async {
    final c = TextEditingController(text: (e['risposta_giusta'] as String?)?.isNotEmpty == true ? e['risposta_giusta'] as String : (e['risposta'] as String? ?? ''));
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Risposta giusta da insegnare'),
        content: TextField(controller: c, maxLines: 6, minLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Approva')),
        ],
      ),
    );
    if (t != null && t.isNotEmpty) await _valutaFeedback(e, 'approva', testo: t);
  }

  Widget _daApprovareRiga(Map e) {
    final conferma = e['tipo'] == 'conferma';
    final giusta = (e['risposta_giusta'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e['tipo'] == 'ricerca' ? 'Ricerca web 🔎' : (conferma ? 'Confermato 👍' : 'Corretto 👎'), style: const TextStyle(fontSize: 11, color: kOro)),
        Text('Domanda: ${e['domanda']}', style: const TextStyle(fontSize: 12)),
        Text('Surrexi ha risposto: ${e['risposta']}', style: const TextStyle(fontSize: 12)),
        if (giusta.isNotEmpty) Text('Risposta giusta: $giusta', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        for (final f in ((e['fonti'] as List?) ?? const []).whereType<Map>())
          Text('Fonte: ${f['titolo'] ?? ''}', style: TextStyle(fontSize: 11, color: _cTesto.withOpacity(0.6))),
        Row(children: [
          TextButton(onPressed: () => _valutaFeedback(e, 'approva'), child: const Text('Approva', style: TextStyle(fontSize: 12))),
          TextButton(onPressed: () => _modificaEApprova(e), child: const Text('Modifica', style: TextStyle(fontSize: 12))),
          TextButton(onPressed: () => _valutaFeedback(e, 'scarta'), child: const Text('Scarta', style: TextStyle(fontSize: 12))),
        ]),
      ]),
    );
  }

  /// POST generico verso una rotta admin (protetta dalla chiave), con il
  /// corpo JSON facoltativo. Ricarica il pannello se va a buon fine, mostra
  /// un avviso in basso se no. Usato per tutte le azioni del pannello che
  /// scrivono qualcosa (chiavi, manutenzione, riaddestramento forzato...).
  Future<bool> _postAdmin(String percorso, [Map<String, dynamic>? corpo]) async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return false;
    try {
      final base = widget.surrexi.modello.serverBase;
      final chi = Uri.encodeComponent(widget.surrexi.modello.nomeUtente);
      await _http
          .post(
            Uri.parse('$base$percorso?k=${Uri.encodeComponent(chiave)}&chi=$chi'),
            headers: const {'content-type': 'application/json'},
            body: corpo != null ? jsonEncode(corpo) : null,
          )
          .timeout(const Duration(seconds: 15));
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Operazione non riuscita: controlla la connessione.')),
      );
      return false;
    }
  }

  /// Chiamata GET generica verso una rotta admin (protetta dalla chiave),
  /// con parametri facoltativi. Usata per la scheda del singolo utente.
  Future<Map<String, dynamic>> _getAdmin(String percorso, [Map<String, String>? parametri]) async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return const {};
    try {
      final base = widget.surrexi.modello.serverBase;
      final u = Uri.parse('$base$percorso').replace(queryParameters: {
        'k': chiave,
        ...?parametri,
      });
      final r = await _http.get(u).timeout(const Duration(seconds: 15));
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  /// Aggiunge/modifica/rimuove una voce del registro chiavi API (RunPod,
  /// Cloudflare, Anthropic, Gemini...). È solo un promemoria di quando sono
  /// state create o ruotate: non genera davvero nuove chiavi, va fatto a
  /// mano dalla console del fornitore (RunPod non offre un'API per crearle).
  Future<void> _azioneChiave(Map<String, dynamic> corpo) async {
    if (await _postAdmin('/api/surrexi/chiavi', corpo)) await _carica();
  }

  /// "Avvia riaddestramento ora": accende l'interruttore che il pod legge e
  /// consuma da solo nel suo ciclo (ogni 10 minuti), saltando l'attesa delle
  /// 2 ore e la soglia minima di esempi — ma solo se c'è almeno un esempio
  /// in coda, altrimenti non succede nulla al prossimo giro del pod.
  Future<void> _forzaRiaddestramento() async {
    final ok = await _postAdmin('/api/surrexi/forza-riaddestramento');
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fatto: Surrexi se ne accorgerà entro 10 minuti, al prossimo giro del pod.')),
      );
    }
  }

  /// Imposta o toglie il messaggio di manutenzione: mentre è impostato, chi
  /// scrive a Surrexi in chat vede questo messaggio invece dell'errore
  /// secco, e il pod non viene svegliato automaticamente.
  Future<void> _salvaManutenzione(String messaggio) async {
    if (await _postAdmin('/api/surrexi/manutenzione', {'messaggio': messaggio})) await _carica();
  }

  Future<void> _dialogoManutenzione(String attuale) async {
    final testo = TextEditingController(text: attuale);
    final risultato = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Messaggio di manutenzione', style: TextStyle(color: kOro)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: testo,
            maxLines: 3,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Testo (vuoto = funzionamento normale)',
              hintText: 'Es: Surrexi sta facendo manutenzione, torna tra poco!',
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, testo.text.trim()), child: const Text('Salva')),
        ],
      ),
    );
    testo.dispose();
    if (risultato != null) await _salvaManutenzione(risultato);
  }

  Future<void> _dialogoChiave([Map? esistente]) async {
    final nome = TextEditingController(text: esistente?['nome'] as String? ?? '');
    final note = TextEditingController(text: esistente?['note'] as String? ?? '');
    DateTime? scadenza = esistente?['scadenza'] != null
        ? DateTime.fromMillisecondsSinceEpoch((esistente!['scadenza'] as num).toInt())
        : null;
    final risultato = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: kCarta,
          title: Text(esistente == null ? 'Nuova chiave' : 'Modifica chiave', style: const TextStyle(color: kOro)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nome,
              enabled: esistente == null,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Nome (es. RunPod, Anthropic...)'),
            ),
            TextField(
              controller: note,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Note (facoltative)'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  scadenza == null ? 'Nessuna scadenza impostata' : 'Scade: ${_data(scadenza!.millisecondsSinceEpoch)}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final scelta = await showDatePicker(
                    context: ctx,
                    initialDate: scadenza ?? DateTime.now(),
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2100),
                  );
                  if (scelta != null) setDialogState(() => scadenza = scelta);
                },
                child: const Text('Scegli data'),
              ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
          ],
        ),
      ),
    );
    final salva = risultato == true && nome.text.trim().isNotEmpty;
    final corpo = salva
        ? {
            'azione': 'aggiungi',
            if (esistente != null) 'id': esistente['id'],
            'nome': nome.text.trim(),
            if (scadenza != null) 'scadenza': scadenza!.millisecondsSinceEpoch,
            'note': note.text.trim(),
          }
        : null;
    nome.dispose();
    note.dispose();
    if (corpo != null) await _azioneChiave(corpo);
  }

  /// "Riavvia il pod" (restart, non reset: il disco resta com'è): riavvia la macchina senza spegnerla e riaccenderla a
  /// mano. Chiede conferma; se sul pod è in corso un addestramento il server
  /// rifiuta e l'app chiede una seconda conferma prima di forzare.
  Future<void> _riavviaPod({bool forza = false}) async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return;
    final conferma = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: Text(forza ? 'Riavviare comunque?' : 'Riavviare il pod?', style: const TextStyle(color: kOro)),
        content: Text(
          forza
              ? 'È in corso un addestramento: riavviando adesso si interrompe a metà e va rifatto.'
              : 'Il pod si riavvia senza spegnersi: Surrexi resta offline per qualche minuto. '
                  'Se in quel momento sta addestrando, l\'addestramento si interrompe. '
                  'È un riavvio, non un reset: il disco del pod (/workspace) resta com\'è, '
                  'e adattatori e file dell\'app sono comunque al sicuro sul server.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(forza ? 'Riavvia comunque' : 'Riavvia', style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (conferma != true || !mounted) return;
    setState(() => _riavviando = true);
    String messaggio;
    var daForzare = false;
    try {
      final base = widget.surrexi.modello.serverBase;
      final chi = Uri.encodeComponent(widget.surrexi.modello.nomeUtente);
      final r = await _http
          .post(Uri.parse('$base/api/surrexi/pod-riavvia?k=${Uri.encodeComponent(chiave)}&chi=$chi${forza ? '&forza=1' : ''}'))
          .timeout(const Duration(seconds: 20));
      Map<String, dynamic> j;
      try {
        j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        j = {'errore': 'Il server risponde con errore ${r.statusCode}.'};
      }
      if (r.statusCode == 200 && j['ok'] == true) {
        messaggio = 'Riavvio in corso: Surrexi torna tra qualche minuto.';
      } else {
        daForzare = j['addestramento'] == true;
        messaggio = (j['errore'] as String?) ?? 'Non riuscito (errore ${r.statusCode}).';
      }
    } catch (_) {
      messaggio = 'Server non raggiungibile.';
    }
    if (!mounted) return;
    setState(() => _riavviando = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messaggio)));
    if (daForzare) {
      await _riavviaPod(forza: true);
      return;
    }
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) _carica(silenzioso: true);
    });
  }

  /// Assegna un piano (Gratis/Plus/Pro) a un account, per nome o email, per
  /// N giorni (0 = senza scadenza). Finché i pagamenti non sono nell'app, è
  /// così che si attiva un abbonamento.
  Future<void> _assegnaPiano() async {
    final chi = TextEditingController();
    final giorni = TextEditingController(text: '30');
    var piano = 'plus';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, aggiorna) => AlertDialog(
          backgroundColor: kCarta,
          title: const Text('Assegna un piano', style: TextStyle(color: kOro)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: chi, decoration: const InputDecoration(labelText: 'Nome o email dell\'account')),
            const SizedBox(height: 8),
            DropdownButton<String>(
              value: piano,
              isExpanded: true,
              dropdownColor: kBarra,
              items: const [
                DropdownMenuItem(value: 'gratis', child: Text('Gratis (toglie l\'abbonamento)')),
                DropdownMenuItem(value: 'plus', child: Text('Plus · 4,99 €/mese')),
                DropdownMenuItem(value: 'pro', child: Text('Pro · 11,99 €/mese')),
              ],
              onChanged: (v) => aggiorna(() => piano = v ?? piano),
            ),
            TextField(
              controller: giorni,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Giorni (0 = senza scadenza)'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Assegna')),
          ],
        ),
      ),
    );
    final corpo = {'chi': chi.text.trim(), 'piano': piano, 'giorni': int.tryParse(giorni.text.trim()) ?? 0};
    chi.dispose();
    giorni.dispose();
    if (ok != true || !mounted) return;
    String esito;
    try {
      final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
      final r = await _http
          .post(
            Uri.parse('${widget.surrexi.modello.serverBase}/api/surrexi/piano-imposta?k=${Uri.encodeComponent(chiave)}&chi=${Uri.encodeComponent(widget.surrexi.modello.nomeUtente)}'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode(corpo),
          )
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      esito = j['ok'] == true ? 'Fatto: ${j['nome']} ora ha il piano ${j['piano']}.' : (j['errore'] as String?) ?? 'Errore ${r.statusCode}.';
    } catch (_) {
      esito = 'Non riuscito: controlla la connessione.';
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(esito)));
  }

  Future<void> _vediAbbonati() async {
    final j = await _getAdmin('/api/surrexi/piani-elenco');
    final lista = ((j['abbonati'] as List?) ?? const []).whereType<Map>().toList();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: Text('Abbonati (${lista.length})', style: const TextStyle(color: kOro)),
        content: lista.isEmpty
            ? const Text('Nessun abbonamento attivo.', style: TextStyle(color: Colors.white70))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final a in lista)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      '${a['nome']} · ${a['piano']}${a['scade'] is num ? ' · fino al ${_data(a['scade'])}' : ' · senza scadenza'}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
              ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi'))],
      ),
    );
  }

  /// "Revoca remota della chiave admin": blocca il pannello admin e
  /// l'accensione/spegnimento del pod (su questo e ogni altro telefono)
  /// finché non si accede di nuovo con Google — utile se il telefono con la
  /// chiave si perde o viene rubato. Non cambia la chiave vera e propria
  /// (resta la stessa usata anche da altre parti del sito), quindi non
  /// blocca tutto: solo le azioni esclusive di questo pannello.
  Future<void> _revocaChiave() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Revocare la chiave admin?', style: TextStyle(color: kOro)),
        content: const Text(
          'Il pannello admin (su questo e ogni altro telefono) e l\'accensione/spegnimento manuale del pod '
          'smetteranno di funzionare finché non accedi di nuovo con Google. Utile se hai perso il telefono '
          'o te l\'hanno rubato.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Revoca', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (conferma != true) return;
    final ok = await _postAdmin('/api/surrexi/revoca-chiave');
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chiave revocata: accedi di nuovo con Google per riattivarla.')),
      );
      Navigator.pop(context);
    }
  }

  /// Messaggio broadcast agli utenti (idea "messaggio broadcast agli
  /// utenti"): manda una notifica push a tutti i telefoni registrati.
  Future<void> _dialogoBroadcast() async {
    final titolo = TextEditingController(text: 'Surrexi');
    final messaggio = TextEditingController();
    final risultato = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Messaggio a tutti', style: TextStyle(color: kOro)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: titolo,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(labelText: 'Titolo'),
          ),
          TextField(
            controller: messaggio,
            maxLines: 3,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(labelText: 'Messaggio', hintText: 'Es: Surrexi ha imparato qualcosa di nuovo!'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Invia')),
        ],
      ),
    );
    if (risultato != true || messaggio.text.trim().isEmpty) return;
    final ok = await _postAdmin('/api/surrexi/broadcast', {'titolo': titolo.text.trim(), 'messaggio': messaggio.text.trim()});
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Messaggio mandato a chi ha le notifiche attive.')));
    }
  }

  /// Crea un sondaggio rapido (idea "sondaggio rapido agli utenti"): una
  /// domanda e 2-5 opzioni, con i risultati visibili qui nel pannello.
  Future<void> _dialogoNuovoSondaggio() async {
    final domanda = TextEditingController();
    final opzioni = List.generate(2, (_) => TextEditingController());
    final risultato = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: kCarta,
          title: const Text('Nuovo sondaggio', style: TextStyle(color: kOro)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: domanda,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(labelText: 'Domanda'),
              ),
              for (int i = 0; i < opzioni.length; i++)
                TextField(
                  controller: opzioni[i],
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(labelText: 'Opzione ${i + 1}'),
                ),
              if (opzioni.length < 5)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setDialogState(() => opzioni.add(TextEditingController())),
                    child: const Text('+ aggiungi opzione'),
                  ),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Pubblica')),
          ],
        ),
      ),
    );
    if (risultato != true) return;
    final elenco = opzioni.map((c) => c.text.trim()).where((s) => s.isNotEmpty).toList();
    if (domanda.text.trim().isEmpty || elenco.length < 2) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Serve una domanda e almeno 2 opzioni.')));
      return;
    }
    if (await _postAdmin('/api/surrexi/sondaggio', {'domanda': domanda.text.trim(), 'opzioni': elenco})) await _carica();
  }

  Future<void> _chiudiSondaggio() async {
    if (await _postAdmin('/api/surrexi/sondaggio', {'azione': 'chiudi'})) await _carica();
  }

  /// Scheda del singolo utente: quante volte ha scritto a Surrexi e quante
  /// conferme/correzioni ha mandato. Funziona solo per chi ha scritto dopo
  /// che l'app ha iniziato a marcare gli eventi col nome di chi è loggato:
  /// i feedback più vecchi restano anonimi anche se l'account esiste.
  Future<void> _apriSchedaUtente(Map a) async {
    final nome = (a['nome'] as String?) ?? '';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: Text(nome.isEmpty ? 'Utente' : nome, style: const TextStyle(color: kOro)),
        content: SizedBox(
          width: 280,
          child: FutureBuilder<Map<String, dynamic>>(
            future: _getAdmin('/api/surrexi/utente-dettaglio', {'nome': nome}),
            builder: (ctx, snap) {
              if (!snap.hasData) {
                return const SizedBox(height: 70, child: Center(child: CircularProgressIndicator()));
              }
              final v = snap.data!;
              final scambi = (v['scambi'] as num?)?.toInt() ?? 0;
              final conferme = (v['conferme'] as num?)?.toInt() ?? 0;
              final correzioni = (v['correzioni'] as num?)?.toInt() ?? 0;
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                _riga('Iscritto il', _data(a['creato'])),
                _riga('Scambi in chat', '$scambi'),
                _riga('Conferme', '$conferme'),
                _riga('Correzioni', '$correzioni'),
                _riga('Ultimo scambio', v['ultimo'] != null ? _data(v['ultimo']) : '—'),
                if (scambi == 0 && conferme == 0 && correzioni == 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Nessun feedback tracciato per questo nome: funziona solo da quando l\'app marca gli '
                      'eventi con chi ha fatto l\'accesso.',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ),
              ]);
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi'))],
      ),
    );
  }

  /// Mostra la conversazione intera attorno a un feedback (idea "replay
  /// conversazione intera"): gli scambi precedenti salvati insieme a questo,
  /// più la domanda/risposta del feedback stesso in fondo. Funziona solo per
  /// i feedback mandati da quando l'app registra la cronologia: quelli più
  /// vecchi restano isolati (niente pulsante, vedi _feedbackRiga).
  void _dialogoCronologia(Map e) {
    final cronologia = (e['cronologia'] as List?) ?? const [];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Conversazione', style: TextStyle(color: kOro)),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final t in cronologia.whereType<Map>())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '${t['io'] == true ? "Tu" : "Surrexi"}: ${t['testo']}',
                    style: TextStyle(color: t['io'] == true ? Colors.white70 : Colors.lightBlueAccent, fontSize: 13),
                  ),
                ),
              const Divider(color: Colors.white24),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('Tu: ${e['domanda'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('Surrexi: ${e['risposta'] ?? ''}', style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 13)),
              ),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Chiudi'))],
      ),
    );
  }

  /// Etichetta un feedback con un tag libero (idea "tag/categoria sui
  /// feedback"), per capire col tempo dove Surrexi sbaglia di più.
  Future<void> _dialogoTagFeedback(Map e) async {
    final id = e['id'];
    if (id == null) return;
    final testo = TextEditingController(text: (e['tag'] as String?) ?? '');
    final risultato = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Tag del feedback', style: TextStyle(color: kOro)),
        content: TextField(
          controller: testo,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'Tag (es: "saluti", "orari", "umore")', hintText: 'Vuoto = nessun tag'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, testo.text.trim()), child: const Text('Salva')),
        ],
      ),
    );
    testo.dispose();
    if (risultato == null) return;
    if (await _postAdmin('/api/surrexi/feedback-tag', {'id': id, 'tag': risultato})) {
      final base = widget.surrexi.modello.serverBase;
      final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
      await _caricaFeedback(base, chiave);
    }
  }

  /// Apre nel browser esterno il link di export di tutti i feedback come
  /// JSONL (idea "export dei dati di training"): deve passare dal browser,
  /// non da una chiamata dentro l'app, per attivare il download del telefono.
  Future<void> _esportaTraining() async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return;
    final base = widget.surrexi.modello.serverBase;
    final u = Uri.parse('$base/api/surrexi/export-training?k=${Uri.encodeComponent(chiave)}');
    final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Non riesco ad aprire il browser per il download.')),
      );
    }
  }

  /// Copia un riepilogo testuale del pannello negli appunti, per incollarlo
  /// rapidamente in chat quando serve aiuto su un problema.
  Future<void> _copiaTutto() async {
    final d = _dati;
    if (d == null) return;
    final addestramento = d['addestramento'] as Map<String, dynamic>?;
    final pod = d['pod'] as Map<String, dynamic>?;
    final macchina = d['macchina'] as Map<String, dynamic>?;
    final sicurezza = d['sicurezza'] as Map<String, dynamic>?;
    final costi = d['costi'] as Map<String, dynamic>?;
    final account = (d['account'] as List?) ?? const [];
    final testo = StringBuffer()
      ..writeln('Pannello admin Surrexi — ${_data(DateTime.now().millisecondsSinceEpoch)}')
      ..writeln('Pod: ${macchina?['stato'] ?? '—'} · ultimo uso in chat: ${_data(pod?['ultimoUsoChat'])}')
      ..writeln(
          'Addestramento: ${addestramento?['riaddestramenti'] ?? 0} riaddestramenti (ultimo ${_data(addestramento?['riaddestramentoData'])}), ${addestramento?['correzioniNonIncorporate'] ?? 0} correzioni non ancora incorporate')
      ..writeln('Sicurezza: ${sicurezza?['nomeRedattoTotale'] ?? 0} redazioni del nome del creatore')
      ..writeln('Costi: \$${((costi?['costoMeseCorrente'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)} questo mese, proiezione \$${((costi?['proiezioneFineMese'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}')
      ..writeln('Account registrati: ${account.length}');
    await Clipboard.setData(ClipboardData(text: testo.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Riepilogo copiato negli appunti.')));
  }

  Widget _chiaveRiga(Map c) {
    final scadenzaMs = c['scadenza'] as num?;
    final ora = DateTime.now().millisecondsSinceEpoch;
    final scaduta = scadenzaMs != null && scadenzaMs.toInt() < ora;
    final inScadenza = scadenzaMs != null && !scaduta && scadenzaMs.toInt() - ora < 14 * 24 * 60 * 60 * 1000;
    final colore = scaduta ? Colors.redAccent : (inScadenza ? Colors.orangeAccent : _cTesto70);
    final note = (c['note'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              (c['nome'] as String?) ?? '—',
              style: TextStyle(color: _cTesto, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, size: 18, color: _cTesto38),
            color: kCarta,
            onSelected: (v) {
              if (v == 'ruotata') _azioneChiave({'azione': 'ruotata', 'id': c['id']});
              if (v == 'modifica') _dialogoChiave(c);
              if (v == 'togli') _azioneChiave({'azione': 'togli', 'id': c['id']});
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'ruotata', child: Text('Segna come ruotata oggi')),
              PopupMenuItem(value: 'modifica', child: Text('Modifica')),
              PopupMenuItem(value: 'togli', child: Text('Rimuovi')),
            ],
          ),
        ]),
        Text(
          'Creata: ${_data(c['creata'])}${scadenzaMs != null ? ' · Scade: ${_data(scadenzaMs)}' : ''}',
          style: TextStyle(color: colore, fontSize: 12),
        ),
        if (note.isNotEmpty) Text(note, style: TextStyle(color: _cTesto38, fontSize: 12)),
      ]),
    );
  }

  Widget _storicoRiga(Map s) {
    final accensione = s['tipo'] == 'accensione';
    final riavvio = s['tipo'] == 'riavvio';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Icon(riavvio ? Icons.restart_alt : (accensione ? Icons.power_settings_new : Icons.power_off),
            size: 14, color: riavvio ? kOro : (accensione ? Colors.greenAccent : _cTesto38)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${riavvio ? "Riavvio" : (accensione ? "Accensione" : "Spegnimento")} · ${(s['motivo'] as String?) ?? ""}',
            style: TextStyle(color: _cTesto70, fontSize: 12),
          ),
        ),
        Text(_data(s['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
      ]),
    );
  }

  Widget _domandaRiga(Map q) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text((q['domanda'] as String?) ?? '', style: TextStyle(color: _cTesto70, fontSize: 12))),
          Text('×${q['volte'] ?? 0}', style: TextStyle(color: _cTesto38, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _accessoRiga(Map a) {
    // dal 1/12/2026 il server registra anche luogo, rete e indirizzo IP
    final dettagli = [
      if ((a['luogo'] as String?)?.isNotEmpty ?? false) a['luogo'] as String,
      if ((a['rete'] as String?)?.isNotEmpty ?? false) a['rete'] as String,
      if ((a['ip'] as String?)?.isNotEmpty ?? false) 'IP ${a['ip']}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.login, size: 13, color: _cTesto38)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((a['dispositivo'] as String?) ?? '?', style: TextStyle(color: _cTesto70, fontSize: 12)),
            if (dettagli.isNotEmpty) SelectableText(dettagli, style: TextStyle(color: _cTesto38, fontSize: 11)),
          ]),
        ),
        Text(_data(a['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
      ]),
    );
  }

  /// Registro di chi ha fatto cosa nel pannello (idea "registro di chi fa
  /// cosa"): utile soprattutto se in futuro ci sarà più di un admin.
  Widget _azioneRiga(Map a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Icon(Icons.bolt, size: 13, color: _cTesto38),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${(a['azione'] as String?) ?? '?'}${(a['chi'] as String?)?.isNotEmpty == true ? ' · ${a['chi']}' : ''}',
              style: TextStyle(color: _cTesto70, fontSize: 12),
            ),
          ),
          Text(_data(a['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
        ]),
      );

  /// Quante nuove registrazioni (password + Google insieme) ci sono state
  /// per ciascuno degli ultimi 7 giorni, solo contando le date che gli
  /// account hanno davvero.
  List<MapEntry<DateTime, int>> _registrazioniPerGiorno(List account) {
    final oggi = DateTime.now();
    final giorni = List.generate(7, (i) => DateTime(oggi.year, oggi.month, oggi.day).subtract(Duration(days: 6 - i)));
    final conteggi = {for (final g in giorni) g: 0};
    for (final a in account.whereType<Map>()) {
      final creato = a['creato'] as num?;
      if (creato == null) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(creato.toInt());
      final giorno = DateTime(d.year, d.month, d.day);
      if (conteggi.containsKey(giorno)) conteggi[giorno] = conteggi[giorno]! + 1;
    }
    return conteggi.entries.toList();
  }

  Widget _registrazioniGrafico(List account) {
    const giorni = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
    return Row(children: [
      for (final e in _registrazioniPerGiorno(account))
        Expanded(
          child: Column(children: [
            Text('${e.value}', style: TextStyle(color: _cTesto, fontSize: 13, fontWeight: FontWeight.w700)),
            Text(giorni[e.key.weekday - 1], style: TextStyle(color: _cTesto38, fontSize: 10)),
          ]),
        ),
    ]);
  }

  /// Grafico a barre di scambi e correzioni negli ultimi 14 giorni
  /// (idea "andamento nel tempo"): due barrette sottili per ogni giorno,
  /// scalate sul valore più alto della finestra.
  Widget _andamentoGrafico(List andamento) {
    if (andamento.isEmpty) return const SizedBox.shrink();
    const colScambi = Colors.lightBlueAccent, colCorrezioni = Colors.orangeAccent;
    var massimo = 1;
    for (final g in andamento.whereType<Map>()) {
      for (final campo in const ['scambi', 'correzioni']) {
        final v = (g[campo] as num?)?.toInt() ?? 0;
        if (v > massimo) massimo = v;
      }
    }
    return Column(children: [
      SizedBox(
        height: 54,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final g in andamento.whereType<Map>())
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                _barraAndamento((g['scambi'] as num?)?.toInt() ?? 0, massimo, colScambi),
                const SizedBox(width: 1),
                _barraAndamento((g['correzioni'] as num?)?.toInt() ?? 0, massimo, colCorrezioni),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 14, children: [
        _legendaAndamento('Scambi', colScambi),
        _legendaAndamento('Correzioni', colCorrezioni),
      ]),
    ]);
  }

  Widget _barraAndamento(int valore, int massimo, Color colore) => Container(
        width: 4,
        height: massimo > 0 ? 46 * (valore / massimo).clamp(0.04, 1.0) : 2,
        decoration: BoxDecoration(
          color: valore > 0 ? colore : colore.withOpacity(0.15),
          borderRadius: BorderRadius.circular(2),
        ),
      );

  Widget _legendaAndamento(String etichetta, Color colore) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: colore, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(etichetta, style: TextStyle(color: _cTesto60, fontSize: 11)),
      ]);

  String _data(Object? v) {
    if (v == null) return '—';
    try {
      final d = v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : DateTime.parse(v as String);
      final gg = d.day.toString().padLeft(2, '0'), mm = d.month.toString().padLeft(2, '0');
      return '$gg/$mm/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '—';
    }
  }

  String _durata(double ore) {
    if (ore >= 48) return 'circa ${(ore / 24).toStringAsFixed(0)} giorni (${ore.toStringAsFixed(0)} h)';
    if (ore >= 1) return 'circa ${ore.toStringAsFixed(1)} ore';
    return 'meno di un\'ora (${(ore * 60).toStringAsFixed(0)} min)';
  }

  Widget _titolo(String t, {Widget? extra}) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Row(children: [
          Expanded(child: Text(t, style: const TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15))),
          if (extra != null) extra,
        ]),
      );

  /// Pallino colorato per lo stato del pod in tempo reale: verde acceso,
  /// arancione in avvio/riavvio, grigio spento, rosso se sconosciuto/irraggiungibile.
  Color _coloreStato(String? stato) {
    if (stato == 'RUNNING') return Colors.greenAccent;
    if (const {'RESTARTING', 'PENDING', 'CREATED'}.contains(stato)) return Colors.orangeAccent;
    if (const {'EXITED', 'TERMINATED', 'STOPPED'}.contains(stato)) return _cTesto38;
    return Colors.redAccent;
  }

  Widget _pallino(Color c) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      );

  Widget _feedbackRiga(Map e) {
    final tipo = e['tipo'] as String? ?? '';
    final domanda = (e['domanda'] as String?) ?? '';
    final risposta = (e['risposta'] as String?) ?? '';
    final giusta = e['risposta_giusta'] as String?;
    final tag = (e['tag'] as String?) ?? '';
    final latenzaMs = (e['latenzaMs'] as num?)?.toInt();
    final cronologia = (e['cronologia'] as List?) ?? const [];
    final etichetta = const {
          'chat': 'Scambio in chat',
          'conferma': 'Confermato 👍',
          'correzione': 'Corretto 👎',
        }[tipo] ??
        tipo;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(etichetta, style: const TextStyle(color: kOro, fontSize: 12, fontWeight: FontWeight.w700))),
          if (latenzaMs != null) Text('${(latenzaMs / 1000).toStringAsFixed(1)}s · ', style: TextStyle(color: _cTesto38, fontSize: 11)),
          Text(_data(e['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
        ]),
        if (domanda.isNotEmpty) Text('D: $domanda', style: TextStyle(color: _cTesto70, fontSize: 12)),
        if (risposta.isNotEmpty) Text('R: $risposta', style: TextStyle(color: _cTesto70, fontSize: 12)),
        if (giusta != null && giusta.isNotEmpty)
          Text('Corretta: $giusta', style: const TextStyle(color: Colors.greenAccent, fontSize: 12)),
        if (cronologia.isNotEmpty)
          GestureDetector(
            onTap: () => _dialogoCronologia(e),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Vedi conversazione intera (${cronologia.length} scambi prima)', style: TextStyle(color: _cTesto38, fontSize: 11)),
            ),
          ),
        GestureDetector(
          onTap: () => _dialogoTagFeedback(e),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: tag.isEmpty
                ? Text('+ aggiungi tag', style: TextStyle(color: _cTesto38, fontSize: 11))
                : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: kOro.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(tag, style: const TextStyle(color: kOro, fontSize: 11)),
                  ),
          ),
        ),
      ]),
    );
  }

  Widget _riga(String etichetta, String valore) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(etichetta, style: TextStyle(color: _cTesto60, fontSize: 13))),
          Text(valore, style: TextStyle(color: _cTesto, fontSize: 13, fontWeight: FontWeight.w600)),
        ]),
      );

  String _gb(num? v) => v == null ? '—' : '${v % 1 == 0 ? v.toInt() : v.toStringAsFixed(1)} GB';

  /// Una riga della lista «I tuoi pod»: pallino verde se acceso, rosso se
  /// spento; GPU, VRAM e RAM sotto il nome.
  /// Tocca un pod per sceglierlo: da quel momento Surrexi usa lui (le prossime accensioni partono da lui).
  /// POST admin che restituisce anche la risposta del server (stato e JSON).
  Future<(int, Map<String, dynamic>)> _postAdminJson(String percorso, Map<String, dynamic> corpo) async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return (0, <String, dynamic>{'errore': 'Manca la chiave admin.'});
    try {
      final base = widget.surrexi.modello.serverBase;
      final r = await _http
          .post(Uri.parse('$base$percorso?k=${Uri.encodeComponent(chiave)}'),
              headers: const {'content-type': 'application/json'}, body: jsonEncode(corpo))
          .timeout(const Duration(seconds: 40));
      try {
        return (r.statusCode, jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
      } catch (_) {
        return (r.statusCode, <String, dynamic>{'errore': 'Il server risponde con errore ${r.statusCode}.'});
      }
    } catch (_) {
      return (0, <String, dynamic>{'errore': 'Server non raggiungibile.'});
    }
  }

  void _avviso(String testo) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
  }

  /// Perché non si può comprare ora un pod (null = si può).
  String? _bloccoAcquisto(List<dynamic>? elenco) {
    if (elenco == null) return _podElencoErrore ?? 'Sto leggendo i pod da RunPod…';
    if (_istanze['archivioDisponibile'] != true) return 'Archivio Hugging Face non disponibile sul server: acquisti sospesi per proteggere i file.';
    if (_istanze['cancellazione'] != null) return 'Eliminazione di una macchina in corso (fase: ${(_istanze['cancellazione'] as Map)['fase']}).';
    if (_istanze['preparazione'] != null) return 'La macchina ${_istanze['preparazione']} risulta ancora in preparazione.';
    if (_istanze['ordineInCorso'] == true) return "C'è un ordine d'acquisto rimasto in corso.";
    return null;
  }

  /// Toglie il segno «in corso» rimasto appeso: non chiude né cancella macchine.
  Future<void> _sbloccaAcquisto() async {
    final ordine = _istanze['ordineInCorso'] == true;
    final id = _istanze['preparazione'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Sbloccare l'acquisto?", style: TextStyle(color: kOro)),
        content: Text(ordine
            ? "L'ordine rimasto in corso viene dimenticato. Se su RunPod o Thunder è nato davvero un pod, lo vedrai nell'elenco e potrai eliminarlo."
            : "La macchina $id non viene più attesa come nuova macchina. Non viene chiusa né cancellata: resta nell'elenco."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sblocca', style: TextStyle(color: kOro))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final (stato, r) = await _postAdminJson('/api/surrexi/istanze-sblocca', ordine ? {'cosa': 'ordine'} : {'cosa': 'preparazione', 'id': id});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(stato == 200 ? 'Sbloccato.' : '${r['errore'] ?? 'Non riuscito ($stato).'}')));
    await _caricaPod();
  }

  /// Comprare un pod nuovo (2/12/2026): sceglie la GPU tra quelle libere ora su RunPod.
  /// Il nuovo pod copia le impostazioni di quello in uso (immagine, porte, variabili)
  /// e parte con l'avvio automatico di Surrexi.
  Future<void> _compraPod() async {
    final elenco = _podElenco ?? const <Map<String, dynamic>>[];
    final modello = elenco.firstWhere((p) => p['inUso'] == true, orElse: () => elenco.isNotEmpty ? elenco.first : const <String, dynamic>{});
    // Prima si sceglie cosa caricare, poi la GPU.
    final modelli = await scegliModelli(context);
    if (modelli == null || !mounted) return;
    final j = await _getAdmin('/api/surrexi/pod-offerte');
    final gpu = (j['gpu'] as List?)?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (!mounted) return;
    if (gpu == null) {
      _avviso((j['errore'] as String?) ?? 'Non riesco a leggere le GPU disponibili.');
      return;
    }
    if (gpu.isEmpty) {
      _avviso('In questo momento RunPod non ha GPU libere adatte.');
      return;
    }
    final scelta = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: kCarta,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, aggiornaFoglio) {
        void aggiorna(VoidCallback f) {
          aggiornaFoglio(f);
          if (mounted) setState(() {});
        }
        final visibili = _filtraPod(gpu, costo: 'prezzoOra');
        return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
            const Text('Compra un pod nuovo', style: TextStyle(color: kOro, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(modello['id'] == null ? 'Immagine PyTorch di Surrexi. Prezzi GPU per ora.' : 'Copia le impostazioni di «${modello['nome']}». Prezzi GPU per ora.',
                style: const TextStyle(color: Colors.white60, fontSize: 12)),
            const SizedBox(height: 8),
            _barraFiltriPod(aggiorna),
            const SizedBox(height: 6),
            if (visibili.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Nessuna GPU con questi filtri.', style: TextStyle(color: Colors.white60, fontSize: 13)),
              ),
            for (final g in visibili)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${g['nome']} · ${g['vramGb'] ?? '?'} GB', style: const TextStyle(color: Colors.white, fontSize: 14)),
                subtitle: Text('${g['adatta']}${g['disponibilita'] != null ? ' · disponibilità ${g['disponibilita']}' : ''}',
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
                trailing: Text(g['prezzoOra'] != null ? '\$${(g['prezzoOra'] as num).toStringAsFixed(2)}/h' : '—',
                    style: const TextStyle(color: kOro, fontSize: 14, fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(ctx, g),
              ),
          ]),
        ),
      );
      }),
    );
    if (scelta == null || !mounted) return;
    final prezzo = scelta['prezzoOra'] != null ? '\$${(scelta['prezzoOra'] as num).toStringAsFixed(2)} all\'ora' : 'la tariffa di RunPod';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Comprare questo pod?', style: TextStyle(color: kOro)),
        content: Text(
          '${scelta['nome']} (${scelta['vramGb'] ?? '?'} GB).\n\n'
          'Parte acceso e costa $prezzo da subito, finché non lo spegni. '
          'Ripristina i file dall’ultimo backup su Hugging Face e carica ${nomeModelli(modelli)}. '
          'La chat passa qui quando è pronta. Il vecchio pod può continuare a costare.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Compra', style: TextStyle(color: kOro))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _avviso('Chiedo il pod a RunPod…');
    final (stato, r) = await _postAdminJson('/api/surrexi/pod-crea', {'gpu': scelta['id'], 'copiaDa': modello['id'], 'modelli': modelli});
    if (stato == 200 && r['ok'] == true) {
      _avviso('Pod «${(r['pod'] as Map?)?['nome'] ?? ''}» creato. ${r['nota'] ?? ''}');
    } else {
      _avviso((r['errore'] as String?) ?? 'Non riuscito (errore $stato).');
    }
    await _caricaPod();
  }

  /// Eliminare un pod (2/12/2026): solo spento e non in uso; va scritto il nome per conferma,
  /// perché insieme al pod sparisce il suo disco.
  Future<void> _eliminaPod(Map<String, dynamic> p) async {
    final nome = '${p['nome']}';
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, aggiorna) => AlertDialog(
          backgroundColor: kCarta,
          title: const Text('Eliminare il pod?', style: TextStyle(color: Colors.redAccent)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Le chat su «$nome» si fermeranno. Il server salverà e verificherà i file su Hugging Face prima di eliminare il pod '
              '(se è spento, accendilo prima). La GPU resta a pagamento fino alla cancellazione. Scrivi il nome per confermare.',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            // 2/12/2026: i nomi sono lunghi; si copia con un tocco e si incolla nel campo
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: SelectableText(nome, style: const TextStyle(color: kOro, fontSize: 13, fontWeight: FontWeight.w600))),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: nome));
                  if (ctx.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nome copiato'), duration: Duration(seconds: 1)));
                },
                icon: const Icon(Icons.copy, size: 16, color: kOro),
                label: const Text('Copia nome', style: TextStyle(color: kOro, fontSize: 12)),
              ),
            ]),
            TextField(
              controller: ctl,
              autofocus: true,
              onChanged: (_) => aggiorna(() {}),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'nome del pod',
                suffixIcon: IconButton(
                  tooltip: 'Incolla',
                  icon: const Icon(Icons.content_paste, size: 18),
                  onPressed: () async {
                    final d = await Clipboard.getData(Clipboard.kTextPlain);
                    ctl.text = (d?.text ?? '').trim();
                    aggiorna(() {});
                  },
                ),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(
              onPressed: ctl.text.trim() == nome ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Elimina', style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    var (stato, r) = await _postAdminJson('/api/surrexi/pod-elimina', {'id': p['id'], 'conferma': ctl.text.trim()});
    if (stato == 409 && r['senzaBackup'] == true && mounted) {
      // Pod mai registrato nel backup (creato prima): si elimina solo con una seconda conferma.
      final ancora = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kCarta,
          title: const Text('Eliminare senza backup?', style: TextStyle(color: Colors.redAccent)),
          content: Text('«$nome» non ha un backup su Hugging Face. I file del suo disco andranno persi definitivamente.',
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Elimina senza backup', style: TextStyle(color: Colors.redAccent))),
          ],
        ),
      );
      if (ancora != true || !mounted) return;
      (stato, r) = await _postAdminJson('/api/surrexi/pod-elimina', {'id': p['id'], 'conferma': ctl.text.trim(), 'senzaBackup': true});
    }
    _avviso(r['ok'] == true
        ? (r['annullata'] == true ? 'Preparazione annullata: pod «$nome» chiuso.'
            : r['senzaBackup'] == true ? 'Pod «$nome» eliminato.' : 'Backup finale di «$nome» su Hugging Face richiesto. Poi verrà eliminato.')
        : ((r['errore'] as String?) ?? 'Non riuscito (errore $stato).'));
    await _caricaPod();
  }

  /// Filtri comuni all'elenco dei pod e alle GPU da comprare: capacità minima, costo massimo, ordine.
  List<Map<String, dynamic>> _filtraPod(List<Map<String, dynamic>> l, {String vram = 'vramGb', String costo = 'costo'}) {
    final out = l.where((p) {
      final v = (p[vram] as num?)?.toDouble();
      final c = (p[costo] as num?)?.toDouble();
      if (_podVramMin > 0 && (v == null || v < _podVramMin)) return false;
      if (_podCostoMax > 0 && c != null && c > _podCostoMax / 100) return false;
      return true;
    }).toList();
    int cmpNull(num? a, num? b, bool crescente) {
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return crescente ? a.compareTo(b) : b.compareTo(a);
    }
    out.sort((a, b) {
      // il pod in uso resta sempre in cima
      if (a['inUso'] == true) return -1;
      if (b['inUso'] == true) return 1;
      return _podOrdine == 'vram'
          ? cmpNull(a[vram] as num?, b[vram] as num?, false)
          : cmpNull(a[costo] as num?, b[costo] as num?, true);
    });
    return out;
  }

  Widget _menuFiltro<T>(String etichetta, T valore, Map<T, String> scelte, ValueChanged<T> cambia) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$etichetta ', style: TextStyle(color: _cTesto60, fontSize: 12)),
        DropdownButton<T>(
          value: valore,
          isDense: true,
          dropdownColor: _chiaro ? const Color(0xFFEDE6D6) : kBarra,
          underline: const SizedBox.shrink(),
          style: const TextStyle(color: kOro, fontSize: 12, fontWeight: FontWeight.w700),
          items: [for (final e in scelte.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value))],
          onChanged: (v) {
            if (v != null) cambia(v);
          },
        ),
      ]);

  Widget _barraFiltriPod(void Function(VoidCallback) aggiorna) => Wrap(spacing: 14, runSpacing: 4, children: [
        _menuFiltro<String>('Ordina:', _podOrdine, const {'costo': 'costo ↑', 'vram': 'capacità ↓'}, (v) => aggiorna(() => _podOrdine = v)),
        _menuFiltro<int>('VRAM:', _podVramMin, const {0: 'tutte', 16: '≥ 16 GB', 24: '≥ 24 GB', 40: '≥ 40 GB', 80: '≥ 80 GB'},
            (v) => aggiorna(() => _podVramMin = v)),
        _menuFiltro<int>('Costo:', _podCostoMax, const {0: 'qualsiasi', 30: '≤ \$0.30/h', 50: '≤ \$0.50/h', 80: '≤ \$0.80/h', 150: '≤ \$1.50/h'},
            (v) => aggiorna(() => _podCostoMax = v)),
      ]);

  Future<void> _scegliPod(Map<String, dynamic> p) async {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty || p['inUso'] == true) return;
    final conferma = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Usare questo pod?', style: TextStyle(color: kOro)),
        content: Text(
          '«${p['nome']}» diventa il pod di Surrexi: alle prossime accensioni parte per primo. '
          'Un pod già acceso non viene spento.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Usa questo', style: TextStyle(color: kOro))),
        ],
      ),
    );
    if (conferma != true || !mounted) return;
    String messaggio;
    try {
      final base = widget.surrexi.modello.serverBase;
      final chi = Uri.encodeComponent(widget.surrexi.modello.nomeUtente);
      final r = await _http
          .post(Uri.parse('$base/api/surrexi/pod-scegli?k=${Uri.encodeComponent(chiave)}&chi=$chi&id=${Uri.encodeComponent('${p['id']}')}'))
          .timeout(const Duration(seconds: 20));
      Map<String, dynamic> j;
      try {
        j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        j = {'errore': 'Il server risponde con errore ${r.statusCode}.'};
      }
      if (r.statusCode == 200 && j['ok'] == true) {
        final altro = j['altroAcceso'] as String?;
        messaggio = altro != null
            ? 'Scelto «${p['nome']}». Ora è acceso «$altro»: il cambio avviene alla prossima accensione.'
            : 'Scelto «${p['nome']}».';
      } else {
        messaggio = (j['errore'] as String?) ?? 'Non riuscito (errore ${r.statusCode}).';
      }
    } catch (_) {
      messaggio = 'Server non raggiungibile.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messaggio)));
    await _caricaPod();
  }

  Widget _podRiga(Map<String, dynamic> p) {
    final acceso = p['acceso'] == true;
    final disponibile = p['disponibile'] == true;
    final inUso = p['inUso'] == true;
    final gpu = (p['gpu'] as String?) ?? 'GPU non assegnata';
    final costo = (p['costo'] as num?)?.toDouble();
    return GestureDetector(
      onTap: disponibile ? () => _scegliPod(p) : null,
      child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _chiaro ? const Color(0xFFEDE6D6) : kBarra,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: inUso ? kOro : Colors.transparent),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 4, right: 10), child: _pallino(acceso ? Colors.greenAccent : Colors.redAccent)),
        Expanded(
          child: Opacity(
            opacity: disponibile ? 1 : 0.55,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p['nome']}', style: TextStyle(color: _cTesto, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(gpu, style: TextStyle(color: _cTesto70, fontSize: 12)),
              const SizedBox(height: 2),
              Text('VRAM ${_gb(p['vramGb'] as num?)} · RAM ${_gb(p['ramGb'] as num?)}'
                  '${costo != null ? ' · \$${costo.toStringAsFixed(2)}/h' : ''}',
                  style: TextStyle(color: _cTesto60, fontSize: 12)),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(acceso ? 'Acceso' : 'Spento',
              style: TextStyle(color: acceso ? Colors.greenAccent : Colors.redAccent, fontSize: 12, fontWeight: FontWeight.w700)),
          if (inUso) const Text('In uso', style: TextStyle(color: kOro, fontSize: 11)),
          if (!disponibile) Text('Senza GPU', style: TextStyle(color: _cTesto38, fontSize: 11)),
          if (!inUso && _istanze['archivioDisponibile'] == true)
            GestureDetector(
              onTap: () => _eliminaPod(p),
              child: const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
              ),
            ),
        ]),
      ]),
    ));
  }

  Widget _tabPod(Map<String, dynamic> d) {
    final pod = d['pod'] as Map<String, dynamic>?;
    final macchina = d['macchina'] as Map<String, dynamic>?;
    final storico = (d['storico'] as List?) ?? const [];
    final manutenzione = (d['manutenzione'] as String?) ?? '';
    final costi = d['costi'] as Map<String, dynamic>?;
    final salute = d['salute'] as Map<String, dynamic>?;
    final spazioModelloGB = (salute?['spazioModelloGB'] as num?)?.toDouble();
    final spazioDisco = salute?['spazioDisco'] as Map<String, dynamic>?;
    final tariffaOraria = (costi?['tariffaOraria'] as num?)?.toDouble() ?? 0;
    final elenco = _podElenco;
    final disponibili = elenco?.where((p) => p['disponibile'] == true).length ?? 0;
    // Se la voce più recente dello storico è un'accensione (e il pod risulta
    // ancora acceso ora), è acceso ininterrottamente da quel momento: se sono
    // già parecchie ore, vale la pena avvisare per non lasciarlo acceso a
    // vuoto senza accorgersene.
    Duration? accesoDa;
    if (storico.isNotEmpty && storico.first is Map && (storico.first as Map)['tipo'] == 'accensione' && macchina?['stato'] == 'RUNNING') {
      final quando = (storico.first as Map)['quando'] as num?;
      if (quando != null) accesoDa = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(quando.toInt()));
    }
    return ListView(children: [
      // ── 1. Stato di Surrexi adesso ──
      _titolo('Stato adesso', extra: _pallino(_coloreStato(macchina?['stato'] as String?))),
      _riga('Macchina', (macchina?['stato'] as String?) ?? '—'),
      if (macchina?['nome'] != null) _riga('Pod in uso', '${macchina!['nome']}'),
      if (macchina?['gpu'] != null) _riga('GPU', macchina!['gpu'] as String),
      if (macchina?['errore'] != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text('${macchina!['errore']}', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
        ),
      _riga('Ultimo uso in chat', _data(pod?['ultimoUsoChat'])),
      if (accesoDa != null && accesoDa.inHours >= 3)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '⚠️ Acceso ininterrottamente da ${accesoDa.inHours}h: controlla se serve ancora.',
            style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
          ),
        ),
      if (macchina?['stato'] == 'RUNNING')
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _riavviando ? null : _riavviaPod,
              icon: const Icon(Icons.restart_alt, size: 18, color: kOro),
              label: Text(_riavviando ? 'Riavvio in corso…' : 'Riavvia il pod (restart)', style: const TextStyle(fontSize: 13, color: kOro)),
            ),
          ),
        ),

      // ── 2. I pod dell'account ──
      InkWell(
        onTap: () => setState(() => _podAperto = !_podAperto),
        child: _titolo(
          'I tuoi pod${elenco != null ? ' ($disponibili disponibili su ${elenco.length})' : ''}',
          extra: Icon(_podAperto ? Icons.expand_less : Icons.expand_more, color: kOro),
        ),
      ),
      if (!_podAperto && elenco != null && elenco.any((p) => p['inUso'] == true))
        _podRiga(elenco.firstWhere((p) => p['inUso'] == true)),
      if (!_podAperto && elenco != null && elenco.isNotEmpty)
        Text('Tocca il titolo per vedere tutti i pod, filtrarli e ordinarli.', style: TextStyle(color: _cTesto38, fontSize: 11)),
      if (_podAperto) ...[
      if (_podElencoErrore != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(_podElencoErrore!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
        ),
      if (elenco == null && _podElencoErrore == null)
        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Leggo i pod…', style: TextStyle(color: _cTesto60, fontSize: 13)))
      else if (elenco != null && elenco.isEmpty)
        Text('Nessun pod sull\'account RunPod.', style: TextStyle(color: _cTesto60, fontSize: 13))
      else if (elenco != null) ...[
        _barraFiltriPod(setState),
        const SizedBox(height: 6),
        if (_filtraPod(elenco).isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Nessun pod con questi filtri.', style: TextStyle(color: _cTesto60, fontSize: 13))),
        for (final p in _filtraPod(elenco)) _podRiga(p),
        Text('Il pod in uso resta in cima. Tocca un pod per usarlo per Surrexi: «Accendi» parte da quello. '
            'Il cestino avvia il backup finale di un pod acceso prima della cancellazione.',
            style: TextStyle(color: _cTesto38, fontSize: 11)),
      ],
      ],
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _bloccoAcquisto(elenco) != null ? null : _compraPod,
            icon: const Icon(Icons.add_shopping_cart, size: 18, color: kOro),
            label: const Text('Compra un pod nuovo', style: TextStyle(fontSize: 13, color: kOro)),
          ),
        ),
      ),
      // Il tasto grigio dice perché (prima non si capiva).
      if (_bloccoAcquisto(elenco) case final motivo?)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(child: Text(motivo, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12))),
            if (_istanze['ordineInCorso'] == true || _istanze['preparazione'] != null)
              TextButton(onPressed: _sbloccaAcquisto, child: const Text('Sblocca', style: TextStyle(color: kOro))),
          ]),
        ),

      IstanzeThunder(stato: _istanze, leggi: _getAdmin, invia: _postAdminJson, aggiorna: _caricaPod),
      // ── 3. Costi ──
      _titolo('Costi'),
      if (_saldo != null) ...[
        _riga('Saldo RunPod disponibile', (_saldo!['saldo'] as num?) != null ? '\$${(_saldo!['saldo'] as num).toStringAsFixed(2)}' : '—'),
        if ((_saldo!['spesaOra'] as num?) != null && (_saldo!['spesaOra'] as num) > 0)
          _riga('Spesa adesso (pod accesi)', '\$${(_saldo!['spesaOra'] as num).toStringAsFixed(2)}/h'),
        if ((_saldo!['oreRimaste'] as num?) != null)
          _riga('Il saldo basta ancora per', _durata((_saldo!['oreRimaste'] as num).toDouble())),
        if ((_saldo!['saldo'] as num?) != null && (_saldo!['saldo'] as num) < 5)
          const Padding(
            padding: EdgeInsets.only(top: 2, bottom: 4),
            child: Text('⚠️ Saldo basso: ricarica su RunPod, altrimenti i pod si spengono.', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
          ),
      ] else
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('Saldo RunPod non letto (serve la chiave admin).', style: TextStyle(color: _cTesto38, fontSize: 11)),
        ),
      // Ricarica (2/12/2026): RunPod non permette di aggiungere credito da fuori, quindi si apre
      // la sua pagina di fatturazione: il pagamento lo fai tu lì, con il tuo account.
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () async {
              final ok = await launchUrl(Uri.parse('https://console.runpod.io/user/billing'), mode: LaunchMode.externalApplication);
              if (!ok) _avviso('Non riesco ad aprire la pagina di RunPod.');
            },
            icon: const Icon(Icons.add_card, size: 18, color: kOro),
            label: const Text('Aggiungi saldo su RunPod', style: TextStyle(fontSize: 13, color: kOro)),
          ),
        ),
      ),
      // La tariffa arriva da sola dal pod acceso (campo "cost" di RunPod):
      // niente più da inserire a mano (30/11/2026, richiesta di Andrei).
      if (tariffaOraria <= 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            'Tariffa non ancora letta: si aggiorna da sola appena il pod di Surrexi è acceso.',
            style: TextStyle(color: _cTesto60, fontSize: 12),
          ),
        ),
      _riga(
        macchina?['stato'] == 'RUNNING' ? 'Tariffa del pod acceso' : 'Tariffa (ultimo pod acceso)',
        tariffaOraria > 0 ? '\$${tariffaOraria.toStringAsFixed(2)}/h' : '—',
      ),
      _riga('Ore accese (totale)', '${((costi?['oreAccesoTotali'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} h'),
      _riga('Costo stimato totale', '\$${((costi?['costoStimatoTotale'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}'),
      _riga('Ore accese questo mese', '${((costi?['oreMeseCorrente'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} h'),
      _riga('Spesa mese corrente', '\$${((costi?['costoMeseCorrente'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}'),
      _riga('Spesa mese scorso', '\$${((costi?['costoMeseScorso'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}'),
      _riga('Proiezione fine mese', '\$${((costi?['proiezioneFineMese'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}'),

      // ── 4. Spazio sul pod ──
      if (spazioModelloGB != null || spazioDisco != null) ...[
        _titolo('Spazio sul pod'),
        if (spazioModelloGB != null) _riga('Modello + adattatore', '${spazioModelloGB.toStringAsFixed(2)} GB'),
        if (spazioDisco != null)
          _riga('Disco libero/totale', '${((spazioDisco['liberoGB'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} / ${((spazioDisco['totaleGB'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)} GB'),
      ] else if (macchina?['stato'] == 'RUNNING')
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            'Spazio sul pod non ancora disponibile: aggiornerà da solo al prossimo riavvio del pod.',
            style: TextStyle(color: _cTesto38, fontSize: 11),
          ),
        ),

      // ── 5. Manutenzione ──
      _titolo('Manutenzione'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () => _dialogoManutenzione(manutenzione),
          child: Text(manutenzione.isEmpty ? 'Attiva manutenzione' : 'Modifica/disattiva', style: const TextStyle(fontSize: 12)),
        ),
      ),
      if (manutenzione.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('In manutenzione: "$manutenzione"', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
        ),

      // ── 6. Storico ──
      if (storico.isNotEmpty) ...[
        _titolo('Storico accensioni, spegnimenti e riavvii'),
        for (final s in storico.take(12).whereType<Map>()) _storicoRiga(s),
      ],
      const SizedBox(height: 16),
    ]);
  }

  /// Personalità di Surrexi (era nella scheda Pod). Gli enigmi dal 2/12/2026 si gestiscono
  /// dall'app di AFFINITY: l'ecosistema di Surrexi non ne parla più.
  List<Widget> _sezioneAethra() => [
        _titolo('Surrexi'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.face_retouching_natural, color: kOro),
          title: Text('Carattere e voce di Surrexi', style: TextStyle(color: _cTesto, fontSize: 14)),
          subtitle: Text('Come risponde e come suona', style: TextStyle(color: _cTesto60, fontSize: 12)),
          trailing: Icon(Icons.chevron_right, color: _cTesto38),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PersonalitaPage(surrexi: widget.surrexi))),
        ),
      ];

  Widget _tabAddestramento(Map<String, dynamic> d) {
    final addestramento = d['addestramento'] as Map<String, dynamic>?;
    final domande = (addestramento?['domandeFrequenti'] as List?) ?? const [];
    final andamento = (addestramento?['andamento'] as List?) ?? const [];
    final tagPiuFrequenti = (addestramento?['tagPiuFrequenti'] as List?) ?? const [];
    final tempoRispostaMedioMs = (addestramento?['tempoRispostaMedioMs'] as num?)?.toInt();
    final tempoRispostaCampione = (addestramento?['tempoRispostaCampione'] as num?)?.toInt() ?? 0;
    final confronto = addestramento?['confrontoRiaddestramento'] as Map<String, dynamic>?;
    return ListView(children: [
      // 1/12/2026: file d'addestramento dall'app, «Addestra adesso» e avanzamento in diretta
      PannelloFileAddestramento(surrexi: widget.surrexi),
      ..._sezioneAethra(),
      _titolo('Azioni dirette'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: _forzaRiaddestramento,
          child: const Text('Avvia riaddestramento ora', style: TextStyle(fontSize: 12)),
        ),
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.tune, size: 16),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CalibraAffinita(surrexi: widget.surrexi))),
          label: const Text('Calibra le affinità (vota le coppie)', style: TextStyle(fontSize: 12)),
        ),
      ),
      _titolo('Da approvare (${_daApprovare.length})'),
      if (_daApprovare.isEmpty)
        const Text('Nessuna correzione o conferma in attesa.', style: TextStyle(fontSize: 12))
      else
        for (final e in _daApprovare.whereType<Map>()) _daApprovareRiga(e),
      _titolo('File e foto mandati a Surrexi (${_file.length})'),
      if (_file.isEmpty)
        const Text('Nessun file o foto.', style: TextStyle(fontSize: 12))
      else
        for (final f in _file.whereType<Map>()) _fileRiga(f),
      _titolo('Statistiche'),
      _riga('Ricerche web oggi', '${(d['ricercheWeb'] as Map?)?['oggi'] ?? 0} su ${(d['ricercheWeb'] as Map?)?['limite'] ?? 30}'),
      _riga('Lezioni totali', '${addestramento?['lezioniTotali'] ?? 0}'),
      _riga('Insegnate da Andrei', '${addestramento?['insegnateDaAndrei'] ?? 0}'),
      _riga('Scambi in chat', '${addestramento?['chatEventi'] ?? 0}'),
      _riga('Riaddestramenti (LoRA)', '${addestramento?['riaddestramenti'] ?? 0}'),
      _riga('Ultimo riaddestramento', _data(addestramento?['riaddestramentoData'])),
      _riga('Correzioni non ancora incorporate', '${addestramento?['correzioniNonIncorporate'] ?? 0}'),
      if (tempoRispostaMedioMs != null)
        _riga('Tempo di risposta medio', '${(tempoRispostaMedioMs / 1000).toStringAsFixed(1)}s (su $tempoRispostaCampione scambi)'),
      if (andamento.isNotEmpty) ...[
        _titolo('Andamento (14 giorni)'),
        _andamentoGrafico(andamento),
      ],
      if (domande.isNotEmpty) ...[
        _titolo('Domande più frequenti'),
        for (final q in domande.whereType<Map>()) _domandaRiga(q),
      ],
      if (tagPiuFrequenti.isNotEmpty) ...[
        _titolo('Tag più usati sui feedback'),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final t in tagPiuFrequenti.whereType<Map>())
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: kOro.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
                child: Text('${t['tag']} ×${t['volte']}', style: const TextStyle(color: kOro, fontSize: 12)),
              ),
          ],
        ),
      ],
      if (confronto != null) ...[
        _titolo('Confronto prima/dopo l\'ultimo riaddestramento'),
        Text(_data(confronto['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
        for (int i = 0; i < ((confronto['prima'] as List?)?.length ?? 0); i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(((confronto['prima'] as List)[i]['domanda'] as String?) ?? '', style: const TextStyle(color: kOro, fontSize: 12, fontWeight: FontWeight.w700)),
              Text('Prima: ${((confronto['prima'] as List)[i]['risposta'] as String?) ?? ''}', style: TextStyle(color: _cTesto38, fontSize: 12)),
              if (i < ((confronto['dopo'] as List?)?.length ?? 0))
                Text('Dopo: ${((confronto['dopo'] as List)[i]['risposta'] as String?) ?? ''}', style: TextStyle(color: _cTesto70, fontSize: 12)),
            ]),
          ),
      ],
      _titolo(
        'Dati di training',
        extra: IconButton(
          onPressed: _esportaTraining,
          icon: Icon(Icons.download, size: 20, color: _cTesto60),
          tooltip: 'Esporta come JSONL',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          'Esporta tutti gli scambi, le conferme e le correzioni come backup JSONL.',
          style: TextStyle(color: _cTesto60, fontSize: 12),
        ),
      ),
    ]);
  }

  Widget _tabSicurezza(Map<String, dynamic> d) {
    final sicurezza = d['sicurezza'] as Map<String, dynamic>?;
    final chiavi = (d['chiavi'] as List?) ?? const [];
    final accessi = (d['accessiAdmin'] as List?) ?? const [];
    final azioni = (d['azioniAdmin'] as List?) ?? const [];
    final repoPubblicoDa = (sicurezza?['repoPubblicoDa'] as num?)?.toInt();
    final repoPubblicoOre = repoPubblicoDa != null ? (DateTime.now().millisecondsSinceEpoch - repoPubblicoDa) / 3600000 : null;
    final erroriApp = (d['erroriApp'] as List?) ?? const [];
    return ListView(children: [
      if (repoPubblicoOre != null && repoPubblicoOre >= 3)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '⚠️ Il repository su GitHub è pubblico da ${repoPubblicoOre.toStringAsFixed(0)}h: se non ti serve più così, rendilo di nuovo privato.',
            style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
          ),
        ),
      _titolo('Rete di sicurezza'),
      _riga('Redazioni nome creatore', '${sicurezza?['nomeRedattoTotale'] ?? 0}'),
      _riga('Ultima redazione', _data(sicurezza?['nomeRedattoData'])),
      _titolo(
        'Chiavi API',
        extra: IconButton(
          onPressed: () => _dialogoChiave(),
          icon: Icon(Icons.add_circle_outline, color: _cTesto60, size: 20),
          tooltip: 'Aggiungi chiave',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
      if (chiavi.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text('Nessuna chiave registrata ancora.', style: TextStyle(color: _cTesto60, fontSize: 13)),
        ),
      for (final c in chiavi.whereType<Map>()) _chiaveRiga(c),
      if (accessi.isNotEmpty) ...[
        _titolo('Ultimi accessi al pannello'),
        for (final a in accessi.take(10).whereType<Map>()) _accessoRiga(a),
      ],
      if (azioni.isNotEmpty) ...[
        _titolo('Registro azioni'),
        for (final a in azioni.take(10).whereType<Map>()) _azioneRiga(a),
      ],
      if (erroriApp.isNotEmpty) ...[
        _titolo('Ultimi errori dell\'app'),
        for (final err in erroriApp.take(10).whereType<Map>())
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.bug_report, size: 13, color: Colors.redAccent.withOpacity(0.8)),
                const SizedBox(width: 6),
                Expanded(child: Text((err['messaggio'] as String?) ?? '?', style: TextStyle(color: _cTesto70, fontSize: 12))),
                Text(_data(err['quando']), style: TextStyle(color: _cTesto38, fontSize: 11)),
              ]),
            ]),
          ),
      ],
      _titolo('Zona pericolosa'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _revocaChiave,
          icon: const Icon(Icons.lock_reset, size: 16, color: Colors.redAccent),
          label: const Text('Revoca chiave admin', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
          style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.redAccent)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'Se perdi il telefono o te lo rubano: blocca subito il pannello e l\'accensione del pod da qui, poi accedi '
          'di nuovo con Google su un telefono sicuro per riattivarlo.',
          style: TextStyle(color: _cTesto38, fontSize: 11),
        ),
      ),
    ]);
  }

  /// Ricerca globale nel pannello (idea "ricerca globale nel pannello"):
  /// account, feedback, registro azioni e chiavi API in un colpo solo,
  /// invece di dover sapere in quale scheda guardare.
  Widget _risultatiRicerca(Map<String, dynamic> d) {
    final q = _query;
    final account = (d['account'] as List?)?.whereType<Map>().where((a) => '${a['nome']} ${a['email'] ?? ''}'.toLowerCase().contains(q)).toList() ?? const [];
    final feedback = _feedback.whereType<Map>().where((e) => '${e['domanda'] ?? ''} ${e['risposta'] ?? ''} ${e['tag'] ?? ''}'.toLowerCase().contains(q)).toList();
    final azioni = (d['azioniAdmin'] as List?)?.whereType<Map>().where((a) => '${a['azione']} ${a['chi'] ?? ''}'.toLowerCase().contains(q)).toList() ?? const [];
    final chiavi = (d['chiavi'] as List?)?.whereType<Map>().where((c) => '${c['nome']} ${c['note'] ?? ''}'.toLowerCase().contains(q)).toList() ?? const [];
    if (account.isEmpty && feedback.isEmpty && azioni.isEmpty && chiavi.isEmpty) {
      return Center(child: Text('Nessun risultato per "$_query".', style: TextStyle(color: _cTesto60, fontSize: 13)));
    }
    return ListView(children: [
      if (account.isNotEmpty) ...[
        _titolo('Account (${account.length})'),
        for (final a in account)
          InkWell(
            onTap: () => _apriSchedaUtente(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${a['nome']}${(a['email'] as String?)?.isNotEmpty == true ? " · ${a['email']}" : ""}', style: TextStyle(color: _cTesto, fontSize: 13)),
            ),
          ),
      ],
      if (feedback.isNotEmpty) ...[
        _titolo('Feedback (${feedback.length})'),
        for (final e in feedback) _feedbackRiga(e),
      ],
      if (azioni.isNotEmpty) ...[
        _titolo('Registro azioni (${azioni.length})'),
        for (final a in azioni) _azioneRiga(a),
      ],
      if (chiavi.isNotEmpty) ...[
        _titolo('Chiavi API (${chiavi.length})'),
        for (final c in chiavi) _chiaveRiga(c),
      ],
    ]);
  }

  Widget _tabUtenti(Map<String, dynamic> d) {
    final account = (d['account'] as List?) ?? const [];
    final utentiAttivi7gg = (d['utentiAttivi7gg'] as num?)?.toInt() ?? 0;
    final distribuzioneGeografica = (d['distribuzioneGeografica'] as List?) ?? const [];
    final sondaggio = d['sondaggio'] as Map<String, dynamic>?;
    return ListView(children: [
      _titolo(
        'Comunicazione',
        extra: IconButton(
          onPressed: _dialogoBroadcast,
          icon: Icon(Icons.campaign_outlined, color: _cTesto60, size: 20),
          tooltip: 'Manda un messaggio a tutti',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
      if (sondaggio == null)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _dialogoNuovoSondaggio,
            child: const Text('Crea un sondaggio rapido', style: TextStyle(fontSize: 12)),
          ),
        )
      else ...[
        Text(sondaggio['domanda'] as String? ?? '', style: TextStyle(color: _cTesto, fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        for (int i = 0; i < ((sondaggio['opzioni'] as List?)?.length ?? 0); i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(child: Text((sondaggio['opzioni'] as List)[i] as String, style: TextStyle(color: _cTesto70, fontSize: 12))),
              Text('${((sondaggio['conteggi'] as List?)?[i]) ?? 0} voti', style: TextStyle(color: _cTesto38, fontSize: 11)),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _chiudiSondaggio,
            child: const Text('Chiudi sondaggio', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
          ),
        ),
      ],
      _titolo('Nuove registrazioni (ultimi 7 giorni)'),
      _registrazioniGrafico(account),
      _riga('Dispositivi attivi (7 giorni)', '$utentiAttivi7gg'),
      if (distribuzioneGeografica.isNotEmpty) ...[
        _titolo('Da dove scrivono'),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final p in distribuzioneGeografica.whereType<Map>())
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _cTesto.withOpacity(0.08), borderRadius: BorderRadius.circular(12)),
                child: Text('${p['paese']} · ${p['volte']}', style: TextStyle(color: _cTesto70, fontSize: 12)),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            'Solo da chi ha scritto dopo l\'attivazione di questa funzione: chi ha scritto prima resta senza paese.',
            style: TextStyle(color: _cTesto38, fontSize: 11),
          ),
        ),
      ],
      _titolo('Abbonamenti'),
      Text('Gratis 30 messaggi/giorno · Plus 4,99 €/mese 200 · Pro 11,99 €/mese 800. Senza account: 10.',
          style: TextStyle(color: _cTesto60, fontSize: 12)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        OutlinedButton(onPressed: _assegnaPiano, child: const Text('Assegna un piano', style: TextStyle(fontSize: 12))),
        OutlinedButton(onPressed: _vediAbbonati, child: const Text('Vedi abbonati', style: TextStyle(fontSize: 12))),
      ]),
      _titolo('Account registrati (${account.length})'),
      if (account.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text('Nessuno si è ancora registrato.', style: TextStyle(color: _cTesto60, fontSize: 13)),
        ),
      for (final a in account.whereType<Map>())
        InkWell(
          onTap: () => _apriSchedaUtente(a),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Icon(a['tipo'] == 'google' ? Icons.account_circle : Icons.badge, size: 16, color: _cTesto38),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${a['nome']}${a['email'] != null && (a['email'] as String).isNotEmpty ? ' · ${a['email']}' : ''}',
                  style: TextStyle(color: _cTesto, fontSize: 13),
                ),
              ),
              Text(_data(a['creato']), style: TextStyle(color: _cTesto38, fontSize: 12)),
              Icon(Icons.chevron_right, size: 16, color: _cTesto38),
            ]),
          ),
        ),
      _titolo('Feedback ricevuti da Surrexi'),
      if (_feedback.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text('Nessun feedback ancora arrivato.', style: TextStyle(color: _cTesto60, fontSize: 13)),
        ),
      for (final e in _feedback.whereType<Map>()) _feedbackRiga(e),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = _dati;
    return Container(
      color: _cSfondo,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.85,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(
                child: Text('Pannello admin', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: _cambiaTema,
                icon: Icon(_chiaro ? Icons.dark_mode_outlined : Icons.light_mode_outlined, color: _cTesto60),
                tooltip: _chiaro ? 'Tema scuro' : 'Tema chiaro',
              ),
              IconButton(
                onPressed: d == null ? null : _copiaTutto,
                icon: Icon(Icons.copy_all, color: _cTesto60),
                tooltip: 'Copia tutto',
              ),
              IconButton(onPressed: _carico ? null : _carica, icon: Icon(Icons.refresh, color: _cTesto60)),
            ]),
            if (d != null)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: TextField(
                  controller: _cercaCtl,
                  style: TextStyle(color: _cTesto, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Cerca account, feedback, azioni, chiavi…',
                    hintStyle: TextStyle(color: _cTesto38, fontSize: 13),
                    prefixIcon: Icon(Icons.search, size: 18, color: _cTesto38),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.clear, size: 16, color: _cTesto38),
                            onPressed: () => _cercaCtl.clear(),
                          ),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            if (_carico) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (_errore != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('❌ $_errore', style: TextStyle(color: _cTesto70, fontSize: 13)),
              ),
            if (d != null && _query.isNotEmpty) Expanded(child: _risultatiRicerca(d)),
            if (d != null && _query.isEmpty) ...[
              TabBar(
                controller: _tab,
                isScrollable: true,
                labelColor: kOro,
                unselectedLabelColor: _cTesto60,
                indicatorColor: kOro,
                tabs: const [
                  Tab(text: 'Pod'),
                  Tab(text: 'Addestramento'),
                  Tab(text: 'Sicurezza'),
                  Tab(text: 'Utenti'),
                ],
              ),
              Expanded(
                child: TabBarView(controller: _tab, children: [
                  _tabPod(d),
                  _tabAddestramento(d),
                  _tabSicurezza(d),
                  _tabUtenti(d),
                ]),
              ),
            ],
            const SizedBox(height: 6),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
          ]),
        ),
      ),
    );
  }
}


/// Calibrazione dei pesi delle cinque affinità (1/12/2026): l'admin vota da 0 a
/// 100 quanto sono vicine due parole; con i voti si ricalcolano i pesi del totale.
class CalibraAffinita extends StatefulWidget {
  final Surrexi surrexi;
  const CalibraAffinita({super.key, required this.surrexi});
  @override
  State<CalibraAffinita> createState() => _CalibraAffinitaState();
}

class _CalibraAffinitaState extends State<CalibraAffinita> {
  final _http = http.Client();
  List<Map> _coda = [];
  int _totale = 0, _votate = 0;
  double _voto = 50;
  bool _carico = true, _invio = false;
  String? _errore;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  Uri _url() {
    final chiave = widget.surrexi.archivio.leggi('pod-chiave-admin') ?? '';
    return Uri.parse('${widget.surrexi.modello.serverBase}/api/surrexi/calibra').replace(queryParameters: {'k': chiave});
  }

  Future<void> _carica() async {
    try {
      final r = await _http.get(_url()).timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      setState(() {
        _coda = ((j['prossime'] as List?) ?? const []).whereType<Map>().toList();
        _totale = (j['totale'] as num?)?.toInt() ?? 0;
        _votate = (j['votate'] as num?)?.toInt() ?? 0;
        _carico = false;
        _errore = null;
        _voto = 50;
      });
    } catch (_) {
      setState(() {
        _carico = false;
        _errore = 'Non riesco a caricare le coppie: controlla la connessione.';
      });
    }
  }

  Future<void> _manda(Map c, {bool salta = false}) async {
    setState(() => _invio = true);
    try {
      await _http
          .post(_url(), headers: const {'content-type': 'application/json'}, body: jsonEncode(salta ? {'id': c['id'], 'salta': true} : {'id': c['id'], 'voto': _voto.round()}))
          .timeout(const Duration(seconds: 15));
      setState(() {
        _coda.removeAt(0);
        if (!salta) _votate++;
        _voto = 50;
      });
      if (_coda.isEmpty) await _carica();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Voto non salvato: riprova.')));
    }
    if (mounted) setState(() => _invio = false);
  }

  String _descrivi(double v) => v >= 95
      ? 'stessa cosa'
      : v >= 75
          ? 'molto vicine'
          : v >= 50
              ? 'collegate'
              : v >= 25
                  ? 'poco collegate'
                  : v >= 5
                      ? 'quasi niente'
                      : 'nessun legame';

  @override
  Widget build(BuildContext context) {
    final c = _coda.isEmpty ? null : _coda.first;
    return Scaffold(
      appBar: AppBar(title: Text('Calibra le affinità ($_votate/$_totale)')),
      body: _carico
          ? const Center(child: CircularProgressIndicator())
          : _errore != null
              ? Center(child: Text(_errore!))
              : c == null
                  ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Finito! Grazie: ora posso ricalcolare i pesi delle affinità.', textAlign: TextAlign.center)))
                  : Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        LinearProgressIndicator(value: _totale == 0 ? 0 : _votate / _totale, color: kOro),
                        const SizedBox(height: 28),
                        const Text('Parola da indovinare', textAlign: TextAlign.center, style: TextStyle(fontSize: 13)),
                        Text('${c['a']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: kOro)),
                        const SizedBox(height: 18),
                        const Text('Tentativo del giocatore', textAlign: TextAlign.center, style: TextStyle(fontSize: 13)),
                        Text('${c['b']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 30),
                        Text('Quanto sono vicine? ${_voto.round()} — ${_descrivi(_voto)}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
                        Slider(value: _voto, min: 0, max: 100, divisions: 20, label: '${_voto.round()}', onChanged: _invio ? null : (v) => setState(() => _voto = v)),
                        const Text('0 = nessun legame · 100 = stessa cosa', textAlign: TextAlign.center, style: TextStyle(fontSize: 11)),
                        const Spacer(),
                        FilledButton(onPressed: _invio ? null : () => _manda(c), child: const Text('Salva e avanti')),
                        const SizedBox(height: 8),
                        TextButton(onPressed: _invio ? null : () => _manda(c, salta: true), child: const Text('Salta (non so)')),
                      ]),
                    ),
    );
  }
}
