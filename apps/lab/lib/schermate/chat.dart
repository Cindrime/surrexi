import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io' show File;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail_platform_interface.dart'
    show FcVideoThumbnailTime, FcVideoThumbnailTimeUnit;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:share_plus/share_plus.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../main.dart' show surrexiGlobale;
import '../servizi/avvio.dart';
import '../servizi/allegati_surrexi2.dart';
import '../servizi/controllo_documento.dart';
import '../servizi/documenti_chat.dart';
import '../servizi/esporta_chat.dart';
import '../servizi/modi_mira.dart';
import '../servizi/immagini_mira.dart';
import '../servizi/video_mira.dart';
import '../servizi/impostazioni.dart';
import '../servizi/lettore_file.dart';
import '../servizi/lavori_attesa.dart';
import '../servizi/promemoria.dart';
import '../servizi/scansione.dart';
import '../servizi/verbale.dart';
import '../servizi/strumenti_mira.dart';
import '../servizi/condividi.dart';
import '../servizi/confronto_affiancato.dart';
import '../servizi/moduli_pdf.dart';
import '../servizi/voce.dart';
import '../tema.dart';
import 'account.dart';
import 'admin.dart';
import 'bolla.dart';
import 'collegamento.dart';
import 'canvas.dart';
import 'confronto_affiancato.dart';
import 'foto_ritaglio.dart';
import 'grafico.dart';
import 'pagina_verbale.dart';
import 'menu_chat.dart';
import 'diario_mira.dart';
import 'memoria_personale.dart';
import 'piano.dart';
import 'pod.dart';
import 'strumenti_mira.dart';

/// La chat con Surrexi. Mostra soltanto: a decidere come rispondere è Surrexi.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _msgs = <Msg>[];
  /// Risposta di cui sono aperte le azioni (tocco prolungato): una sola alla volta.
  Msg? _azioniAperte;
  final _ctl = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _chiaveScaffold = GlobalKey<ScaffoldState>();
  // Chiave fissa sulla barra di scrittura (2/12/2026): quando compariva o
  // spariva l'anteprima della foto, la casella di testo veniva ricreata e la
  // tastiera si chiudeva dopo ogni invio.
  final _chiaveBarra = GlobalKey();
  Surrexi? _surrexi;
  Impostazioni? _imp;
  bool _occupata = false;
  int _aggiornati = 0;
  String? _statoModello;
  // Conversazione in corso, salvata sul telefono dopo ogni risposta.
  Conversazione? _conv;
  /// Lavori (video, immagini) che questa apertura dell'app sta già seguendo: non si riprendono due volte.
  final Set<String> _lavoriSeguiti = {};
  int _sessione = 0;
  int _operazioneDocumento = 0;
  bool _documentoInCorso = false;
  // File scelti col tasto + per Mira (al massimo AllegatiSurrexi2.massimoFile). Con un
  // solo file vale il documento lungo (Mira riceve le parti utili); con più file
  // partono insieme degli estratti, tagliati secondo quanti sono.
  final _file2InAttesa = <DocumentoLungo>[];
  /// Revisione con fonti non riuscita: la domanda riparte una volta come domanda normale.
  bool _saltaRevisione = false;
  /// Ultimo modulo PDF compilabile allegato (15/12/2026).
  ({String nome, Uint8List byte, List<CampoModulo> campi})? _moduloPdf;
  /// Fotogrammi di un video in attesa (15/12/2026): la nota con i tempi va a Mira con le foto.
  String? _notaVideo;
  /// Cartella-progetto della prossima chat nuova (15/12/2026).
  String _cartellaNuova = '';
  List<({String nome, String testo, bool troncato})> get _estrattiFile => [
        for (final f in _file2InAttesa)
          AllegatiSurrexi2.preparaFile(f.nome, f.testo, byte: AllegatiSurrexi2.byteOgniFile(_file2InAttesa.length)),
      ];
  final _modoMira = ModoMira(); // ripasso o interprete (6/12/2026)
  // Correggere Mira in corsa (14/12/2026): true mentre arriva una risposta normale di Mira
  // (non immagini, video o file), l'unica che si può fermare e far ripartire con una correzione.
  bool _rispostaInCorso = false;
  // Strumenti di Mira (6/12/2026): app da aprire sotto una risposta e confronto tra due risposte.
  final _azioniApp = <Msg, AzioneApp>{};
  Msg? _confronto;
  String? _secondaRisposta;
  int _rispostePerConfronto = 0;
  final _condivisioni = RicevitoreCondivisioni();
  String get _modo => _surrexi?.personalita ?? 'surrexi2';
  String get _nomeModo => nomePersonalitaChat(_modo);

  String? _ultimaVoce;
  // Richiesta dell'ultima immagine creata in questa chat, per «rifalla con la neve».
  String? _ultimaImmagine;

  void _cambiaSessione() {
    _ultimaVoce = null;
    _ultimaImmagine = null;
    _sessione++;
    _operazioneDocumento++;
    _documentoInCorso = false;
    _file2InAttesa.clear();
    _modoMira.chiudi();
    _timerPezzo?.cancel();
    _timerPezzo = null;
    _pezzoInAttesa = null;
    _timerRisveglio?.cancel();
    _risveglio = false;
    _conversazione = false;
    if (_ascolto) Dettatura.ferma();
    _ascolto = false;
    _dettato = '';
    _ctl.clear();
    _fotoInAttesa.clear();
  }
  // Voce (30/11/2026): Surrexi legge le risposte ad alta voce; col microfono
  // le si parla. L'interruttore resta salvato sul telefono.
  Lettore? _lettore;
  FlutterTts? _tts;
  bool _voceAttiva = true;
  bool _ascolto = false;
  bool _conversazione = false; // conversazione a voce continua (microfono)
  String _dettato = '';
  // Admin solo se il server lo conferma (sessione Google sascau1607@gmail.com):
  // finché non risponde, pannello admin e tasto del pod restano nascosti.
  // Tema: automatico (bianco di giorno, scuro la sera), oppure fisso dal menu.
  bool _chiaro = diGiorno();
  Timer? _orologio;
  Tinte get _t => Tinte(_chiaro);
  // Surrexi si sta accendendo: si controlla ogni 10 secondi finché è pronta.
  bool _risveglio = false;
  DateTime? _risveglioDa;
  Timer? _timerRisveglio;
  String? _domandaInSospeso;
  // Qualità del collegamento col server (ms dell'ultimo controllo), null = sconosciuta.
  int? _ping;
  bool _offline = false;
  Timer? _timerPing;
  // Limite di velocità: quando sono partiti gli ultimi messaggi.
  final _invii = <DateTime>[];
  Timer? _timerBozza;
  // Titoli scritti da Mira: una richiesta per conversazione (6/12/2026).
  final _titoliChiesti = <String>{};
  // Messaggi scritti senza rete (6/12/2026): restano sul telefono e partono da
  // soli, in ordine, quando la rete torna. Ognuno ricorda chat e personalità.
  static const _chiaveCoda = 'coda-offline';
  final _coda = <Map<String, String>>[];
  Timer? _timerCoda;
  bool _svuotando = false;

  static const _sug = [
    'Cos\'è una variabile in programmazione?',
    'Come funziona internet?',
    'Aiutami a scrivere un messaggio gentile',
    'Che cos\'è una rete neurale?',
    'Chi sei?',
  ];

  static const _etichetteSegnala = {
    'sbagliata': 'Sbagliata',
    'vaga': 'Vaga',
    'foto': 'Non capisce la foto',
    'inventata': 'Inventata',
    'lunga': 'Troppo lunga',
    'altro': 'Altro',
  };

  @override
  void initState() {
    super.initState();
    _orologio = Timer.periodic(const Duration(minutes: 1), (_) => _aggiornaTema());
    _ctl.addListener(_cambioTesto);
    _avvia();
  }

  @override
  void dispose() {
    PromemoriaLocali.chatDaAprire.removeListener(_apriChatDaPromemoria);
    PromemoriaLocali.buongiornoToccato.removeListener(_buongiornoToccato);
    PromemoriaLocali.compitoDaFare.removeListener(_compitoToccato);
    PromemoriaLocali.ripassoDaFare.removeListener(_ripassoToccato);
    if (AvvisoFineLavoro.alRitorno == _filoEBuongiorno) AvvisoFineLavoro.alRitorno = null;
    _timerPezzo?.cancel();
    _orologio?.cancel();
    _timerRisveglio?.cancel();
    _timerPing?.cancel();
    _timerBozza?.cancel();
    _timerCoda?.cancel();
    _condivisioni.chiudi();
    Dettatura.ferma();
    _lettore?.chiudi();
    _tts?.stop();
    _ctl.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _aggiornaTema() {
    final tema = _imp?.tema ?? 'auto';
    final c = tema == 'chiaro' ? true : (tema == 'scuro' ? false : diGiorno());
    if (c != _chiaro && mounted) setState(() => _chiaro = c);
  }

  // Bozza: il testo non ancora inviato resta salvato (si scrive al massimo
  // ogni mezzo secondo) e torna nella casella alla prossima apertura.
  void _cambioTesto() {
    _timerBozza?.cancel();
    _timerBozza = Timer(const Duration(milliseconds: 500), () => _imp?.salvaBozza(_ctl.text));
    if (mounted) setState(() {}); // contatore dei caratteri
  }

  Future<void> _avvia() async {
    final a = await avviaSurrexi();
    surrexiGlobale = a;
    if (!mounted) return;
    final imp = Impostazioni(a.archivio);
    // Quaderno di Mira: un avviso quando annota qualcosa da sola.
    a.onQuaderno = (titoli) {
      if (mounted) _avviso('Quaderno di Mira · ${titoli.join(" · ")}');
    };
    setState(() {
      _surrexi = a;
      a.personalita = 'surrexi2'; // dal 15/12/2026 l'app parla solo con Mira
      _imp = imp;
      // La voce parte spenta: parla solo se chi usa l'app la accende.
      _voceAttiva = a.archivio.leggi('voce-attiva') == '1';
      _lettore = Lettore(a.modello)..onCambio = () {
        if (!(_lettore?.parlando ?? false)) _inLettura = null;
        if (mounted) setState(() {});
      };
      _applicaVoce();
      if (imp.bozza.isNotEmpty) _ctl.text = imp.bozza;
      // La conversazione lasciata aperta torna com'era.
      final id = imp.conversazioneAperta;
      final c = id.isEmpty ? null : a.conversazioni.leggi(id);
      if (c != null) {
        _conv = c;
        _msgs.addAll(c.messaggi.map(Msg.daSalvato));
        a.riprendi(c);
        a.personalita = 'surrexi2'; // anche le vecchie conversazioni si continuano con Mira
      }
    });
    _caricaCoda();
    _riprendiLavori();
    AvvisoFineLavoro.installa(a);
    PromemoriaLocali.chatDaAprire.addListener(_apriChatDaPromemoria);
    PromemoriaLocali.buongiornoToccato.addListener(_buongiornoToccato);
    PromemoriaLocali.compitoDaFare.addListener(_compitoToccato);
    PromemoriaLocali.ripassoDaFare.addListener(_ripassoToccato);
    AvvisoFineLavoro.alRitorno = _filoEBuongiorno;
    unawaited(_filoEBuongiorno());
    unawaited(PromemoriaLocali.avvia().then((_) => _apriChatDaPromemoria()));
    _aggiornaTema();
    _giu(anima: false);
    _controllaModello();
    _timerPing = Timer.periodic(const Duration(minutes: 2), (_) => _controllaModello(silenzioso: true));
    _verificaAdmin();
    _condivisioni.avvia(_riceviCondivisione);
    a.feedback.invia();
    a.aggiornaFile().then((n) {
      if (n > 0 && mounted) setState(() => _aggiornati += n);
    });
    // Prima apertura: tutorial. Nuova versione: le novità.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!imp.tutorialVisto) {
        await mostraTutorial(context, imp);
      } else if (!imp.novitaViste) {
        // le novità si vedono una volta sola; se non ce ne sono si segnano come viste
        // l'admin vede anche le novità di sistema: la chiave admin sul telefono ce l'ha solo lui
        final admin = (a.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty;
        if (novitaPer(admin).isEmpty) {
          await imp.segnaNovita();
        } else {
          await mostraNovita(context, imp, admin: admin);
        }
      }
    });
  }

  /// Chiede al server se chi usa l'app è l'admin. Se il server dice di no, la
  /// chiave admin salvata sul telefono si cancella: pannello e pod spariscono.
  Future<void> _verificaAdmin() async {
    final a = _surrexi;
    if (a == null) return;
    final p = await a.modello.piano();
    if (p == null) return; // server non raggiungibile: vale la chiave sul telefono
    final admin = p['admin'] == true && (a.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty;
    if (p['admin'] != true && (a.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty) {
      await a.archivio.scrivi('pod-chiave-admin', '');
    }
    if (!admin) a.prova = false;
    if (mounted) setState(() {}); // ridisegna: se la chiave è stata tolta, i tasti admin spariscono
  }

  Future<void> _apriPiano() async {
    final a = _surrexi;
    if (a == null) return;
    await apriPiano(context, a);
  }

  Future<bool> _controllaModello({bool silenzioso = false}) async {
    final a = _surrexi;
    if (a == null) return false;
    if (!silenzioso) setState(() => _statoModello = 'Mi collego…');
    final cronometro = Stopwatch()..start();
    try {
      await a.modello.prova();
      if (mounted) {
        setState(() {
          _statoModello = 'Accesa';
          _ping = cronometro.elapsedMilliseconds;
          _offline = false;
        });
      }
      return true;
    } catch (e) {
      final testo = e.toString();
      final spenta = e is String && e.contains('spenta');
      final senzaRete = !(e is String) && (testo.contains('SocketException') || testo.contains('Failed host lookup'));
      if (mounted) {
        setState(() {
          _offline = senzaRete;
          _ping = senzaRete ? null : cronometro.elapsedMilliseconds;
          _statoModello = senzaRete ? 'Offline' : (spenta ? 'Spenta · rispondo da sola' : 'Non raggiungibile · tocca qui');
        });
      }
      return false;
    }
  }

  Future<void> _apriCollegamento() async {
    final a = _surrexi;
    if (a == null) return;
    await apriCollegamento(context, a.modello);
    if (mounted) _controllaModello();
  }

  Future<void> _apriPod() async {
    final a = _surrexi;
    if (a == null) return;
    await apriPod(context, a);
  }

  Future<void> _apriAccount() async {
    final a = _surrexi;
    if (a == null) return;
    final cambiato = await apriAccount(context, a);
    if (mounted && cambiato == true) {
      setState(() {});
      await _verificaAdmin();
    }
  }

  Future<void> _apriAdmin() async {
    final a = _surrexi;
    if (a == null) return;
    await apriAdmin(context, a);
  }

  void _vibra([String tipo = 'leggera']) => _imp?.vibra(tipo);

  /// Tocco prolungato su una risposta: le azioni compaiono (o spariscono) sotto
  /// la stessa risposta, nel testo della chat, senza menu a tendina (2/12/2026).
  void _alternaAzioni(Msg x) {
    if (x.pensa || x.inDiretta || (!x.io && x.domanda == null)) return;
    _vibra('media');
    setState(() => _azioniAperte = identical(_azioniAperte, x) ? null : x);
  }

  Future<void> _giusta(Msg x) async {
    final a = _surrexi;
    if (a == null || x.domanda == null) return;
    _vibra('click');
    await a.conferma(x.domanda!, x.testo);
    _avviso('Segnata come giusta 👍');
  }

  /// Scrivi tu la risposta giusta: Surrexi la impara alla prossima accensione.
  Future<void> _correggi(Msg x) async {
    final a = _surrexi;
    if (a == null || x.domanda == null) return;
    _vibra('click');
    final ctl = TextEditingController();
    final giusta = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Risposta giusta'),
        content: TextField(controller: ctl, autofocus: true, maxLines: 5, minLines: 2,
            decoration: InputDecoration(hintText: 'Come avrebbe dovuto rispondere?', filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Insegna')),
        ],
      ),
    );
    ctl.dispose();
    if (!mounted || giusta == null || giusta.isEmpty) return;
    await a.correggi(x.domanda!, x.testo, giusta);
    _avviso('Imparato: la prossima volta risponde così');
  }

  void _avviso(String t, {SnackBarAction? azione}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), action: azione));
  }

  int _silenzi = 0;
  bool _giuInAttesa = false;
  void _giu({bool anima = true}) {
    // un solo salto per fotogramma: prima ogni pezzo dello streaming
    // lanciava una nuova animazione e il telefono si scaldava (1/12/2026)
    if (_giuInAttesa) return;
    _giuInAttesa = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _giuInAttesa = false;
      if (!_scroll.hasClients) return;
      final fine = _scroll.position.maxScrollExtent;
      if (anima) {
        _scroll.animateTo(fine, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(fine);
      }
    });
  }

  // Risposta lunga (6/12/2026): si scorre solo finché l'inizio della risposta arriva in
  // cima allo schermo, così si legge dall'inizio senza dover risalire. Se si scorre a
  // mano durante la risposta, la chat smette di muoversi da sola.
  final _chiaveLista = GlobalKey();
  final _chiaveRisposta = GlobalKey();
  bool _seguiRisposta = true;
  void _giuRisposta() {
    if (_giuInAttesa || !_seguiRisposta) return;
    _giuInAttesa = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _giuInAttesa = false;
      if (!_scroll.hasClients || !_seguiRisposta) return;
      final pos = _scroll.position;
      final bolla = _chiaveRisposta.currentContext?.findRenderObject() as RenderBox?;
      final lista = _chiaveLista.currentContext?.findRenderObject() as RenderBox?;
      if (bolla == null || lista == null || !bolla.attached || !lista.attached) {
        pos.jumpTo(pos.maxScrollExtent);
        return;
      }
      final cima = bolla.localToGlobal(Offset.zero, ancestor: lista).dy;
      final meta = (pos.pixels + cima - 8).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
      if (meta > pos.pixels) pos.jumpTo(meta);
    });
  }

  // Streaming a scatti di ~100 ms invece che a ogni pezzo: stessa sensazione,
  // molti meno ridisegni dello schermo.
  Timer? _timerPezzo;
  String? _pezzoInAttesa;
  void _mostraPezzo() {
    _timerPezzo = null;
    final finora = _pezzoInAttesa;
    if (finora == null || !mounted) return;
    setState(() {
      final i = _msgs.lastIndexWhere((x) => x.pensa || x.inDiretta);
      final m = Msg(false, finora, inDiretta: true);
      if (i >= 0) {
        _msgs[i] = m;
      } else {
        _msgs.add(m);
      }
    });
    _giuRisposta();
  }

  void _onPezzo(String finora, bool parla) {
    if (!mounted) return;
    if (_modo == 'surrexi2' && _pezzoInAttesa == null && finora.isEmpty) return;
    final primoDiMira = _modo == 'surrexi2' && _pezzoInAttesa == null;
    _pezzoInAttesa = finora;
    if (primoDiMira) {
      _mostraPezzo();
    } else {
      _timerPezzo ??= Timer(const Duration(milliseconds: 100), _mostraPezzo);
    }
    if (parla) _lettore?.aggiungi(Grafici.senza(finora));
  }

  /// Mira sta ragionando (intensità di pensiero): la bolla «sta pensando» mostra
  /// da quanti secondi, aggiornata al massimo una volta al secondo.
  Stopwatch? _orologioPensiero;
  int _secondiMostrati = -1;
  void Function(int) _onPensiero(int sessione) {
    _orologioPensiero = Stopwatch()..start();
    _secondiMostrati = -1;
    return (caratteri) {
      final orologio = _orologioPensiero;
      if (!mounted || sessione != _sessione || orologio == null) return;
      final secondi = orologio.elapsed.inSeconds;
      if (secondi == _secondiMostrati) return;
      _secondiMostrati = secondi;
      setState(() {
        final i = _msgs.lastIndexWhere((x) => x.pensa);
        if (i >= 0) _msgs[i] = Msg(false, '$_nomeModo sta ragionando… $secondi s', pensa: true);
      });
    };
  }

  // Foto scelte col tasto +, in attesa di partire con il prossimo messaggio
  // (al massimo Surrexi.limiteFoto: 10 con Mira, 3 con le altre personalità).
  final _fotoInAttesa = <Uint8List>[];

  /// Troppi messaggi in pochi secondi: un messaggio gentile e si aspetta un attimo.
  bool _troppoVeloce() {
    final ora = DateTime.now();
    _invii.removeWhere((t) => ora.difference(t) > const Duration(seconds: 20));
    if (_invii.length >= 5) {
      _avviso('Piano piano 🙂 Aspetta qualche secondo prima del prossimo messaggio.');
      return true;
    }
    _invii.add(ora);
    return false;
  }

  Future<bool> _comandoPersonale(MemoriaPersonale memoria, String q) async {
    final comando = q.trim().toLowerCase().replaceFirst(RegExp(r'[.?!]$'), '');
    final diario = DiarioMira.richiedeDiario(q) && _surrexi != null;
    if (!diario && !MemoriaPersonale.richiedeElenco(q) && comando != 'dimentica questo') return false;
    _ctl.clear();
    await _imp?.salvaBozza('');
    if (!mounted) return true;
    if (diario) {
      if (!_surrexi!.diario.attivo) {
        _avviso('Il Diario di Mira è spento.');
      } else {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SchermataDiarioMira(_surrexi!, scriviSubito: true)));
      }
      return true;
    }
    if (!memoria.attiva) {
      _avviso('La memoria personale è spenta.');
    } else if (comando == 'dimentica questo' && memoria.voci.any((v) => v.id == _ultimaVoce)) {
      await memoria.cancella(_ultimaVoce!);
      _ultimaVoce = null;
      _avviso('Voce personale cancellata.');
    } else {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaMemoriaPersonale(memoria, significato: _surrexi?.modello.significato, quaderno: _surrexi?.quaderno, archivio: _surrexi?.archivio, surrexi: _surrexi)));
    }
    return true;
  }

  /// Manda un messaggio. [lunghezza] forza la lunghezza solo per questa domanda.
  /// [conDocumento]: la domanda riguarda di sicuro il documento della chat
  /// (modifica o rigenera di un messaggio che lo usava).
  /// [soloChat]: niente creazione di file anche se il testo ne parla (riassunto
  /// di «Riassumi e continua»).
  /// [perModello] sostituisce il testo mandato a Mira (azioni rapide, calendario, messaggi):
  /// nella chat resta visibile [testo].
  Future<void> _invia([String? testo, String? lunghezza, bool dettata = false, bool conDocumento = false, bool soloChat = false, String? perModello]) async {
    final a = _surrexi;
    final saltaRevisione = _saltaRevisione;
    _saltaRevisione = false;
    if (a == null || _occupata) return;
    final foto = List<Uint8List>.from(_fotoInAttesa);
    // Un solo file: documento lungo. Più file: estratti tagliati che partono insieme.
    final allegati = _modo == 'surrexi2' ? List<DocumentoLungo>.of(_file2InAttesa) : const <DocumentoLungo>[];
    final file = allegati.length == 1 ? allegati.single : null;
    final estratti = allegati.length > 1 ? _estrattiFile : const <({String nome, String testo, bool troncato})>[];
    var q = (testo ?? _ctl.text).trim();
    if (q.isEmpty && foto.isNotEmpty) q = foto.length == 1 ? 'Cosa vedi in questa foto?' : 'Cosa vedi in queste foto?';
    if (q.isEmpty && allegati.isNotEmpty) q = allegati.length == 1 ? 'Riassumi il contenuto del file.' : 'Riassumi e confronta il contenuto dei file.';
    if (q.isEmpty) return;
    // Documento lungo (6/12/2026): quello appena allegato, oppure quello già
    // attivo nella chat se la domanda lo riguarda. Mira riceve solo le parti utili.
    final modoMira = _modo == 'surrexi2' && _modoMira.attivo;
    final doc = _modo == 'surrexi2' && foto.isEmpty && !modoMira && estratti.isEmpty ? (file ?? a.documento) : null;
    final usaDoc = doc != null && (file != null || conDocumento || doc.pertinente(q));
    final personale = _modo == 'surrexi2' && !a.prova && !usaDoc && estratti.isEmpty && foto.isEmpty && !modoMira;
    // «Cosa ti ricordi di me» (15/12/2026): risponde Mira a parole con i ricordi, invece di aprire l'elenco.
    if (personale && perModello == null && MemoriaPersonale.richiedeElenco(q) && a.personale.attiva &&
        (a.archivio.leggi(MemoriaPersonale.chiaveAParole) ?? '1') != '0') {
      final oggi = DateTime.now();
      perModello = MemoriaPersonale.domandaRicordi(q, [for (final v in a.personale.voci) if (!v.scadutaIl(oggi)) v.testo],
          quaderno: a.quaderno.indice);
    } else if (personale && await _comandoPersonale(a.personale, q)) {
      return;
    }
    // «Fammi l'album del mese» (15/12/2026): Mira racconta il mese dalle chat salvate, con le fonti.
    final meseAlbum = personale && perModello == null && (a.archivio.leggi(AlbumMese.chiave) ?? '1') != '0'
        ? AlbumMese.richiesta(q, DateTime.now())
        : null;
    if (meseAlbum != null) {
      perModello = AlbumMese.domanda(q, meseAlbum, [...a.conversazioni.elenco(), ...a.conversazioni.elenco(archiviate: true)]);
    }
    // «In quale chat abbiamo parlato di…» (15/12/2026): il telefono cerca nelle chat salvate e Mira risponde.
    if (personale && perModello == null && (a.archivio.leggi(CercaChat.chiave) ?? '1') != '0' && CercaChat.richiesta(q)) {
      final tutte = [...a.conversazioni.elenco(), ...a.conversazioni.elenco(archiviate: true)];
      perModello = CercaChat.domanda(q, CercaChat.trova(tutte, q, esclusa: _conv?.id));
    }
    if (!mounted || _occupata) return;
    // Senza rete (o con messaggi già in coda in questa chat): il messaggio aspetta.
    final accodabile = foto.isEmpty && allegati.isEmpty && _modo != 'surrexi' && !soloChat && !modoMira;
    if (accodabile && !_svuotando && (_offline || _codaQui.isNotEmpty)) {
      await _mettiInCoda(q, daCasella: testo == null);
      return;
    }
    if (!_svuotando && _troppoVeloce()) return;
    // «Fammi un video di…», «anima questa foto»: Wan 2.2, solo sulla macchina Thunder grande (6/12/2026).
    if (_modo == 'surrexi2' && allegati.isEmpty && foto.length <= 1 && !soloChat && !modoMira && perModello == null &&
        VideoMira.richiesta(q, conFoto: foto.isNotEmpty)) {
      await _creaVideo(a, q, foto.isEmpty ? null : foto.single, testo == null);
      return;
    }
    // «Disegna…», «genera un'immagine di…»: FLUX.1 schnell sul pod (6/12/2026).
    if (_modo == 'surrexi2' && allegati.isEmpty && foto.isEmpty && !soloChat && !modoMira && perModello == null && ImmaginiMira.richiesta(q)) {
      await _creaImmagine(a, q, testo == null);
      return;
    }
    final precedente = _ultimaImmagine;
    if (_modo == 'surrexi2' && allegati.isEmpty && foto.isEmpty && !soloChat && !modoMira && perModello == null &&
        precedente != null && (ImmaginiMira.rifai(q) ||
            (_msgs.isNotEmpty && !_msgs.last.io && _msgs.last.foto.isNotEmpty && ImmaginiMira.ritocco(q)))) {
      await _creaImmagine(a, q, testo == null, richiesta: ImmaginiMira.conCorrezione(precedente, q));
      return;
    }
    // «Avvisami quando il prezzo di https://… scende sotto 50 €»: il server la riapre ogni mezz'ora (15/12/2026).
    final sorveglia = _modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && allegati.isEmpty &&
            !a.prova && a.modello.sorvegliaAttiva
        ? SorvegliaPagina.leggi(q)
        : null;
    if (sorveglia != null) {
      await _sorvegliaPagina(a, sorveglia, q, testo == null);
      return;
    }
    // «Mettimi in calendario il dentista giovedì alle 15»: evento nel calendario del telefono, con conferma (15/12/2026).
    final evento = _modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && allegati.isEmpty &&
            (a.archivio.leggi(EventoCalendario.chiave) ?? '1') != '0'
        ? EventoCalendario.leggi(q)
        : null;
    if (evento != null) {
      await _aggiungiEvento(a, evento, q, testo == null);
      return;
    }
    // Scontrini → foglio spese (15/12/2026): foto + «aggiungilo alle spese»; «foglio spese in Excel» per averlo.
    if (_modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && !a.prova &&
        (a.archivio.leggi(FoglioSpese.chiave) ?? '1') != '0' &&
        ((foto.isNotEmpty && FoglioSpese.richiesta(q)) || (foto.isEmpty && allegati.isEmpty && FoglioSpese.esporta(q)))) {
      await _foglioSpese(a, q, foto, testo == null);
      return;
    }
    // «Compilalo»: Mira propone i valori dei campi del modulo PDF, tu confermi, il telefono lo riempie (15/12/2026).
    final modulo = _moduloPdf;
    if (modulo != null && _modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && !a.prova &&
        ModuloPdf.richiesta(q)) {
      await _compilaModulo(a, modulo, q, testo == null);
      return;
    }
    // Documento intero (15/12/2026): «traduci tutto in inglese» → file tradotto; «leggimelo» → voce.
    final docIntero = _modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && !a.prova
        ? (file ?? (allegati.isEmpty ? a.documento : null))
        : null;
    if (docIntero != null) {
      final lingua = (a.archivio.leggi(TraduciDocumento.chiave) ?? '1') != '0' ? TraduciDocumento.richiesta(q) : null;
      final esplicito = file != null || RegExp(r'documento|file|pdf|tutto|intero|libro', caseSensitive: false).hasMatch(q);
      if (lingua != null && esplicito) {
        await _traduciDocumento(a, docIntero, lingua, q, testo == null);
        return;
      }
      if ((a.archivio.leggi(AscoltaDocumento.chiave) ?? '1') != '0' && AscoltaDocumento.richiesta(q) && (file != null || esplicito)) {
        await _ascoltaDocumento(a, docIntero, q, testo == null);
        return;
      }
    }
    // «Il mio obiettivo è…» (15/12/2026): piano a tappe con una notifica il giorno di ogni tappa.
    if (_modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && allegati.isEmpty && !a.prova &&
        (a.archivio.leggi(Obiettivi.chiave) ?? '1') != '0' && Obiettivi.richiesta(q)) {
      await _nuovoObiettivo(a, q, testo == null);
      return;
    }
    // «Ricordami alle 18 di…»: notifica locale sul telefono, senza passare dal modello.
    // «Ogni mattina alle 7 dimmi le notizie»: compito programmato, la notifica fa partire Mira (15/12/2026).
    final promemoria = _modo == 'surrexi2' && allegati.isEmpty && foto.isEmpty && !soloChat && !modoMira && perModello == null
        ? RichiestaPromemoria.leggi(q) ?? RichiestaPromemoria.leggiCompito(q)
        : null;
    if (promemoria != null) {
      await _creaPromemoria(promemoria, q, testo == null);
      return;
    }
    // «Sul PC crea una cartella…»: Mira prepara le azioni, tu le approvi, il programma sul PC le fa (15/12/2026).
    if (_modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && foto.isEmpty && allegati.isEmpty && !a.prova &&
        AzioniPC.richiesta(q)) {
      await _fattiSulPC(a, q, testo == null);
      return;
    }
    // «Verifica questo documento con le fonti»: revisione con i passi del documento e le pagine web (15/12/2026).
    if (_modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && _ricercaWeb && a.modello.revisioneFonti && !a.prova &&
        !saltaRevisione && (usaDoc || estratti.isNotEmpty || foto.isNotEmpty) && RevisioneConFonti.richiesta(q)) {
      await _revisiona(a, q, usaDoc ? doc : null, estratti, foto, file, testo == null);
      return;
    }
    // «Fai una ricerca approfondita su…»: più ricerche, fino a 16 pagine, rapporto con fonti (15/12/2026).
    if (_modo == 'surrexi2' && perModello == null && !soloChat && !modoMira && _ricercaWeb && a.modello.ricercaApprofondita &&
        !a.prova && !saltaRevisione && !usaDoc && estratti.isEmpty && foto.isEmpty && allegati.isEmpty && RicercaApprofondita.richiesta(q)) {
      await _ricercaApprofondita(a, q, testo == null);
      return;
    }
    final formato = _modo == 'allusive' || foto.isNotEmpty || usaDoc || estratti.isNotEmpty || soloChat || modoMira ? null : FormatoDocumento.richiesto(q);
    if (formato != null) {
      await _creaDocumento(a, q, formato);
      return;
    }
    AzioneApp? app;
    if (_modo == 'surrexi2' && perModello == null && foto.isEmpty && file == null) {
      app = AzioneApp.riconosci(q);
      if (app != null && app.tipo == TipoApp.mappe) {
        await _apriMappe(q, app);
        return;
      }
      if (app != null) {
        perModello = app.perModello();
        UsoFunzioni.conta(a.archivio, 'app');
      } else if (CalendarioTelefono.attivo(a.archivio) && CalendarioTelefono.riguarda(q)) {
        final eventi = await CalendarioTelefono.eventi(q);
        if (!mounted || _occupata) return;
        if (eventi != null) {
          perModello = CalendarioTelefono.perModello(q, eventi);
          UsoFunzioni.conta(a.archivio, 'calendario');
        }
      }
    }
    final domanda = q;
    // Grafici (6/12/2026): con Mira, se si chiede un grafico, si chiede anche il blocco di dati da disegnare.
    // Analisi dati (15/12/2026): con un CSV o un Excel i conti li fa il telefono su tutte le righe
    // e Mira riceve i numeri esatti da spiegare e disegnare.
    var analisi = '';
    if (_modo == 'surrexi2' && perModello == null && !modoMira && (a.archivio.leggi(TabellaDati.chiave) ?? '1') != '0') {
      final chiede = TabellaDati.richiesta(domanda);
      for (final f in usaDoc ? [doc] : allegati) {
        final foglio = RegExp(r'\.(csv|tsv|xlsx|ods)$', caseSensitive: false).hasMatch(f.nome);
        if (!foglio && !chiede) continue;
        final tabelle = TabellaDati.leggi(f.testo);
        if (tabelle.isNotEmpty) analisi += TabellaDati.perDomanda(f.nome, tabelle);
      }
    }
    final grafico = _modo == 'surrexi2' && (Grafici.richiesto(domanda) || (analisi.isNotEmpty && TabellaDati.richiesta(domanda)));
    // Progetti (15/12/2026): istruzioni fisse e parti utili dei documenti della cartella.
    final cartella = _conv?.cartella ?? _cartellaNuova;
    final progetto = _modo == 'surrexi2' && perModello == null && !modoMira && cartella.isNotEmpty &&
            (a.archivio.leggi(Progetto.chiaveAttiva) ?? '1') != '0'
        ? Progetto.leggi(a.archivio, cartella).perDomanda(domanda, conDocumenti: !usaDoc && allegati.isEmpty)
        : '';
    final notaVideo = foto.isNotEmpty ? (_notaVideo ?? '') : '';
    _notaVideo = null;
    final chiesta = '$progetto$domanda$notaVideo$analisi${grafico ? Grafici.istruzione : ''}';
    final domandaModello = perModello ?? (usaDoc ? doc.perDomanda(chiesta) : AllegatiSurrexi2.domandaConFile(chiesta, estratti));
    final domandaVisibile = usaDoc
        ? '📎 ${doc.nome}\n$domanda'
        : estratti.isEmpty ? domanda : '${estratti.map((f) => '📎 ${f.nome}').join('\n')}\n$domanda';
    final sessione = _sessione;
    // Tempi visti dall'iPhone: dal tocco su Invia alla prima parola e alla fine.
    final cronometro = Stopwatch()..start();
    int? primaParola;
    final tastiera = _focus.hasFocus;
    await _lettore?.ferma();
    await _tts?.stop();
    if (_ascolto) await _fermaAscolto(invia: false);
    if (!mounted || sessione != _sessione) return;
    _vibra();
    if (testo == null) _ctl.clear();
    _imp?.salvaBozza('');
    final riguarda = foto.isEmpty && a.haFotoRecenti;
    if (file != null) a.allegaDocumento(file);
    setState(() {
      _fotoInAttesa.clear();
      _file2InAttesa.clear();
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domandaVisibile, foto: foto));
      _msgs.add(Msg(false,
          foto.isNotEmpty ? '$_nomeModo sta guardando la foto…' : (riguarda ? '$_nomeModo riguarda la foto…' : '$_nomeModo sta pensando…'),
          pensa: true));
    });
    // La tastiera resta aperta se lo era: si può scrivere subito il messaggio dopo.
    if (tastiera) _focus.requestFocus();
    _seguiRisposta = true;
    _giu();
    // Parla solo se chi usa l'app l'ha chiesto: altoparlante acceso o
    // conversazione a voce in corso.
    // Interprete: a voce i turni si alternano; la traduzione verso la lingua straniera
    // la legge la voce di Mira se parla quella lingua, altrimenti la voce dell'iPhone.
    final interprete = _modo == 'surrexi2' ? _modoMira.interprete : null;
    final versoStraniero = !(dettata && _modoMira.parlaAltro);
    if (interprete != null) {
      _modoMira.versoStraniero = versoStraniero;
      _modoMira.versoNoto = dettata;
      if (dettata) setState(() => _modoMira.parlaAltro = !_modoMira.parlaAltro);
    }
    final vuoleVoce = _voceAttiva || _conversazione;
    final conIPhone = interprete != null && vuoleVoce &&
        (!a.modello.voceDisponibile || (versoStraniero && !interprete.voceMira));
    // Senza la voce del pod legge la voce dell'iPhone (come promette il menu Risposte).
    final parla = vuoleVoce && !conIPhone;
    if (parla) await _lettore?.inizia(frasiIntere: _modo == 'surrexi2', telefono: !a.modello.voceDisponibile);
    // Streaming: la bolla si riempie mentre Surrexi scrive, e la voce legge
    // ogni frase appena è conclusa.
    if (sessione != _sessione) return;
    _ultimaVoce = null;
    var usate = <VocePersonale>[];
    final origine = _msgs.lastWhere((m)=>m.io);
    // Solo i messaggi dell'utente: un «per esempio» scritto da Mira non deve
    // bloccare una presentazione vera.
    final contestoProfilo = a.storia.reversed.where((t) => t.io).take(2).map((t) => t.testo).toList();
    var valutaProfilo = false;
    if (_modo == 'surrexi2' && !a.prova) {
      try {
        final modifica = personale && (testo == null || dettata) ? await a.personale.osserva(domanda, contesto: contestoProfilo) : null;
        if (!mounted || sessione != _sessione) return;
        // Dopo ogni risposta Mira valuta anche cosa ricordare del messaggio (memoria libera).
        valutaProfilo = personale && (testo == null || dettata) && a.personale.attiva;
        final pertinenti = a.personale.pertinenti(domanda);
        usate = [...pertinenti, for (final m in modifica?.tutte ?? const <ModificaPersonale>[]) if (!m.rimossa) ...[m.dopo, if (m.prima != null) m.prima!]];
        _msgs.lastWhere((m) => m.io).partiPersonali = MemoriaPersonale.intervalli(domandaVisibile, usate);
        _ultimaVoce = modifica != null ? modifica.tutte.singleOrNull?.dopo.id : pertinenti.singleOrNull?.id;
        if (modifica != null) {
          _avviso(_descriviMemoria(modifica), azione: SnackBarAction(label: 'Annulla', onPressed: () => a.personale.annulla(modifica)));
        }
      } catch (_) {
        _avviso('Memoria personale temporaneamente non disponibile.');
      }
    }
    if (!mounted || sessione != _sessione) return;
    a.modello.extraMira = _modo == 'surrexi2' ? _modoMira.corpo : null;
    // Mira naviga dal telefono (14/12/2026): la bolla dice cosa sta cercando e leggendo.
    a.modello.onRicerca = (stato) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        final i = _msgs.lastIndexWhere((x) => x.pensa);
        if (i >= 0) _msgs[i] = Msg(false, stato, pensa: true);
      });
    };
    final Risposta r;
    _rispostaInCorso = true;
    try {
      r = await a.rispondi(domandaModello,
          domandaPersonale: domanda,
          conversazione: _conv,
          foto: [for (final f in foto) 'data:image/jpeg;base64,${base64Encode(f)}'],
          lunghezza: lunghezza,
          onPensiero: _onPensiero(sessione),
          onPezzo: (finora) {
            if (sessione != _sessione) return;
            if (finora.trim().isNotEmpty) primaParola ??= cronometro.elapsedMilliseconds;
            _onPezzo(finora, parla);
          });
    } finally {
      _rispostaInCorso = false;
      a.modello.extraMira = null;
      a.modello.onRicerca = null;
    }
    if (sessione != _sessione) return;
    // La rete è caduta mentre partiva: il messaggio torna in coda invece dell'errore.
    if (accodabile && r.fonte != Fonte.modello && _senzaRete(r.motivo)) {
      _timerPezzo?.cancel();
      _timerPezzo = null;
      _pezzoInAttesa = null;
      await _lettore?.ferma();
      if (!mounted) return;
      setState(() {
        _msgs.removeWhere((m) => m.pensa || m.inDiretta);
        _msgs.remove(origine);
        _occupata = false;
        _offline = true;
      });
      await _mettiInCoda(q, inTesta: _svuotando);
      return;
    }
    await _dopoRisposta(r, domandaVisibile, parla, personali: usate,
        ms: cronometro.elapsedMilliseconds, msPrima: primaParola ?? cronometro.elapsedMilliseconds,
        primaDiAscoltare: conIPhone && r.fonte == Fonte.modello
            ? () => parlaConIPhone(_tts ??= FlutterTts(), r.testo,
                (dettata ? versoStraniero : !sembraItaliano(r.testo)) ? interprete.tts : 'it-IT')
            : null);
    if (app != null && r.fonte == Fonte.modello && mounted && _msgs.isNotEmpty && !_msgs.last.io) {
      setState(() => _azioniApp[_msgs.last] = app!);
    }
    bool valida() => mounted && sessione == _sessione && !a.prova &&
        _msgs.where((m)=>m.io).lastOrNull == origine;
    if (valutaProfilo && valida() && r.fonte == Fonte.modello) {
      try {
        final cambi = await a.personale.osservaLibera(domanda, a.modello.estraiRicordi,
            valida, contesto: contestoProfilo);
        if (cambi == null || !valida()) return;
        final voci = [...usate, for (final m in cambi.tutte) if (!m.rimossa) m.dopo];
        origine.partiPersonali = MemoriaPersonale.intervalli(origine.testo,voci);
        final risposta = _msgs.last;
        if (!risposta.io) risposta.partiPersonali = MemoriaPersonale.intervalli(risposta.testo,voci);
        _ultimaVoce = cambi.tutte.singleOrNull?.dopo.id;
        // Contraddizioni gentili (15/12/2026): se il messaggio cambia un ricordo, Mira lo dice in chat.
        final nota = (a.archivio.leggi(MemoriaPersonale.chiaveContraddizioni) ?? '1') != '0'
            ? MemoriaPersonale.notaContraddizione(cambi)
            : null;
        if (nota != null && mounted) setState(() => _msgs.add(Msg(false, nota)));
        _salvaConversazione();
        _avviso(_descriviMemoria(cambi),
            azione:SnackBarAction(label:'Annulla',onPressed:()=>a.personale.annulla(cambi)));
      } catch (_) { /* La risposta della chat è già stata consegnata. */ }
    }
  }

  /// Mira sul PC: piano di azioni da Mira, approvazione qui, esecuzione sul PC e esiti in chat.
  Future<void> _fattiSulPC(Surrexi a, String q, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    void stato(String t) {
      if (!mounted || sessione != _sessione) return;
      // Il messaggio precedente di Mira serve per «crealo sul pc», «la 8» (15/12/2026).
    final prec = _msgs.lastWhere((m) => !m.io && !m.pensa && m.testo.trim().isNotEmpty, orElse: () => Msg(false, ''));
    setState(() {
        final i = _msgs.lastIndexWhere((m) => m.pensa);
        if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
      });
    }

    void fine(String esito) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        _msgs.removeWhere((m) => m.pensa);
        _msgs.add(Msg(false, esito));
        _occupata = false;
      });
      a.ricordaScambio(q, esito);
      _salvaConversazione();
      _giu();
    }

    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, q));
      _msgs.add(Msg(false, '$_nomeModo prepara le azioni per il PC…', pensa: true));
    });
    _giu();
    // Mai «fatto» a parole: se il PC non può ricevere le azioni, lo si dice subito.
    if (!a.modello.pcAttivo) {
      fine('Non ho fatto niente sul PC: «Mira sul PC» è spento in Strumenti di Mira. Accendilo lì, poi chiedimelo di nuovo.');
      return;
    }
    try {
      final st = await a.modello.pcStato();
      final pcs = [for (final p in (st['collegati'] as List? ?? const [])) if (p is Map) p];
      if (pcs.isEmpty) {
        fine('Non ho fatto niente sul PC: nessun PC è collegato. Apri Strumenti di Mira › Mira sul PC, scarica MiraPC.exe '
            'e collegalo con il codice di 6 cifre, poi chiedimelo di nuovo.');
        return;
      }
      if (!pcs.any((p) => p['acceso'] == true)) {
        fine('Non ho fatto niente sul PC: il PC «${pcs.last['nome']}» è collegato ma non risponde da più di un minuto. '
            'Accendilo e apri il programma Mira sul PC (MiraPC.exe), poi chiedimelo di nuovo.');
        return;
      }
    } catch (_) {/* stato non leggibile: le azioni dicono comunque se il PC le ha fatte */}
    if (!mounted || sessione != _sessione) return;
    ({List<ComandoPC> azioni, String? domanda}) piano;
    try {
      piano = AzioniPC.leggiPiano(await a.modello.chiediMira(AzioniPC.domandaPiano(q, precedente: prec.testo),
          maxToken: 3000, temperatura: 0.2, attesa: const Duration(seconds: 90)));
    } catch (_) {
      fine('Non riesco a preparare le azioni per il PC adesso: Mira non risponde. Riprova tra poco.');
      return;
    }
    if (!mounted || sessione != _sessione) return;
    if (piano.azioni.isEmpty) {
      fine(piano.domanda ?? 'Non ho capito cosa fare sul PC: dimmelo con altre parole (per esempio «sul PC apri Excel»).');
      return;
    }
    // File lunghi (codice, giochi, documenti): Mira li scrive a parte, in streaming e a più riprese,
    // perché nel piano non ci stanno (prima: JSON troncato e «Non ho capito»).
    for (var i = 0; i < piano.azioni.length; i++) {
      final c = piano.azioni[i];
      if (c.genera.isEmpty) continue;
      final nome = c.percorso.split(RegExp(r'[\\/]')).last;
      var testo = '';
      var completo = false;
      try {
        for (var parte = 1; parte <= 5 && !completo; parte++) {
          final prima = testo;
          final pezzo = await a.modello.chiediMiraFlusso(
              parte == 1 ? AzioniPC.domandaContenuto(c, q) : AzioniPC.domandaContinua(c, testo),
              onPezzo: (t) => stato('Mira scrive $nome: ${prima.length + t.length} caratteri…'));
          if (!mounted || sessione != _sessione || a.modello.interrotta) return;
          testo = parte == 1 ? AzioniPC.pulisciContenuto(pezzo) : AzioniPC.unisci(testo, pezzo);
          completo = AzioniPC.finito(c.percorso, testo, pezzo.length);
        }
      } catch (e) {
        fine('Non ho fatto niente sul PC: non sono riuscita a scrivere $nome ($e). Riprova tra poco.');
        return;
      }
      if (testo.trim().isEmpty) {
        fine('Non ho fatto niente sul PC: il file $nome è venuto vuoto. Riprova.');
        return;
      }
      piano.azioni[i] = c.conContenuto(testo);
      if (!completo) _avviso('$nome è molto lungo: potrebbe essere incompleto, controllalo prima di usarlo.');
    }
    if (!mounted || sessione != _sessione) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Fai sul PC', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Mira manderà queste azioni al PC. Quelle con ⚠︎ chiedono anche la tua conferma sul PC.'),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final x in piano.azioni)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text(x.delicata ? '⚠︎' : '•', style: const TextStyle(fontSize: 18)),
                    title: Text(x.descrizione, maxLines: 3, overflow: TextOverflow.ellipsis),
                    subtitle: x.spiegazione.isEmpty && x.azione != 'esegui'
                        ? null
                        : Text(x.azione == 'esegui' ? x.script : x.spiegazione, maxLines: 8, overflow: TextOverflow.ellipsis,
                            style: x.azione == 'esegui' ? const TextStyle(fontFamily: 'Menlo', fontSize: 12) : null),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla'))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton.icon(onPressed: () => Navigator.pop(c, true), icon: const Icon(Icons.send), label: const Text('Invia al PC'))),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || sessione != _sessione) return;
    if (ok != true) {
      fine('Va bene, non ho mandato nulla al PC.');
      return;
    }
    final righe = <String>[];
    var fatte = 0;
    for (var i = 0; i < piano.azioni.length; i++) {
      final c = piano.azioni[i];
      stato('Sul PC: ${c.descrizione} (${i + 1} di ${piano.azioni.length})…');
      try {
        final id = await a.modello.pcComando(c);
        var s = 'in_attesa';
        var output = '';
        // Fino a 3 minuti: le azioni delicate aspettano il «Sì» sul PC.
        final limite = DateTime.now().add(const Duration(minutes: 3));
        while (DateTime.now().isBefore(limite) && (s == 'in_attesa' || s == 'preso')) {
          await Future<void>.delayed(const Duration(seconds: 2));
          if (!mounted) return;
          try {
            final e = await a.modello.pcEsito(id);
            s = '${e['stato']}';
            output = '${e['output'] ?? ''}';
            if (s == 'preso' && c.delicata) stato('Sul PC: aspetto la tua conferma per «${c.descrizione}»…');
          } catch (_) {}
        }
        righe.add(AzioniPC.esito(c, s, output));
        if (s == 'fatto') fatte++;
        // Se un'azione non va, le successive (che spesso dipendono da lei) non partono.
        if (s != 'fatto') {
          if (i < piano.azioni.length - 1) righe.add('Mi sono fermata qui: le altre ${piano.azioni.length - i - 1} azioni non le ho mandate.');
          break;
        }
      } catch (e) {
        righe.add('✗ ${c.descrizione} — $e');
        break;
      }
    }
    fine('${AzioniPC.titoloEsito(fatte, piano.azioni.length)}\n${righe.join('\n')}');
  }

  /// Revisione con fonti: Mira sceglie i dati del documento (o della foto), il telefono li cerca sul web,
  /// poi la risposta dice per ogni dato se è confermato, con il passo «📎» del documento e le pagine [n].
  Future<void> _revisiona(Surrexi a, String q, DocumentoLungo? doc, List<({String nome, String testo, bool troncato})> estratti,
      List<Uint8List> foto, DocumentoLungo? file, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    final nome = doc?.nome ??
        (estratti.isNotEmpty ? estratti.map((e) => e.nome).join(', ') : (foto.length == 1 ? 'la foto' : 'le foto'));
    void stato(String t) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        final i = _msgs.lastIndexWhere((m) => m.pensa);
        if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
      });
    }

    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _fotoInAttesa.clear();
      _file2InAttesa.clear();
      _msgs.add(Msg(false, '$_nomeModo legge ${foto.isEmpty ? 'il documento' : 'la foto'} e sceglie i dati da verificare…', pensa: true));
    });
    _giu();
    if (file != null) a.allegaDocumento(file);
    String? finale;
    try {
      var testo = doc?.testo ?? estratti.map((e) => '${e.nome}\n${e.testo}').join('\n\n');
      if (foto.isNotEmpty) {
        final letti = <String>[];
        for (var i = 0; i < foto.length; i++) {
          stato('$_nomeModo legge il testo della foto${foto.length > 1 ? ' ${i + 1} di ${foto.length}' : ''}…');
          letti.add(await a.modello.chiedi([
            Turno(true, RevisioneConFonti.istruzioneFoto, ['data:image/jpeg;base64,${base64Encode(AllegatiSurrexi2.preparaFoto(foto[i]))}'])
          ], maxToken: 1500, personalita: 'surrexi2'));
          if (!mounted || sessione != _sessione) return;
        }
        testo = letti.join('\n\n');
      }
      a.modello.onRicerca = stato;
      stato('$_nomeModo sceglie i dati da verificare…');
      finale = await a.modello.preparaRevisione(nome, testo, q, foto: foto.isNotEmpty);
    } catch (_) {
      finale = null;
    } finally {
      a.modello.onRicerca = null;
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _occupata = false;
    });
    if (finale == null) {
      // Niente da verificare sul web (o Mira non raggiungibile): risposta normale con gli allegati.
      _avviso('Non ho trovato dati da verificare sul web: rispondo usando solo il contenuto.');
      setState(() {
        _fotoInAttesa.addAll(foto);
        if (doc == null) _file2InAttesa.addAll([for (final e in estratti) DocumentoLungo(e.nome, e.testo)]);
      });
      _saltaRevisione = true;
      await _invia(q, null, false, doc != null);
      return;
    }
    // Il documento singolo resta attivo nella chat (domande dopo); gli altri si citano solo con il nome.
    await _invia(doc != null ? q : '${foto.isEmpty ? '📎' : '📷'} $nome\n$q', null, false, doc != null, false, finale);
  }

  Future<void> _ricercaApprofondita(Surrexi a, String q, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    void stato(String t) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        final i = _msgs.lastIndexWhere((m) => m.pensa);
        if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
      });
    }

    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(false, '$_nomeModo prepara le ricerche…', pensa: true));
    });
    _giu();
    String? finale;
    try {
      a.modello.onRicerca = stato;
      finale = await a.modello.preparaRicercaApprofondita(q);
    } catch (_) {
      finale = null;
    } finally {
      a.modello.onRicerca = null;
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _occupata = false;
    });
    if (finale == null) {
      _avviso('La ricerca approfondita non è riuscita: rispondo con una ricerca normale.');
      _saltaRevisione = true;
    }
    await _invia(q, null, false, false, false, finale);
  }

  Future<void> _compilaModulo(
      Surrexi a, ({String nome, Uint8List byte, List<CampoModulo> campi}) m, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _file2InAttesa.clear();
      _msgs.add(Msg(true, '📎 ${m.nome}\n$domanda'));
      _msgs.add(Msg(false, '$_nomeModo prepara i valori dei ${m.campi.length} campi…', pensa: true));
    });
    _giu();
    final oggi = DateTime.now();
    final ricordi = a.personale.attiva ? [for (final v in a.personale.voci) if (!v.scadutaIl(oggi)) v.testo] : const <String>[];
    // Anche quello scritto prima in questa chat (es. «il mio codice fiscale è…»).
    final scritto = [for (final x in _msgs.where((x) => x.io).toList().reversed.take(6)) x.testo].reversed.join('\n');
    ({Map<String, String> valori, List<String> mancano})? r;
    String? errore;
    try {
      r = ModuloPdf.leggi(
          await a.modello.chiediMira(ModuloPdf.domanda(m.campi, ricordi, scritto), maxToken: 2000, temperatura: 0, attesa: const Duration(seconds: 90)),
          m.campi);
    } catch (e) {
      errore = '$e';
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((x) => x.pensa);
      _occupata = false;
    });
    String esito;
    String? allegato;
    if (r == null || r.valori.isEmpty) {
      esito = errore != null
          ? 'Non sono riuscita a preparare il modulo: $errore'
          : 'Non so ancora niente per riempire questi campi: ${m.campi.take(15).map((c) => c.nome).join(', ')}. '
              'Scrivimi i dati (per esempio «nome Mario Rossi, nato a Roma il 3/4/1980») e poi «compilalo».';
    } else {
      final valori = r.valori;
      final mancano = r.mancano;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Controlla prima di compilare'),
          content: SingleChildScrollView(
            child: Text([
              for (final e in valori.entries) '${e.key}: ${e.value == 'true' ? 'sì' : e.value == 'false' ? 'no' : e.value}',
              if (mancano.isNotEmpty) '\nLascio vuoti: ${mancano.take(20).join(', ')}',
            ].join('\n')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Compila')),
          ],
        ),
      );
      if (ok != true) {
        esito = 'Va bene, non ho compilato niente. Scrivimi cosa cambiare e poi «compilalo».';
      } else {
        try {
          final pdf = ModuliPdf.compila(m.byte, valori);
          allegato = await DocumentiChat.salva(DocumentoGenerato(m.nome.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), ' (compilato).pdf'), pdf));
          esito = 'Ho compilato ${valori.length} campi di «${m.nome}». '
              '${mancano.isEmpty ? '' : 'Ho lasciato vuoti: ${mancano.take(20).join(', ')}. '}'
              'Controllalo prima di inviarlo o firmarlo: i campi restano modificabili.';
        } catch (e) {
          esito = 'Non sono riuscita a riempire il PDF: $e';
        }
      }
    }
    if (!mounted || sessione != _sessione) return;
    setState(() => _msgs.add(Msg(false, esito, documento: allegato)));
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  Future<void> _traduciDocumento(Surrexi a, DocumentoLungo doc, String lingua, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    var blocchi = TraduciDocumento.blocchi(doc.testo);
    final tagliato = blocchi.length > TraduciDocumento.massimoBlocchi;
    if (tagliato) blocchi = blocchi.sublist(0, TraduciDocumento.massimoBlocchi);
    void stato(String t) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        final i = _msgs.lastIndexWhere((m) => m.pensa);
        if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
      });
    }

    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _file2InAttesa.clear();
      _msgs.add(Msg(true, '📎 ${doc.nome}\n$domanda'));
      _msgs.add(Msg(false, '$_nomeModo traduce in $lingua…', pensa: true));
    });
    a.allegaDocumento(doc);
    _giu();
    final tradotti = <String>[];
    String esito;
    String? allegato;
    try {
      for (var i = 0; i < blocchi.length; i++) {
        stato('$_nomeModo traduce in $lingua: parte ${i + 1} di ${blocchi.length}…');
        tradotti.add(Canvas.pulisci(await a.modello.chiediMira(TraduciDocumento.domanda(lingua, blocchi[i], i + 1, blocchi.length),
            maxToken: 3000, temperatura: 0.2, attesa: const Duration(seconds: 150))));
        if (!mounted || sessione != _sessione) return;
      }
      final paragrafi = [
        for (final t in tradotti) ...t.split(RegExp(r'\n\s*\n')).map((x) => x.trim()).where((x) => x.isNotEmpty),
      ];
      final f = await DocumentiChat.genera(FormatoDocumento.word,
          {'titolo': TraduciDocumento.nomeFile(doc.nome, lingua), 'paragrafi': paragrafi.take(400).toList()});
      allegato = await DocumentiChat.salva(f);
      esito = 'Ecco «${doc.nome}» tradotto in $lingua (${blocchi.length} parti).'
          '${tagliato ? ' Il documento era molto lungo: ho tradotto le prime ${TraduciDocumento.massimoBlocchi} parti; dimmi se vuoi il resto.' : ''}';
    } catch (e) {
      esito = tradotti.isEmpty
          ? 'Non sono riuscita a tradurre il documento: $e'
          : 'Mi sono fermata alla parte ${tradotti.length + 1} di ${blocchi.length}: $e';
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: allegato));
      _occupata = false;
    });
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  /// «Leggimelo»: la voce del telefono legge tutto il documento; il tasto 🔊 della bolla lo ferma.
  Future<void> _ascoltaDocumento(Surrexi a, DocumentoLungo doc, String domanda, bool svuota) async {
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    final testo = AscoltaDocumento.perVoce(doc.testo);
    final m = Msg(false, '🔊 Ti leggo «${doc.nome}» (circa ${AscoltaDocumento.minuti(testo)} minuti). '
        'Tocca «Ascolta» qui sotto per fermare.');
    setState(() {
      _file2InAttesa.clear();
      _msgs.add(Msg(true, '📎 ${doc.nome}\n$domanda'));
      _msgs.add(m);
    });
    a.allegaDocumento(doc);
    _salvaConversazione();
    _giu();
    final l = _lettore;
    if (l == null) return;
    await _tts?.stop();
    await l.ferma();
    if (!mounted) return;
    setState(() => _inLettura = m);
    await l.leggi(testo, frasiIntere: true, telefono: true);
    if (identical(_inLettura, m) && mounted) setState(() => _inLettura = null);
  }

  Future<void> _foglioSpese(Surrexi a, String domanda, List<Uint8List> foto, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    final f = FoglioSpese(a.archivio);
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _fotoInAttesa.clear();
      _msgs.add(Msg(true, foto.isEmpty ? domanda : '📷 ${foto.length == 1 ? 'scontrino' : '${foto.length} scontrini'}\n$domanda'));
      _msgs.add(Msg(false, foto.isEmpty ? '$_nomeModo prepara il foglio spese…' : '$_nomeModo legge lo scontrino…', pensa: true));
    });
    _giu();
    String esito;
    String? allegato;
    final adesso = DateTime.now();
    try {
      if (foto.isEmpty) {
        if (f.spese.isEmpty) {
          esito = 'Il foglio spese è vuoto: mandami la foto di uno scontrino e scrivi «aggiungilo alle spese».';
        } else {
          final file = await DocumentiChat.genera(FormatoDocumento.excel, f.perExcel());
          allegato = await DocumentiChat.salva(file);
          esito = 'Ecco il foglio spese: ${f.spese.length} scontrini, con i fogli Scontrini, Voci e Per mese. '
              'Questo mese: ${FoglioSpese.euro(f.totaleMese(adesso))}.';
        }
      } else {
        final aggiunte = <Spesa>[];
        var illeggibili = 0;
        for (final x in foto) {
          final r = await a.modello.chiedi([
            Turno(true, FoglioSpese.istruzioneFoto(adesso), ['data:image/jpeg;base64,${base64Encode(x)}'])
          ], maxToken: 1200, personalita: 'surrexi2');
          final sp = FoglioSpese.leggi(r, adesso);
          if (sp == null) {
            illeggibili++;
          } else {
            await f.aggiungi(sp);
            aggiunte.add(sp);
          }
          if (!mounted || sessione != _sessione) return;
        }
        esito = aggiunte.isEmpty
            ? 'Non riesco a leggere ${foto.length == 1 ? 'lo scontrino' : 'gli scontrini'}: prova con una foto più dritta e nitida.'
            : '${f.conferma(aggiunte, adesso)}${illeggibili > 0 ? ' ($illeggibili foto non lette.)' : ''}';
      }
    } catch (e) {
      esito = 'Non sono riuscita a completare il foglio spese: $e';
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: allegato));
      _occupata = false;
    });
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  Future<void> _nuovoObiettivo(Surrexi a, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
      _msgs.add(Msg(false, '$_nomeModo divide l’obiettivo in tappe…', pensa: true));
    });
    _giu();
    final oggi = DateTime.now();
    String esito;
    try {
      final o = Obiettivi.leggiPiano(
          await a.modello.chiediMira(Obiettivi.domandaPiano(domanda, oggi), maxToken: 900, temperatura: 0.3, attesa: const Duration(seconds: 60)),
          oggi);
      if (o == null) {
        esito = 'Non sono riuscita a preparare le tappe: riprova dicendomi anche entro quando vuoi arrivarci.';
      } else {
        await Obiettivi(a.archivio).aggiungi(o);
        String? problema;
        for (final t in o.tappe) {
          final quando = DateTime(t.entro.year, t.entro.month, t.entro.day, 18);
          if (!quando.isAfter(oggi)) continue;
          problema ??= await PromemoriaLocali.programma(RichiestaPromemoria(quando, Obiettivi.compito(o, t), compito: true));
        }
        esito = '${Obiettivi.conferma(o)}${problema == null ? '' : '\n\n$problema'}';
      }
    } catch (e) {
      esito = 'Non sono riuscita a preparare le tappe: $e';
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito));
      _occupata = false;
    });
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  Future<void> _aggiungiEvento(Surrexi a, EventoCalendario e, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    setState(() {
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
    });
    _giu();
    final adesso = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Calendario'),
        content: Text(e.domanda(adesso)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Aggiungi')),
        ],
      ),
    );
    String esito;
    if (ok != true) {
      esito = 'Va bene, non ho aggiunto niente al calendario.';
    } else {
      try {
        esito = e.fatto(adesso, await CalendarioTelefono.aggiungi(e));
      } catch (err) {
        esito = 'Non sono riuscita ad aggiungerlo: $err';
      }
    }
    if (!mounted || sessione != _sessione) return;
    setState(() => _msgs.add(Msg(false, esito)));
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  Future<void> _sorvegliaPagina(Surrexi a, SorvegliaPagina p, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
      _msgs.add(Msg(false, '$_nomeModo apre la pagina per la prima volta…', pensa: true));
    });
    _giu();
    String esito;
    try {
      final j = await a.modello.sorvegliaAggiungi(p);
      esito = p.conferma('${j['titolo'] ?? ''}', (j['stato'] as Map?)?.cast<String, dynamic>() ?? const {});
    } catch (e) {
      esito = 'Non sono riuscita a sorvegliare la pagina: $e';
    }
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito));
      _occupata = false;
    });
    a.ricordaScambio(domanda, esito);
    _salvaConversazione();
    _giu();
  }

  Future<void> _creaPromemoria(RichiestaPromemoria r, String domanda, bool svuota) async {
    final sessione = _sessione;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
    });
    _giu();
    // «Ricordami domani alle 10 di riprendere questo lavoro»: la notifica riapre questa chat (15/12/2026).
    var legata = false;
    if (!r.compito && (RichiestaPromemoria.riguardaQuestaChat(r.testo) || RichiestaPromemoria.riguardaQuestaChat(domanda))) {
      if (_conv == null) await _salvaConversazione();
      final c = _conv;
      if (c != null && _msgs.length > 1) {
        r = r.perChat(c.id, c.titolo);
        legata = true;
      }
    }
    final errore = await PromemoriaLocali.programma(r);
    if (!mounted) return;
    setState(() {
      _occupata = false;
      if (sessione == _sessione) {
        _msgs.add(Msg(false, errore ??
            (r.compito ? r.confermaCompito(DateTime.now()) : legata ? r.confermaConChat(DateTime.now()) : r.conferma(DateTime.now()))));
      }
    });
    if (sessione != _sessione) return;
    _salvaConversazione();
    _giu();
  }

  /// Messaggio in basso dopo un cambiamento della memoria personale.
  String _descriviMemoria(ModificaPersonale m) {
    final salvate = [for (final x in m.tutte) if (!x.rimossa) x.dopo.testo];
    final tolte = [for (final x in m.tutte) if (x.rimossa) x.dopo.testo];
    return [
      if (salvate.isNotEmpty) 'Memoria personale · ${salvate.join(" · ")}',
      if (tolte.isNotEmpty) 'Dimenticato · ${tolte.join(" · ")}',
    ].join('\n');
  }

  /// Crea il file chiesto in chat (Excel, Word, PDF, PowerPoint, calendario,
  /// codice…): Mira prepara il contenuto, il telefono costruisce il file.
  /// Mette un risultato (video, immagine o il suo errore) in una chat salvata che ora non è aperta.
  Future<void> _consegnaAltrove(String convId, String esito, {String? documento, int foto = 0}) async {
    final a = _surrexi;
    if (a == null || convId.isEmpty) return;
    if (mounted && _conv?.id == convId) {
      setState(() => _msgs.add(Msg(false, esito, documento: documento, fotoSalvate: foto)));
      await _salvaConversazione();
      _giu();
      return;
    }
    final c = a.conversazioni.leggi(convId);
    if (c == null) return;
    c.messaggi.add(MessaggioSalvato(false, esito, documento: documento, foto: foto));
    c.aggiornata = DateTime.now().millisecondsSinceEpoch;
    await a.conversazioni.salva(c);
    if (mounted && documento != null) _avviso('È pronto ${esito.contains('video') ? 'il video' : 'l’immagine'} che avevi chiesto: lo trovi nella sua chat.');
  }

  /// 7/12/2026: video e immagini chiesti prima che l'app si chiudesse. Il server li tiene in coda:
  /// si riprendono con lo stesso numero e il risultato arriva nella chat dove erano stati chiesti.
  void _riprendiLavori() {
    final a = _surrexi;
    if (a == null || a.prova) return;
    final lavori = LavoriInAttesa.elenco(a.archivio).where((l) => !_lavoriSeguiti.contains(l.lavoro)).toList();
    if (lavori.isEmpty) return;
    final video = lavori.where((l) => l.tipo == 'video').length;
    _avviso(video > 0
        ? 'Sto ancora preparando ${video == 1 ? 'il video' : '$video video'} che avevi chiesto: arriverà nella sua chat.'
        : 'Sto ancora preparando l’immagine che avevi chiesto: arriverà nella sua chat.');
    for (final l in lavori) {
      _lavoriSeguiti.add(l.lavoro);
      _riprendiLavoro(a, l);
    }
  }

  Future<void> _riprendiLavoro(Surrexi a, LavoroInAttesa l) async {
    final ora = DateTime.now();
    String due(int v) => v.toString().padLeft(2, '0');
    final data = '${ora.year}-${due(ora.month)}-${due(ora.day)} ${due(ora.hour)}.${due(ora.minute)}';
    String esito;
    String? allegato;
    var foto = 0;
    var inCorso = false;
    try {
      if (l.tipo == 'video') {
        final mp4 = await a.modello.videoMira(l.domanda, lavoro: l.lavoro);
        allegato = await DocumentiChat.salva(DocumentoGenerato('Video Mira $data.mp4', mp4));
        esito = 'Ecco il video. Tocca per farlo partire.';
        if (a.modello.controllaProdotti) esito += '\n${ControlloVideo.nota(mp4)}';
      } else {
        final r = await a.modello.immagineMira(l.domanda, lavoro: l.lavoro);
        allegato = await DocumentiChat.salva(DocumentoGenerato('Immagine Mira $data.jpg', r.jpeg));
        foto = 1;
        esito = 'Ecco l’immagine. Tocca per ingrandirla.';
      }
    } catch (e) {
      esito = e is String ? e : 'Non sono riuscita a finire ${l.tipo == 'video' ? 'il video' : 'l’immagine'}. Riprova tra poco.';
      inCorso = esito.startsWith('Il video è ancora') || esito.startsWith('L’immagine è ancora');
    }
    if (inCorso) {
      _lavoriSeguiti.remove(l.lavoro); // si riprova alla prossima apertura
      return;
    }
    await LavoriInAttesa.togli(a.archivio, l.lavoro);
    await _consegnaAltrove(l.conversazione, esito, documento: allegato, foto: foto);
  }

  Future<void> _creaImmagine(Surrexi a, String domanda, bool svuota, {String? richiesta}) async {
    final sessione = _sessione;
    await _lettore?.ferma();
    await _tts?.stop();
    if (_ascolto) await _fermaAscolto(invia: false);
    if (!mounted || sessione != _sessione) return;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
      _msgs.add(Msg(false, '$_nomeModo sta disegnando…', pensa: true));
    });
    _giu();
    // La chat si salva subito: se l'app si chiude, l'immagine in coda torna in questa chat.
    await _salvaConversazione();
    final convId = _conv?.id ?? '';
    String? lavoro;
    String esito;
    Uint8List? jpeg;
    String? allegato;
    String? descrizione;
    try {
      final r = await a.modello.immagineMira(richiesta ?? domanda, onLavoro: (id) {
        lavoro = id;
        _lavoriSeguiti.add(id);
        LavoriInAttesa.aggiungi(a.archivio,
            LavoroInAttesa('immagine', id, domanda, convId, DateTime.now().millisecondsSinceEpoch));
      }, inCoda: (davanti) {
        if (!mounted || sessione != _sessione) return;
        setState(() {
          final i = _msgs.lastIndexWhere((m) => m.pensa);
          if (i >= 0) _msgs[i] = Msg(false, 'La GPU è occupata: l’immagine è in coda${davanti > 0 ? ' ($davanti prima)' : ''}…', pensa: true);
        });
      });
      jpeg = r.jpeg;
      descrizione = r.prompt;
      if (sessione == _sessione) _ultimaImmagine = (richiesta ?? domanda).length > 1200 ? domanda : (richiesta ?? domanda);
      var nota = '';
      var img = r.jpeg;
      // Mira guarda l'immagine appena fatta prima di dire «ecco» (14/12/2026): se manca
      // qualcosa la rifà una volta, altrimenti lo dice.
      if (a.modello.controllaProdotti) {
        void stato(String t) {
          if (!mounted || sessione != _sessione) return;
          setState(() {
            final i = _msgs.lastIndexWhere((m) => m.pensa);
            if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
          });
        }
        stato('$_nomeModo ricontrolla l’immagine…');
        final base = richiesta ?? domanda;
        final e1 = await a.modello.controllaImmagine(domanda, descrizione, img);
        if (e1 == null) {
          nota = '';
        } else if (e1.ok) {
          nota = '\n${ControlloProdotti.notaImmagineOk(e1)}';
        } else {
          stato('Nell’immagine non va tutto (${e1.problemi.first}): la rifaccio…');
          try {
            final r2 = await a.modello.immagineMira('$base\nModifica richiesta: ${ControlloProdotti.correzioneImmagine(e1.problemi)}');
            final e2 = await a.modello.controllaImmagine(domanda, r2.prompt, r2.jpeg);
            if (e2 != null && e2.ok) {
              img = r2.jpeg;
              descrizione = r2.prompt;
              nota = '\nAll’inizio non andava tutto (${e1.problemi.take(2).join('; ')}): l’ho rifatta e ora l’ho ricontrollata.';
            } else if (e2 == null || e2.problemi.length <= e1.problemi.length) {
              img = r2.jpeg;
              descrizione = r2.prompt;
              nota = '\n${ControlloProdotti.dichiara(e2?.problemi ?? e1.problemi, immagine: true)}';
            } else {
              nota = '\n${ControlloProdotti.dichiara(e1.problemi, immagine: true)}';
            }
          } catch (_) {
            nota = '\n${ControlloProdotti.dichiara(e1.problemi, immagine: true)}';
          }
        }
      }
      jpeg = img;
      final ora = DateTime.now();
      String due(int v) => v.toString().padLeft(2, '0');
      allegato = await DocumentiChat.salva(DocumentoGenerato(
          'Immagine Mira ${ora.year}-${due(ora.month)}-${due(ora.day)} ${due(ora.hour)}.${due(ora.minute)}.jpg', jpeg));
      esito = 'Ecco l’immagine. Tocca per ingrandirla.$nota';
    } catch (e) {
      esito = e is String ? e : 'Non sono riuscita a creare l’immagine. Riprova tra poco.';
    }
    final inCorso = jpeg == null && esito.startsWith('L’immagine è ancora in coda');
    if (lavoro != null && !inCorso) await LavoriInAttesa.togli(a.archivio, lavoro!);
    if (!mounted || sessione != _sessione) {
      // Chat cambiata nel frattempo: l'immagine va comunque nella sua chat.
      if (!inCorso) await _consegnaAltrove(convId, esito, documento: allegato, foto: jpeg == null ? 0 : 1);
      return;
    }
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, foto: jpeg == null ? const [] : [jpeg], documento: allegato));
      _occupata = false;
    });
    // Con la descrizione usata Mira vede se manca un dettaglio (la neve, 6/12/2026) e propone di rifarla.
    a.ricordaScambio(domanda, allegato == null ? esito
        : '[Ho creato l’immagine e l’ho mostrata qui in chat, con il tasto «Salva o condividi». '
            'Descrizione usata per disegnarla: ${(descrizione ?? domanda).length > 600 ? (descrizione ?? domanda).substring(0, 600) : descrizione ?? domanda}]');
    _vibra('click');
    _salvaConversazione();
    _giu();
  }

  /// Video chiesto in chat: il server lo mette in coda sulla macchina e lo prepara quando Mira è libera.
  Future<void> _creaVideo(Surrexi a, String domanda, Uint8List? foto, bool svuota) async {
    final sessione = _sessione;
    await _lettore?.ferma();
    await _tts?.stop();
    if (_ascolto) await _fermaAscolto(invia: false);
    if (!mounted || sessione != _sessione) return;
    if (svuota) _ctl.clear();
    _imp?.salvaBozza('');
    _vibra();
    setState(() {
      if (foto != null) _fotoInAttesa.clear();
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda, foto: foto == null ? const [] : [foto]));
      _msgs.add(Msg(false, '$_nomeModo sta preparando il video (ci vuole qualche minuto)…', pensa: true));
    });
    _giu();
    // La chat si salva subito: se l'app si chiude, il video in coda torna in questa chat.
    await _salvaConversazione();
    final convId = _conv?.id ?? '';
    String? lavoro;
    String esito;
    String? allegato;
    try {
      final mp4 = await a.modello.videoMira(domanda, foto: foto, verticale: VideoMira.verticale(domanda),
          onLavoro: (id) {
        lavoro = id;
        _lavoriSeguiti.add(id);
        LavoriInAttesa.aggiungi(a.archivio,
            LavoroInAttesa('video', id, domanda, convId, DateTime.now().millisecondsSinceEpoch));
      }, avanzamento: (davanti, passo, di) {
        if (!mounted || sessione != _sessione) return;
        final testo = davanti > 0
            ? 'Il video è in coda ($davanti prima)…'
            : passo > 0 && di > 0
                ? 'Sto preparando il video: ${(passo * 100 / di).round()}%…'
                : 'Il video è in coda: parte appena la scheda è libera…';
        setState(() {
          final i = _msgs.lastIndexWhere((m) => m.pensa);
          if (i >= 0) _msgs[i] = Msg(false, testo, pensa: true);
        });
      });
      final ora = DateTime.now();
      String due(int v) => v.toString().padLeft(2, '0');
      allegato = await DocumentiChat.salva(DocumentoGenerato(
          'Video Mira ${ora.year}-${due(ora.month)}-${due(ora.day)} ${due(ora.hour)}.${due(ora.minute)}.mp4', mp4));
      esito = 'Ecco il video. Tocca per farlo partire.';
      // Mira riapre il video prima di consegnarlo (15/12/2026): durata e dimensioni dal file.
      if (a.modello.controllaProdotti) esito += '\n${ControlloVideo.nota(mp4)}';
    } catch (e) {
      esito = e is String ? e : 'Non sono riuscita a creare il video. Riprova tra poco.';
    }
    final inCorso = allegato == null && esito.startsWith('Il video è ancora in preparazione');
    if (lavoro != null && !inCorso) await LavoriInAttesa.togli(a.archivio, lavoro!);
    if (!mounted || sessione != _sessione) {
      // Chat cambiata nel frattempo: il video va comunque nella sua chat.
      if (!inCorso) await _consegnaAltrove(convId, esito, documento: allegato);
      return;
    }
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: allegato));
      _occupata = false;
    });
    a.ricordaScambio(domanda, allegato == null ? esito
        : '[Ho creato il video e l’ho messo qui in chat, con il tasto «Salva o condividi».]');
    _vibra('click');
    _salvaConversazione();
    _giu();
  }

  /// Riapre il file creato e lo confronta con la richiesta: difetti certi (file, tabelle, testo perso)
  /// più la rilettura di Mira. [verificato] è falso se Mira non ha potuto rileggere.
  Future<({List<String> problemi, bool verificato, List<String> controlli})> _controllaFile(
      Surrexi a, String richiesta, DocumentoGenerato file, Map<String, dynamic> dati) async {
    final rapporto = await ControlloDocumento.riapri(file, dati);
    final problemi = [...rapporto.problemi];
    var verificato = false;
    if (rapporto.testo.trim().isNotEmpty) {
      final e = await a.modello.controllaTesto(richiesta, rapporto.testo, tipo: file.formato?.nomeFile ?? 'file');
      if (e != null) {
        verificato = true;
        problemi.addAll(e.problemi);
      }
    }
    return (problemi: problemi, verificato: verificato, controlli: rapporto.controlli);
  }

  Future<void> _creaDocumento(Surrexi a, String domanda, FormatoDocumento formato) async {
    final richiesta = domanda.replaceFirst(RegExp(r'^/\S+(?:\s+|$)'), '').trim();
    if (richiesta.isEmpty) {
      _avviso('Scrivi cosa vuoi nel ${formato.nomeFile}.');
      return;
    }
    final sessione = _sessione;
    await _lettore?.ferma();
    await _tts?.stop();
    if (_ascolto) await _fermaAscolto(invia: false);
    if (!mounted || _occupata || sessione != _sessione) return;
    final op = ++_operazioneDocumento;
    final modo = _modo;
    final invia = DocumentiChat.istruzione(formato, richiesta);
    // Le risposte precedenti servono per «mettilo in un Excel»: si tengono le
    // più recenti finché entrano nel limite del gateway (12 kB di testo in tutto).
    var spazio = 11000 - utf8.encode(invia).length;
    final recenti = <Turno>[];
    for (final t in a.storia.reversed.take(6)) {
      final peso = utf8.encode(t.testo).length;
      if (peso > spazio) break;
      spazio -= peso;
      recenti.insert(0, Turno(t.io, t.testo));
    }
    bool attiva() => mounted && sessione == _sessione && op == _operazioneDocumento;
    final attesa = 'Sto preparando il ${formato.nomeFile}…';
    _ctl.clear();
    _imp?.salvaBozza('');
    setState(() {
      _occupata = _documentoInCorso = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, domanda));
      _msgs.add(Msg(false, attesa, pensa: true));
    });
    _giu();
    String esito;
    String? allegato;
    String? nomeFile;
    var mostrati = 0;
    try {
      final risposta = await a.modello.chiedi(
        [...recenti, Turno(true, invia)],
        maxToken: modo == 'surrexi2' ? 3500 : 1200, personalita: modo, conversazione: a.prova ? null : _conv,
        personale: a.prova ? null : a.personale, domandaPersonale: richiesta,
        // In streaming: un file lungo non scade dopo 60 secondi e si vede che procede.
        onPezzo: (finora) {
          if (!attiva() || finora.length < mostrati + 400) return;
          mostrati = finora.length;
          setState(() {
            final i = _msgs.lastIndexWhere((m) => m.pensa);
            if (i >= 0) _msgs[i] = Msg(false, '$attesa ${(finora.length / 1000).toStringAsFixed(1)}k caratteri', pensa: true);
          });
        },
      );
      if (!attiva()) return;
      final dati = DocumentiChat.leggiPer(formato, risposta);
      final chiarimento = DocumentiChat.chiarimento(dati);
      if (chiarimento != null) {
        esito = chiarimento;
      } else {
        var file = await DocumentiChat.genera(formato, dati);
        if (!attiva()) return;
        var nota = '';
        // Mira riapre il file e lo controlla prima di dire «fatto» (14/12/2026): tabelle storte,
        // testo perso, parti della richiesta mancanti. Se trova difetti lo rifà una volta o li dichiara.
        if (a.modello.controllaProdotti && modo == 'surrexi2') {
          void stato(String t) {
            if (!attiva()) return;
            setState(() {
              final i = _msgs.lastIndexWhere((m) => m.pensa);
              if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
            });
          }
          stato('Riapro e ricontrollo il ${formato.nomeFile}…');
          final c1 = await _controllaFile(a, richiesta, file, dati);
          if (!attiva()) return;
          if (c1.problemi.isNotEmpty) {
            stato('Nel ${formato.nomeFile} non va tutto (${c1.problemi.first}): lo correggo…');
            try {
              final r2 = await a.modello.chiedi(
                [...recenti, Turno(true, DocumentiChat.istruzione(formato, '$richiesta\n${ControlloDocumento.correzione(c1.problemi)}'))],
                maxToken: 3500, personalita: modo, conversazione: a.prova ? null : _conv,
                personale: a.prova ? null : a.personale, domandaPersonale: richiesta);
              if (!attiva()) return;
              final dati2 = DocumentiChat.leggiPer(formato, r2);
              if (DocumentiChat.chiarimento(dati2) == null) {
                final file2 = await DocumentiChat.genera(formato, dati2);
                final c2 = await _controllaFile(a, richiesta, file2, dati2);
                if (!attiva()) return;
                if (c2.problemi.isEmpty) {
                  file = file2;
                  nota = '\nAll’inizio non andava tutto (${c1.problemi.take(2).join('; ')}): l’ho rifatto. '
                      '${ControlloDocumento.notaOk(c2.controlli, riletto: c2.verificato)}';
                } else if (c2.problemi.length <= c1.problemi.length) {
                  file = file2;
                  nota = '\n${ControlloProdotti.dichiara(c2.problemi, immagine: false)}';
                } else {
                  nota = '\n${ControlloProdotti.dichiara(c1.problemi, immagine: false)}';
                }
              } else {
                nota = '\n${ControlloProdotti.dichiara(c1.problemi, immagine: false)}';
              }
            } catch (_) {
              nota = '\n${ControlloProdotti.dichiara(c1.problemi, immagine: false)}';
            }
          } else {
            nota = '\n${ControlloDocumento.notaOk(c1.controlli, riletto: c1.verificato)}';
          }
        }
        allegato = await DocumentiChat.salva(file);
        nomeFile = file.nome;
        esito = dati['_troncato'] == true
            ? '${file.nome}\nEra troppo lungo: ho tenuto solo la parte completa. Chiedimi il resto se ti serve.$nota'
            : '${file.nome}$nota';
      }
    } on FormatException {
      esito = 'Non ho ricevuto i dati in un formato valido. Prova con un file più corto o indicami meglio cosa metterci.';
    } catch (_) {
      esito = 'Non sono riuscita a creare il file. Verifica che il modello sia connesso e riprova.';
    }
    if (!attiva()) {
      if (allegato != null) {
        try {
          final f = await DocumentiChat.apri(allegato);
          await f.delete();
        } catch (_) {}
      }
      return;
    }
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: allegato));
      _occupata = _documentoInCorso = false;
    });
    // Senza questa riga Mira non sapeva di aver creato il file e lo negava
    // alla domanda dopo («non posso creare file», 6/12/2026).
    a.ricordaScambio(domanda, nomeFile == null ? esito
        : '[Ho creato il file «$nomeFile» e l’ho allegato qui in chat, con il tasto «Salva o condividi».]');
    // Nessun JSON, documento o richiesta di esportazione inviato al flusso di feedback.
    _salvaConversazione();
    _giu();
  }

  Future<void> _condividiDocumento(String chiave, Rect origine) async {
    try {
      final f = await DocumentiChat.apri(chiave);
      if (!await f.exists()) {
        _avviso('Questo file non è più disponibile sul dispositivo.');
        return;
      }
      final nome = chiave.split('/').last;
      await Share.shareXFiles([XFile(f.path, mimeType: DocumentiChat.mime(nome), name: nome)], sharePositionOrigin: origine);
    } catch (_) {
      _avviso('Non sono riuscita ad aprire il file.');
    }
  }

  Widget _tastoDocumento(String chiave) => Builder(
    builder: (c) => Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: () async {
          final box = c.findRenderObject();
          if (box is! RenderBox || !box.hasSize) return;
          await _condividiDocumento(chiave, box.localToGlobal(Offset.zero) & box.size);
        },
        icon: const Icon(Icons.download_outlined, size: 18),
        label: const Text('Salva o condividi'),
      ),
    ),
  );

  Future<void> _dopoRisposta(Risposta r, String domanda, bool parla,
      {List<VocePersonale> personali = const [], int? ms, int? msPrima, Future<void> Function()? primaDiAscoltare}) async {
    final a = _surrexi;
    if (a == null) return;
    _timerPezzo?.cancel();
    _timerPezzo = null;
    _pezzoInAttesa = null;
    if (r.fonte == Fonte.modello) {
      _vibra('click');
      _statoModello = 'Accesa';
      _offline = false;
    }
    if (!mounted) return;
    // Mira ricontrolla fonti e grafico prima di consegnare (15/12/2026): rimandi [n] a pagine
    // non aperte tolti, numeri non ritrovati nel passo segnalati, dati del grafico coerenti.
    final perVoce = r.testo;
    if (_modo == 'surrexi2' && r.fonte == Fonte.modello && !r.fermata && a.modello.controllaProdotti) {
      final note = <String>[];
      var testo = r.testo;
      if (r.fonti.isNotEmpty) {
        final e = ControlloFonti.controlla(testo, [for (final f in r.fonti) f.passo]);
        testo = e.testo;
        if (e.nota != null) note.add(e.nota!);
      }
      final g = Grafici.controlla(testo);
      if (g != null) note.add(g);
      if (note.isNotEmpty) {
        r = Risposta('${testo.trimRight()}\n\n${note.join('\n')}', r.fonte,
            ms: r.ms, fermata: r.fermata, motivo: r.motivo, fonti: r.fonti, ricordi: r.ricordi);
      }
    }
    final risposta = Msg.daRisposta(r, domanda, admin: _admin) ..partiPersonali = MemoriaPersonale.intervalli(r.testo, personali);
    setState(() {
      _msgs.removeWhere((x) => x.pensa || x.inDiretta);
      _msgs.add(risposta);
      _occupata = false;
      if (r.motivo != null && r.motivo!.contains('internet')) _offline = true;
    });
    _giuRisposta();
    _salvaConversazione();
    if (r.fonte == Fonte.modello && !r.fermata && _modo == 'surrexi2') unawaited(_aiutiMira(risposta, domanda));
    // Surrexi si sta accendendo: si aspetta e si avvisa quando è pronta.
    final m = (r.motivo ?? '').toLowerCase();
    if (r.fonte != Fonte.modello && (m.contains('accendendo') || m.contains('caricando'))) {
      _avviaRisveglio(domanda);
    }
    if (r.fonte == Fonte.modello && _msgs.isNotEmpty && !_msgs.last.io) _forseProponiConfronto(_msgs.last);
    String? errore;
    if (parla && r.fonte == Fonte.modello) {
      // Interrompere Mira a voce: il microfono ascolta già mentre lei legge.
      if (_conversazione && InterruzioneVoce.attiva(a.archivio)) _ascoltaMentreParla(r.testo);
      errore = await _lettore?.concludi(Grafici.senza(perVoce));
    } else if (parla) {
      await _lettore?.ferma();
    }
    // Errori della voce: nessun avviso (la voce può essere spenta sul pod);
    // se riprova a parlare ci pensa il prossimo controllo di salute.
    if (errore != null) a.modello.voceDisponibile = false;
    if (primaDiAscoltare != null && mounted) await primaDiAscoltare();
    // Conversazione a voce: finito di parlare, torna ad ascoltare.
    if (_conversazione && mounted) {
      // un attimo in più: l'iPhone deve passare l'audio dall'altoparlante al microfono
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (_conversazione && mounted && !_occupata && !_ascolto) _ascolta();
    }
  }

  void _avviaRisveglio(String domanda) {
    _domandaInSospeso = domanda;
    if (_risveglio) return;
    setState(() {
      _risveglio = true;
      _risveglioDa = DateTime.now();
    });
    _timerRisveglio?.cancel();
    _timerRisveglio = Timer.periodic(const Duration(seconds: 10), (t) async {
      if (!mounted) {
        t.cancel();
        return;
      }
      final pronta = await _controllaModello(silenzioso: true);
      if (!pronta) {
        // dopo 15 minuti si smette di controllare: qualcosa non va
        if (DateTime.now().difference(_risveglioDa!) > const Duration(minutes: 15)) {
          t.cancel();
          if (mounted) setState(() => _risveglio = false);
        }
        return;
      }
      t.cancel();
      if (!mounted) return;
      setState(() => _risveglio = false);
      if (!_admin) return; // che fosse spenta lo sa solo l'admin
      _vibra('media');
      final q = _domandaInSospeso;
      _avviso('Surrexi è sveglia e pronta.',
          azione: q == null ? null : SnackBarAction(label: 'Rifai la domanda', onPressed: () => _invia(q)));
    });
  }

  /// Si può correggere Mira mentre risponde: c'è una risposta in arrivo e del testo nella casella.
  bool get _correggibile {
    final a = _surrexi;
    return a != null && _occupata && _rispostaInCorso && !_documentoInCorso && _modo == 'surrexi2' &&
        !_modoMira.attivo && _ctl.text.trim().isNotEmpty && CorrezioneInCorsa.attiva(a.archivio);
  }

  /// Ferma la risposta e la fa ripartire con la correzione scritta nella casella
  /// (richiesta 3 di Mira, 14/12/2026). La risposta fermata resta in chat.
  Future<void> _correggiInCorsa() async {
    final a = _surrexi;
    if (a == null || !_correggibile) return;
    final correzione = _ctl.text.trim();
    final ultima = _msgs.where((m) => m.io).lastOrNull;
    final domanda = ultima == null ? '' : (_testoDomanda(ultima) ?? ultima.testo);
    final parziale = _pezzoInAttesa ?? _msgs.where((m) => m.inDiretta).lastOrNull?.testo ?? '';
    final sessione = _sessione;
    _ctl.clear();
    _imp?.salvaBozza('');
    _ferma();
    // Si aspetta che la risposta fermata sia chiusa (al massimo 15 secondi).
    for (var i = 0; i < 150 && mounted && _occupata; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted || sessione != _sessione) return;
    if (_occupata) {
      _ctl.text = correzione;
      _avviso('Mira non si è ancora fermata: riprova tra un attimo.');
      return;
    }
    UsoFunzioni.conta(a.archivio, 'correzione');
    await _invia(correzione, null, false, false, false, CorrezioneInCorsa.perModello(domanda, parziale, correzione));
  }

  /// Ferma la risposta che sta arrivando.
  void _ferma() {
    if (_documentoInCorso) {
      _operazioneDocumento++;
      _surrexi?.interrompi();
      setState(() {
        _msgs.removeWhere((m) => m.pensa);
        _occupata = _documentoInCorso = false;
      });
      _salvaConversazione();
    } else {
      _surrexi?.interrompi();
    }
    _lettore?.ferma();
    _vibra();
  }

  // ── Modifica e rigenera (6/12/2026) ──
  // Tenendo premuto un messaggio compaiono «Modifica» e «Rigenera»: la chat
  // riparte da quel punto e i messaggi successivi spariscono.

  /// La domanda scritta in un messaggio, senza la riga dell'allegato.
  /// null se il messaggio non si può rifare (per esempio solo un file).
  static String? _testoDomanda(Msg m) {
    if (!m.io) return null;
    var t = m.testo;
    if (t.startsWith('📎 ')) {
      final a = t.indexOf('\n');
      t = a < 0 ? '' : t.substring(a + 1);
    }
    t = t.trim();
    return t.isEmpty ? null : t;
  }

  /// La domanda a cui risponde [risposta] (il messaggio appena prima).
  Msg? _domandaDi(Msg risposta) {
    final i = _msgs.indexOf(risposta);
    return i > 0 && _msgs[i - 1].io ? _msgs[i - 1] : null;
  }

  Future<void> _modifica(Msg m) async {
    final vecchio = _testoDomanda(m);
    if (vecchio == null || _occupata) return;
    _vibra('click');
    final nuovo = await showDialog<String>(context: context, builder: (_) => _DialogoModifica(vecchio, _limiteCaratteri));
    if (!mounted || nuovo == null || nuovo.isEmpty) return;
    await _ripartiDa(m, nuovo: nuovo);
  }

  /// Toglie [m] e tutto ciò che segue, poi rimanda la domanda (modificata o no).
  Future<void> _ripartiDa(Msg m, {String? nuovo}) async {
    final a = _surrexi;
    final testo = nuovo ?? _testoDomanda(m);
    final i = _msgs.indexOf(m);
    if (a == null || _occupata || testo == null || i < 0) return;
    if (_fotoInAttesa.isNotEmpty || _file2InAttesa.isNotEmpty) {
      _avviso('Prima invia o togli la foto o il file in attesa.');
      return;
    }
    _vibra();
    final conDocumento = _modo == 'surrexi2' && m.testo.startsWith('📎 ') && a.documento != null;
    final foto = m.foto.take(Surrexi.limiteFoto(_modo)).toList();
    if (m.foto.isEmpty && m.fotoSalvate > 0) _avviso('Le foto di quel messaggio non sono più sul telefono: riparto senza.');
    await _lettore?.ferma();
    await _tts?.stop();
    if (!mounted || _occupata) return;
    setState(() {
      _msgs.removeRange(i, _msgs.length);
      _azioniAperte = null;
      _fotoInAttesa.addAll(foto);
    });
    a.tornaA([for (final x in _msgs) if (!x.pensa && !x.inDiretta) x.salvato()], conversazione: _conv);
    await _salvaConversazione();
    if (!mounted) return;
    await _invia(testo, null, false, conDocumento);
  }

  /// «Riprova» su una risposta di riserva (senza collegamento): rimanda la domanda.
  Future<void> _riprova(Msg x) async {
    final q = x.domanda;
    if (q == null || _occupata) return;
    setState(() {
      final i = _msgs.indexOf(x);
      if (i > 0 && _msgs[i - 1].io && _msgs[i - 1].testo == q) _msgs.removeAt(i - 1);
      _msgs.remove(x);
    });
    await _invia(q);
  }

  Future<void> _vota(Msg x, bool su) async {
    final a = _surrexi;
    if (a == null || x.domanda == null) return;
    _vibra('click');
    if (x.voto == su) return;
    setState(() => x.voto = su);
    await a.vota(x.domanda!, x.testo, su);
    if (!su && mounted) {
      _avviso('Grazie: vuoi dirmi cosa non andava?',
          azione: SnackBarAction(label: 'Segnala', onPressed: () => _segnala(x)));
    }
  }

  Future<void> _segnala(Msg x) async {
    final a = _surrexi;
    if (a == null || x.domanda == null) return;
    final nota = TextEditingController();
    String? scelta;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: _t.barra,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, aggiorna) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(c).viewInsets.bottom + 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Cosa non va in questa risposta?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in _etichetteSegnala.entries)
                ChoiceChip(label: Text(e.value), selected: scelta == e.key, onSelected: (_) => aggiorna(() => scelta = e.key)),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: nota,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: 'Se vuoi, scrivi qual era la risposta giusta',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: scelta == null ? null : () => Navigator.pop(c, true), child: const Text('Segnala')),
            ),
          ]),
        ),
      ),
    );
    final testoNota = nota.text;
    nota.dispose();
    if (ok != true || scelta == null) return;
    await a.segnala(x.domanda!, x.testo, scelta!, nota: testoNota);
    _avviso('Segnalata: servirà per il prossimo addestramento.');
  }

  /// Velocità e voce scelte nel menu Risposte (6/12/2026).
  void _applicaVoce() {
    final l = _lettore, imp = _imp;
    if (l == null || imp == null) return;
    l.velocita = imp.velocitaVoce;
    l.voceTelefono = VociTelefono.daSalvata(imp.voce);
  }

  /// Risposta che si sta leggendo col tasto altoparlante della bolla.
  Msg? _inLettura;

  /// «Ascolta questa risposta» (6/12/2026): legge solo questa risposta, senza
  /// accendere la lettura di tutte. Un secondo tocco la ferma.
  Future<void> _ascoltaRisposta(Msg x) async {
    final a = _surrexi;
    final l = _lettore;
    if (a == null || l == null) return;
    if (identical(_inLettura, x)) {
      _inLettura = null;
      await l.ferma();
      if (mounted) setState(() {});
      return;
    }
    await _tts?.stop();
    await l.ferma(); // prima si ferma l'altra lettura, poi si segna questa
    if (!mounted) return;
    setState(() => _inLettura = x);
    // Senza la voce del pod (spento o solo Mira): la voce del telefono, con la velocità scelta.
    final telefono = !a.modello.voceDisponibile;
    final errore = await l.leggi(Grafici.senza(x.testo), frasiIntere: _modo == 'surrexi2', telefono: telefono);
    if (errore != null && !telefono) {
      a.modello.voceDisponibile = false;
      if (identical(_inLettura, x)) await l.leggi(Grafici.senza(x.testo), frasiIntere: _modo == 'surrexi2', telefono: true);
    }
    if (identical(_inLettura, x) && mounted) setState(() => _inLettura = null);
  }

  void _copia(String t) {
    Clipboard.setData(ClipboardData(text: t));
    _vibra('click');
    _avviso('Copiato');
  }

  Future<void> _condividi(String t) => condividiTesto(context, t);

  /// Ripeti con foto: le stesse foto tornano pronte da mandare con una nuova domanda.
  void _ripetiFoto(Msg x) {
    setState(() {
      _fotoInAttesa
        ..clear()
        ..addAll(x.foto.take(Surrexi.limiteFoto(_modo)));
    });
    _focus.requestFocus();
    _avviso('Foto pronte: scrivi una domanda più precisa.');
  }

  // ── Strumenti di Mira (6/12/2026) ──

  /// «Portami a…»: apre Mappe con le indicazioni, senza chiedere al modello.
  Future<void> _apriMappe(String q, AzioneApp app) async {
    final a = _surrexi;
    if (a == null) return;
    _ctl.clear();
    final risposta = Msg(false, 'Apro Mappe con le indicazioni per ${app.chi}.', domanda: q);
    setState(() {
      _msgs.add(Msg(true, q));
      _msgs.add(risposta);
      _azioniApp[risposta] = app;
    });
    _giu();
    UsoFunzioni.conta(a.archivio, 'app');
    if (!await app.apri()) _avviso('Non sono riuscita ad aprire Mappe.');
    _salvaConversazione();
  }

  /// «Condividi con Mira» dal menu di iOS: il contenuto arriva nella barra, pronto
  /// da mandare (testo e link nella casella, foto e file come allegati).
  void _riceviCondivisione(Condivisione c) {
    final a = _surrexi;
    if (a == null || !mounted) return;
    if (c.azione != null) {
      _comandoMira(c);
      return;
    }
    UsoFunzioni.conta(a.archivio, 'condividi');
    var avviso = 'Contenuto condiviso pronto: scrivi cosa vuoi sapere e invia.';
    setState(() {
      if (c.testo.trim().isNotEmpty) {
        final prima = _ctl.text.trim();
        _ctl.text = [if (prima.isNotEmpty) prima, c.testo.trim()].join('\n');
      }
      if (c.foto.isNotEmpty) {
        final posto = Surrexi.limiteFoto(_modo) - _fotoInAttesa.length;
        _fotoInAttesa.addAll(c.foto.take(posto > 0 ? posto : 0));
        if (c.foto.length > posto) avviso = 'Ho preso solo le prime foto: il massimo per messaggio è ${Surrexi.limiteFoto(_modo)}.';
      }
    });
    final f = c.file;
    if (f != null) {
      if (_modo != 'surrexi2') {
        avviso = 'I documenti condivisi si leggono con Mira: passa a Mira e condividi di nuovo.';
      } else {
        try {
          final testo = LettoreFile.leggi(f.nome, f.dati);
          AllegatiSurrexi2.preparaFile(f.nome, testo); // controlla che ci sia testo
          setState(() {
            if (_file2InAttesa.length >= AllegatiSurrexi2.massimoFile) _file2InAttesa.removeAt(0);
            _file2InAttesa.add(DocumentoLungo(f.nome, testo));
          });
        } on FormatException catch (e) {
          avviso = e.message;
        } catch (_) {
          avviso = 'Non sono riuscita a leggere ${f.nome}: uso PDF, Word, Excel, CSV o testo.';
        }
      }
    }
    _focus.requestFocus();
    _avviso(avviso);
  }

  /// Siri («Chiedi a Mira») e widget della Home: nuova chat, voce, foto o domanda
  /// da mandare subito. Si spegne con l'interruttore «Siri e widget».
  Future<void> _comandoMira(Condivisione c) async {
    final a = _surrexi;
    if (a == null || !mounted) return;
    if ((a.archivio.leggi(ComandiMira.chiave) ?? '1') == '0') {
      _avviso('Siri e widget sono spenti: riaccendili negli Strumenti di Mira.');
      return;
    }
    UsoFunzioni.conta(a.archivio, 'siri-widget');
    if (_occupata) {
      if (c.testo.isNotEmpty) setState(() => _ctl.text = c.testo);
      _avviso('Mira sta ancora rispondendo: la tua domanda è pronta nella casella.');
      return;
    }
    switch (c.azione) {
      case 'voce':
        _nuovaChat();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted && !_ascolto) await _microfono();
      case 'foto':
        await _scegliFoto(ImageSource.camera);
      case 'chiedi':
        _nuovaChat();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (mounted) await _invia(c.testo);
      default:
        _nuovaChat();
        _focus.requestFocus();
    }
  }

  /// Tasto sotto la risposta: apre l'app con il testo scritto da Mira (l'invio resta tuo).
  Widget _tastoApp(Msg x, AzioneApp app) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: FilledButton.tonalIcon(
          onPressed: () async {
            _vibra('click');
            if (!await app.apri(app.tipo == TipoApp.mappe ? '' : x.testo)) _avviso('Non sono riuscita ad aprire l\'app.');
          },
          icon: Icon(switch (app.tipo) {
            TipoApp.mappe => Icons.map_outlined,
            TipoApp.email => Icons.mail_outline,
            _ => Icons.sms_outlined,
          }, size: 18),
          label: Text(app.etichetta),
        ),
      );

  /// Azioni rapide su una risposta: accorcia, più formale, più semplice, traduci.
  Future<void> _azioneRapida(Msg x) async {
    final a = _surrexi;
    if (a == null || _occupata) return;
    final scelta = await scegliAzioneRapida(context);
    if (scelta == null || !mounted) return;
    UsoFunzioni.conta(a.archivio, 'azione-rapida');
    await _invia('✨ ${scelta.$1}', null, false, false, false, AzioneRapida.perModello(scelta.$2, x.testo));
  }

  /// Richieste salvate dal menu +: il testo scelto va nella casella, pronto da completare.
  Future<void> _richiesteSalvate() async {
    final a = _surrexi;
    if (a == null) return;
    final testo = await scegliRichiestaSalvata(context, RichiesteSalvate(a.archivio), scritto: _ctl.text);
    if (testo != null && mounted) _usaRichiesta(testo);
  }

  void _usaRichiesta(String testo) {
    final a = _surrexi;
    if (a != null) UsoFunzioni.conta(a.archivio, 'richiesta-salvata');
    _ctl.value = TextEditingValue(text: testo, selection: TextSelection.collapsed(offset: testo.length));
    _focus.requestFocus();
  }

  /// Traduci il testo di una foto: si sceglie la foto e parte subito la richiesta.
  Future<void> _traduciFoto() async {
    final a = _surrexi;
    if (a == null) return;
    final origine = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: _t.barra,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Scatta una foto'), onTap: () => Navigator.pop(s, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Foto dalla galleria'), onTap: () => Navigator.pop(s, ImageSource.gallery)),
        ]),
      ),
    );
    if (origine == null || !mounted) return;
    final prima = _fotoInAttesa.length;
    await _scegliFoto(origine);
    if (!mounted || _fotoInAttesa.length <= prima) return;
    UsoFunzioni.conta(a.archivio, 'traduci-foto');
    await _invia('Traduci il testo di questa foto', null, false, false, false,
        'Leggi tutto il testo che compare nella foto e traducilo in italiano; se è già in italiano, traducilo in inglese. '
        'Scrivi prima il testo originale, poi la traduzione. Se una parte non si legge, dillo.');
  }

  /// Due cose della chat aperte insieme (richiesta 5 di Mira, 14/12/2026): file e foto
  /// in attesa, il documento aperto, risposte, foto e fonti. [da] è la risposta da cui
  /// si parte (va in A); senza, A e B sono le prime due dell'elenco.
  Future<void> _affianca([Msg? da]) async {
    final a = _surrexi;
    if (a == null || _occupata) return;
    final messaggi = [
      for (final m in _msgs)
        if (!m.pensa && !m.inDiretta) (io: m.io, testo: m.testo, foto: m.foto, fonti: m.fonti),
    ];
    final doc = a.documento;
    final oggetti = ConfrontoAffiancato.raccogli(
      messaggi: messaggi,
      fotoInAttesa: _fotoInAttesa,
      fileInAttesa: [for (final f in _file2InAttesa) (nome: f.nome, testo: f.testo)],
      documento: doc == null ? null : (nome: doc.nome, testo: doc.testo),
      nomeModo: _nomeModo,
    );
    if (oggetti.length < 2) {
      _avviso('Per un confronto servono almeno due cose: allega due file o due foto, oppure parti da due risposte.');
      return;
    }
    var primo = 0;
    if (da != null) {
      final t = da.testo.trim();
      final i = oggetti.indexWhere((o) => !o.foto && o.link == null && o.testo == t);
      if (i >= 0) primo = i;
    }
    final secondo = primo == 0 ? 1 : 0;
    final r = await Navigator.of(context).push<RichiestaConfronto>(MaterialPageRoute(
        builder: (_) => SchermataConfronto(oggetti: oggetti, primo: primo, secondo: secondo, nomeModo: _nomeModo)));
    if (r == null || !mounted || _occupata) return;
    UsoFunzioni.conta(a.archivio, 'affianca');
    setState(() {
      // Le due cose partono dentro la domanda: quelle in attesa non si mandano una seconda volta.
      _fotoInAttesa
        ..clear()
        ..addAll(r.foto);
      _file2InAttesa.clear();
    });
    await _invia(r.visibile, null, false, false, true, r.perModello);
  }

  /// Canvas (15/12/2026): la risposta si modifica come un documento; «Metti in chat» aggiunge la versione finale.
  Future<void> _apriCanvas(Msg x) async {
    final a = _surrexi;
    if (a == null) return;
    final sessione = _sessione;
    final testo = Grafici.senza(x.testo).trim();
    final finale = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => SchermataCanvas(surrexi: a, testo: testo, nomeModo: _nomeModo)));
    if (!mounted || sessione != _sessione || finale == null || finale.trim().isEmpty || finale.trim() == testo) return;
    setState(() => _msgs.add(Msg(false, finale.trim())));
    if (a.storia.isNotEmpty) a.storia.add(Turno(false, finale.trim()));
    UsoFunzioni.conta(a.archivio, 'canvas');
    _salvaConversazione();
    _giu();
  }

  /// Confronto tra due risposte: Mira ne scrive una seconda e chi usa l'app sceglie.
  Future<void> _confronta(Msg x) async {
    final a = _surrexi;
    if (a == null || _occupata || x.domanda == null) return;
    _vibra();
    setState(() {
      _occupata = true;
      _confronto = x;
      _secondaRisposta = null;
      _azioniAperte = null;
    });
    final sessione = _sessione;
    final r = await a.rigenera(x.domanda!, conversazione: _conv);
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _occupata = false;
      if (r.fonte == Fonte.modello && r.testo.trim().isNotEmpty) {
        _secondaRisposta = r.testo;
      } else {
        _confronto = null;
        // la cronologia torna alla prima risposta
        if (a.storia.isNotEmpty && !a.storia.last.io) a.storia.removeLast();
        a.storia.add(Turno(false, x.testo));
      }
    });
    if (_secondaRisposta == null) _avviso('Non sono riuscita a scrivere una seconda risposta.');
    _giuRisposta();
  }

  Future<void> _sceltaConfronto(Msg x, bool primaScelta) async {
    final a = _surrexi;
    final seconda = _secondaRisposta;
    if (a == null || seconda == null) return;
    final scelta = primaScelta ? x.testo : seconda;
    final scartata = primaScelta ? seconda : x.testo;
    setState(() {
      final i = _msgs.indexOf(x);
      if (i >= 0 && !primaScelta) _msgs[i] = Msg(false, seconda, domanda: x.domanda, ms: x.ms);
      _confronto = null;
      _secondaRisposta = null;
    });
    // la cronologia di Mira prosegue con la risposta scelta
    if (a.storia.isNotEmpty && !a.storia.last.io) a.storia.removeLast();
    a.storia.add(Turno(false, scelta));
    UsoFunzioni.conta(a.archivio, 'confronto');
    if (!a.prova) {
      await a.feedback.aggiungi({'tipo': 'confronto', 'personalita': _modo, 'domanda': x.domanda, 'scelta': scelta, 'scartata': scartata});
      a.feedback.invia();
    }
    _salvaConversazione();
    _avviso('Grazie: la scelta aiuta a migliorare Mira.');
  }

  /// Ogni tanto (una risposta su 15) Mira chiede di scegliere tra due risposte.
  void _forseProponiConfronto(Msg x) {
    final a = _surrexi;
    if (a == null || a.prova || _modo != 'surrexi2' || _conversazione) return;
    if (++_rispostePerConfronto % 15 != 0) return;
    _avviso('Mi aiuti a migliorare? Ti mostro due risposte e scegli la migliore.',
        azione: SnackBarAction(label: 'Confronta', onPressed: () => _confronta(x)));
  }

  // ── Conversazioni ──

  Future<void> _salvaConversazione() async {
    final a = _surrexi;
    final imp = _imp;
    if (a == null || imp == null || a.prova) return;
    final salvabili = _msgs.where((m) => !m.pensa && !m.inDiretta).toList();
    if (salvabili.isEmpty) return;
    final primo = salvabili.firstWhere((m) => m.io, orElse: () => salvabili.first).testo;
    final ora = DateTime.now().millisecondsSinceEpoch;
    final c = _conv ??= Conversazione(Conversazioni.nuovoId(), '', ora, ora, [], personalita: _modo, cartella: _cartellaNuova);
    if (c.titolo.isEmpty) c.titolo = _titoloDa(primo);
    c.aggiornata = ora;
    // Fissata, cartella e archivio si cambiano dallo storico su un'altra copia: si tengono quelli salvati.
    final salvata = a.conversazioni.leggi(c.id);
    if (salvata != null) {
      c
        ..fissata = salvata.fissata
        ..cartella = salvata.cartella
        ..archiviata = salvata.archiviata;
    }
    c.messaggi
      ..clear()
      ..addAll(salvabili.map((m) => m.salvato()));
    await a.conversazioni.salva(c);
    if (_conv?.id == c.id) a.conservaDocumento(c);
    if (_conv?.id == c.id) await imp.impostaConversazioneAperta(c.id);
  }

  /// Nuova chat dentro una cartella-progetto (15/12/2026): si salva già in quella cartella.
  void _nuovaChatIn(String cartella) {
    _nuovaChat();
    _cartellaNuova = cartella;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nuova chat nel progetto «$cartella».')));
    }
  }

  void _nuovaChat() {
    final a = _surrexi;
    if (a == null) return;
    _cartellaNuova = '';
    _cambiaSessione();
    a.interrompi();
    a.nuovaChat();
    _lettore?.ferma();
    _tts?.stop();
    setState(() {
      _msgs.clear();
      _azioniAperte = null;
      _conv = null;
      _occupata = false;
      _fotoInAttesa.clear();
    });
    _imp?.impostaConversazioneAperta('');
    _vibra();
  }

  /// All'apertura (15/12/2026): Mira ricorda il lavoro rimasto a metà se l'app non si apriva da
  /// qualche ora, e prepara il Buongiorno delle prossime mattine con il testo aggiornato.
  Future<void> _filoEBuongiorno() async {
    final a = _surrexi;
    if (a == null || a.prova || _modo != 'surrexi2') return;
    final adesso = DateTime.now().millisecondsSinceEpoch;
    final ultima = int.tryParse(a.archivio.leggi(RipresaFilo.chiaveUltima) ?? '');
    await a.archivio.scrivi(RipresaFilo.chiaveUltima, '$adesso');
    final lavori = a.lavori.attivo ? a.lavori.lavori : const <LavoroInCorso>[];
    if (a.archivio.leggi(RipresaFilo.chiave) != '0') {
      final l = RipresaFilo.daRiprendere(lavori, ultima, adesso);
      if (l != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(RipresaFilo.testo(l)),
          duration: const Duration(seconds: 12),
          action: SnackBarAction(label: 'Riprendi', onPressed: () {
            final c = a.conversazioni.leggi(l.chat);
            if (c != null) {
              _apriConversazione(c);
            } else {
              _nuovaChat();
            }
            _ctl.text = RipresaFilo.domanda(l);
            _focus.requestFocus();
          }),
        ));
      }
    }
    final giorni = await CalendarioTelefono.impegniPerGiorno(a.archivio, DateTime.now(), Buongiorno.giorni + 1);
    await PromemoriaLocali.programmaBuongiorno(a.archivio, lavori: lavori, impegni: giorni);
  }

  /// Tocco su un compito programmato: chat nuova e Mira lo fa.
  void _compitoToccato() {
    final t = PromemoriaLocali.compitoDaFare.value;
    if (t == null || t.trim().isEmpty || _surrexi == null || !mounted || _occupata) return;
    PromemoriaLocali.compitoDaFare.value = null;
    _nuovaChat();
    _invia(t);
  }

  /// Tocco su un ripasso a intervalli: chat nuova con il ripasso dello stesso materiale (15/12/2026).
  void _ripassoToccato() {
    final id = PromemoriaLocali.ripassoDaFare.value;
    final a = _surrexi;
    if (id == null || a == null || !mounted || _occupata) return;
    PromemoriaLocali.ripassoDaFare.value = null;
    final r = RipassoIntervalli(a.archivio).leggi(id);
    if (r == null) return;
    _nuovaChat();
    if (_modo != 'surrexi2') return;
    setState(() {
      _modoMira.chiudi();
      _modoMira.ripasso = (nome: r.nome, testo: r.testo);
    });
    _invia(RipassoIntervalli.inizio(r));
  }

  /// Tocco sul Buongiorno: chat nuova con il riepilogo del giorno.
  void _buongiornoToccato() {
    if (!PromemoriaLocali.buongiornoToccato.value || _surrexi == null || !mounted || _occupata) return;
    PromemoriaLocali.buongiornoToccato.value = false;
    _nuovaChat();
    _invia(Buongiorno.domanda);
  }

  /// Tocco su un promemoria legato a una chat: si riapre quella chat.
  void _apriChatDaPromemoria() {
    final id = PromemoriaLocali.chatDaAprire.value;
    final a = _surrexi;
    if (id == null || a == null || !mounted) return;
    PromemoriaLocali.chatDaAprire.value = null;
    final c = a.conversazioni.leggi(id);
    if (c == null) {
      _avviso('La chat di quel promemoria non c’è più.');
    } else if (_conv?.id != c.id) {
      _apriConversazione(c);
    }
  }

  void _apriConversazione(Conversazione c) {
    final a = _surrexi;
    if (a == null) return;
    _cartellaNuova = '';
    _cambiaSessione();
    a.interrompi();
    a.riprendi(c);
    a.personalita = 'surrexi2'; // anche le vecchie conversazioni si continuano con Mira
    a.archivio.scrivi('chat-personalita', 'surrexi2');
    setState(() {
      _conv = c;
      _occupata = false;
      _msgs
        ..clear()
        ..addAll(c.messaggi.map(Msg.daSalvato));
    });
    _imp?.impostaConversazioneAperta(c.id);
    _giu(anima: false);
  }

  /// Titolo provvisorio: l'inizio del primo messaggio (Mira lo sostituisce poi).
  static String _titoloDa(String primo) {
    final p = primo.replaceAll('\n', ' ');
    return p.length > 60 ? '${p.substring(0, 60)}…' : p;
  }

  // ── Aiuti di Mira (6/12/2026) ──

  /// Dopo una risposta di Mira: 2-3 domande di approfondimento da toccare e,
  /// alla prima risposta, il titolo della chat scritto da lei. Sono richieste
  /// brevi a parte: se falliscono, la chat resta com'era.
  Future<void> _aiutiMira(Msg risposta, String domanda) async {
    final a = _surrexi;
    if (a == null) return;
    final sessione = _sessione;
    final conv = _conv;
    try {
      final grezzo = await a.modello.chiediMira(AiutiChat.promptSeguito(domanda, risposta.testo), maxToken: 160, temperatura: 0.5);
      final domande = AiutiChat.leggiSeguito(grezzo, domanda: domanda);
      if (mounted && sessione == _sessione && domande.isNotEmpty && identical(_msgs.lastOrNull, risposta)) {
        final inFondo = _scroll.hasClients && _scroll.position.pixels >= _scroll.position.maxScrollExtent - 60;
        setState(() => risposta.seguito = domande);
        if (inFondo) _giu();
      }
    } catch (_) {}
    await _titoloMira(conv);
  }

  Future<void> _titoloMira(Conversazione? c) async {
    final a = _surrexi;
    if (a == null || c == null || a.prova || _titoliChiesti.contains(c.id)) return;
    final domande = c.messaggi.where((m) => m.io).toList();
    final risposte = c.messaggi.where((m) => !m.io).toList();
    // Solo all'inizio, e solo se il titolo è ancora quello provvisorio.
    if (domande.isEmpty || risposte.isEmpty || domande.length > 3) return;
    final provvisorio = _titoloDa(domande.first.testo);
    if (c.titolo != provvisorio) return;
    _titoliChiesti.add(c.id);
    try {
      final t = AiutiChat.leggiTitolo(await a.modello.chiediMira(
          AiutiChat.promptTitolo(domande.first.testo, risposte.first.testo), maxToken: 30, temperatura: 0.2));
      if (t == null || c.titolo != provvisorio || !a.conversazioni.esisteAncora(c.id)) return;
      c.titolo = t;
      await a.conversazioni.salva(c);
      if (mounted) setState(() {});
    } catch (_) {
      _titoliChiesti.remove(c.id); // si riprova alla prossima risposta
    }
  }

  Widget _domandeSeguito(Msg x) {
    final t = _t;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final q in x.seguito)
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _occupata
                  ? null
                  : () {
                      setState(() => x.seguito = const []);
                      _invia(q);
                    },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(border: Border.all(color: t.bordo), borderRadius: BorderRadius.circular(16)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.subdirectory_arrow_right_rounded, size: 15, color: t.testo3),
                  const SizedBox(width: 4),
                  Flexible(child: Text(q, style: TextStyle(fontSize: 13.5, color: t.testo2))),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  /// «Riassumi e continua»: Mira riassume questa chat e ne apre una nuova che
  /// parte dal riassunto. La vecchia resta nello storico.
  Future<void> _riassumiEContinua() async {
    final a = _surrexi;
    if (a == null || _occupata) return;
    if (_modo != 'surrexi2') {
      _avviso('«Riassumi e continua» funziona con Mira.');
      return;
    }
    final turni = [for (final m in _msgs) if (!m.pensa && !m.inDiretta && m.testo.trim().isNotEmpty) Turno(m.io, m.testo)];
    if (!turni.any((t) => !t.io)) {
      _avviso('La chat è ancora vuota.');
      return;
    }
    final titolo = (_conv?.titolo ?? '').trim().isEmpty ? 'Chat precedente' : _conv!.titolo.trim();
    final sessione = _sessione;
    _vibra();
    setState(() {
      _occupata = true;
      _azioniAperte = null;
      _msgs.add(Msg(false, 'Mira sta riassumendo la chat…', pensa: true));
    });
    _giu();
    String riassunto = '';
    try {
      riassunto = (await a.modello.chiediMira(AiutiChat.promptRiassunto(AiutiChat.trascrizione(turni)),
              maxToken: 600, temperatura: 0.3, attesa: const Duration(seconds: 60)))
          .trim();
    } catch (_) {}
    if (!mounted || sessione != _sessione) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _occupata = false;
    });
    if (riassunto.isEmpty) {
      _avviso('Non sono riuscita a riassumere la chat. Controlla la connessione e riprova.');
      return;
    }
    await _salvaConversazione();
    if (!mounted) return;
    _nuovaChat();
    final ora = DateTime.now().millisecondsSinceEpoch;
    final corto = titolo.length > 48 ? '${titolo.substring(0, 48)}…' : titolo;
    _conv = Conversazione(Conversazioni.nuovoId(), 'Seguito · $corto', ora, ora, [], personalita: 'surrexi2');
    await _invia(AiutiChat.messaggioContinua(titolo, riassunto), null, false, false, true);
  }

  /// Esporta la chat: testo, PDF o Word (questi due costruiti sul telefono).
  Future<void> _esporta() async {
    final messaggi = [for (final m in _msgs) if (!m.pensa && !m.inDiretta) (io: m.io, testo: m.testo)];
    if (messaggi.isEmpty) {
      _avviso('La chat è ancora vuota.');
      return;
    }
    final t = _t;
    final scelta = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: t.barra,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.notes), title: const Text('Testo'), subtitle: const Text('Da incollare o mandare in un messaggio'), onTap: () => Navigator.pop(s, 'testo')),
          ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('PDF'), onTap: () => Navigator.pop(s, 'pdf')),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Word'), onTap: () => Navigator.pop(s, 'word')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || scelta == null) return;
    if (scelta == 'testo') {
      await _condividi(_testoChat());
      return;
    }
    final formato = scelta == 'pdf' ? FormatoDocumento.pdf : FormatoDocumento.word;
    final box = context.findRenderObject() as RenderBox?;
    try {
      final titolo = (_conv?.titolo ?? '').trim();
      final file = await EsportaChat.genera(formato, titolo, _nomeModo, messaggi);
      final chiave = await DocumentiChat.salva(file);
      final f = await DocumentiChat.apri(chiave);
      if (!mounted) return;
      await Share.shareXFiles([XFile(f.path, mimeType: formato.mime, name: file.nome)],
          sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size);
    } catch (_) {
      _avviso('Non sono riuscita a creare il file ${formato.etichetta}.');
    }
  }

  // ── Coda dei messaggi senza rete (6/12/2026) ──

  String get _idCoda => _conv?.id ?? '';
  List<String> get _codaQui => [
        for (final c in _coda)
          if (c['conv'] == _idCoda && c['modo'] == _modo) c['testo']!
      ];

  static bool _senzaRete(String? motivo) => motivo != null && motivo.contains('non è connesso a internet');

  void _caricaCoda() {
    try {
      final j = jsonDecode(_surrexi?.archivio.leggi(_chiaveCoda) ?? '[]') as List;
      _coda
        ..clear()
        ..addAll([
          for (final c in j)
            if (c is Map && c['testo'] is String && c['conv'] is String && c['modo'] is String)
              {'conv': c['conv'] as String, 'modo': c['modo'] as String, 'testo': c['testo'] as String}
        ]);
    } catch (_) {
      _coda.clear();
    }
    if (_coda.isNotEmpty) {
      if (mounted) setState(() {});
      _avviaControlloCoda();
    }
  }

  Future<void> _scriviCoda() async => _surrexi?.archivio.scrivi(_chiaveCoda, jsonEncode(_coda));

  Future<void> _mettiInCoda(String q, {bool daCasella = false, bool inTesta = false}) async {
    final voce = {'conv': _idCoda, 'modo': _modo, 'testo': q};
    if (daCasella) {
      _ctl.clear();
      _imp?.salvaBozza('');
    }
    setState(() {
      if (inTesta) {
        _coda.insert(0, voce);
      } else {
        _coda.add(voce);
      }
    });
    await _scriviCoda();
    _vibra();
    _giu();
    _avviaControlloCoda();
  }

  void _avviaControlloCoda() {
    _timerCoda ??= Timer.periodic(const Duration(seconds: 15), (_) => _provaCoda());
  }

  /// Ogni 15 secondi, finché c'è qualcosa in coda: se la rete è tornata, parte.
  Future<void> _provaCoda() async {
    if (_coda.isEmpty) {
      _timerCoda?.cancel();
      _timerCoda = null;
      return;
    }
    if (_svuotando || _occupata || _codaQui.isEmpty) return;
    await _controllaModello(silenzioso: true);
    if (!mounted || _offline) return;
    await _svuotaCoda();
  }

  Future<void> _svuotaCoda() async {
    if (_svuotando) return;
    _svuotando = true;
    try {
      while (mounted && !_offline && !_occupata) {
        final i = _coda.indexWhere((c) => c['conv'] == _idCoda && c['modo'] == _modo);
        if (i < 0) break;
        final voce = _coda.removeAt(i);
        final prima = _idCoda;
        final sessione = _sessione;
        setState(() {});
        await _scriviCoda();
        // Come se l'avesse appena scritto: vale anche per la memoria personale.
        await _invia(voce['testo'], null, true);
        if (!mounted || sessione != _sessione) break;
        // Era una chat nuova: i messaggi rimasti seguono la conversazione appena creata.
        final ora = _idCoda;
        if (prima.isEmpty && ora.isNotEmpty) {
          for (final c in _coda) {
            if (c['conv'] == '' && c['modo'] == _modo) c['conv'] = ora;
          }
          await _scriviCoda();
        }
      }
    } finally {
      _svuotando = false;
    }
    if (mounted) setState(() {});
  }

  /// Messaggio in coda: tocco prolungato per modificarlo o toglierlo.
  Widget _bollaInCoda(String testo, double scala) => GestureDetector(
        onLongPress: () => _gestisciCoda(testo),
        child: Opacity(
          opacity: .75,
          child: Bolla(Msg(true, testo, nota: '⏳ In coda: parte da solo quando torna la rete'), scala: scala),
        ),
      );

  Future<void> _gestisciCoda(String testo) async {
    _vibra('media');
    final scelta = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Messaggio in coda'),
        content: const Text('Partirà da solo appena torna la rete.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Lascia')),
          TextButton(onPressed: () => Navigator.pop(c, 'modifica'), child: const Text('Modifica')),
          TextButton(onPressed: () => Navigator.pop(c, 'togli'), style: TextButton.styleFrom(foregroundColor: Colors.redAccent), child: const Text('Togli')),
        ],
      ),
    );
    if (!mounted || scelta == null) return;
    final i = _coda.indexWhere((c) => c['conv'] == _idCoda && c['modo'] == _modo && c['testo'] == testo);
    if (i < 0) return; // nel frattempo è partito
    setState(() => _coda.removeAt(i));
    await _scriviCoda();
    if (scelta == 'modifica') {
      _ctl.text = testo;
      _focus.requestFocus();
    }
  }

  String _testoChat() {
    final b = StringBuffer();
    for (final m in _msgs.where((m) => !m.pensa)) {
      b.writeln(m.io ? 'Tu: ${m.testo}' : '$_nomeModo: ${m.testo}');
      b.writeln();
    }
    return b.toString().trim();
  }

  Future<void> _cambiaVoce() async {
    final a = _surrexi;
    if (a == null) return;
    setState(() => _voceAttiva = !_voceAttiva);
    if (!_voceAttiva) _lettore?.ferma();
    await a.archivio.scrivi('voce-attiva', _voceAttiva ? '1' : '0');
  }

  Future<void> _apriMenu() async {
    final a = _surrexi;
    final imp = _imp;
    if (a == null || imp == null) return;
    await apriMenuChat(
      context,
      surrexi: a,
      imp: imp,
      admin: _admin,
      voceDisponibile: a.modello.voceDisponibile,
      voceAttiva: _voceAttiva,
      nuovaChat: _nuovaChat,
      storico: () => _chiaveScaffold.currentState?.openDrawer(),
      riepilogo: () {
        if (_msgs.isEmpty) {
          _avviso('La chat è ancora vuota.');
        } else {
          _invia('Fammi un riepilogo di questa conversazione in pochi punti.');
        }
      },
      esporta: _esporta,
      riassumiContinua: _riassumiEContinua,
      cambiaVoce: _cambiaVoce,
      account: _apriAccount,
      piano: _apriPiano,
      pannelloAdmin: _apriAdmin,
      cambiato: () {
        if (!mounted) return;
        _applicaVoce();
        final c = _conv;
        if (c != null && c.personalita == 'surrexi2' && _surrexi?.archivio.leggi('conv-${c.id}') == '') {
          _nuovaChat();
        }
        _aggiornaTema();
        setState(() {});
      },
    );
  }

  /// Ripasso (6/12/2026): Mira legge il documento e fa la prima domanda.
  void _avviaRipasso(String nome, String testo) {
    if (_occupata) return;
    final ({String nome, String testo, bool troncato}) p;
    try {
      p = AllegatiSurrexi2.preparaFile(nome, testo, byte: AllegatiSurrexi2.byteRipasso);
    } on FormatException catch (e) {
      _avviso(e.message);
      return;
    }
    setState(() {
      _modoMira.chiudi();
      _modoMira.ripasso = (nome: p.nome, testo: p.testo);
      _file2InAttesa.clear();
    });
    if (p.troncato) _avviso('Il documento è lungo: il ripasso riguarda la prima parte (circa 8.000 caratteri).');
    _invia('Iniziamo il ripasso: fammi la prima domanda.');
  }

  /// Termina ripasso o interprete. Il ripasso si chiude con un riepilogo.
  Future<void> _terminaModoMira() async {
    final materiale = _modoMira.ripasso;
    final riepilogo = materiale != null && !_occupata && _msgs.where((m) => m.io).length > 1;
    if (riepilogo) await _invia('Abbiamo finito: fammi un breve riepilogo di cosa so bene e di cosa devo ripassare.');
    if (!mounted) return;
    setState(_modoMira.chiudi);
    // Ripasso a intervalli (15/12/2026): il prossimo ripasso dello stesso materiale tra 1, 3, 7, 14, 30 giorni.
    final a = _surrexi;
    if (riepilogo && a != null && !a.prova && RipassoIntervalli(a.archivio).attivo) {
      final ultima = _msgs.lastWhere((m) => !m.io && !m.pensa, orElse: () => Msg(false, ''));
      final adesso = DateTime.now();
      final r = await RipassoIntervalli(a.archivio).fatto(materiale.nome, materiale.testo, Grafici.senza(ultima.testo).trim(), adesso);
      if (r != null) await PromemoriaLocali.programmaRipasso(r);
      if (!mounted) return;
      setState(() => _msgs.add(Msg(false, RipassoIntervalli.conferma(r, adesso))));
      _salvaConversazione();
      _giu();
    }
  }

  /// Il microfono accende e spegne la conversazione a voce: finché è attiva,
  /// Surrexi ti ascolta, risponde a voce e poi torna ad ascoltarti.
  Future<void> _microfono() async {
    if (_conversazione && (_lettore?.parlando ?? false) && !_occupata) {
      // Mira sta leggendo: il tocco la interrompe e passa subito ad ascoltarti.
      _vibra('media');
      await _lettore?.ferma();
      if (_ascolto) await _fermaAscolto(invia: false);
      _ascolta();
      return;
    }
    if (_conversazione) {
      setState(() => _conversazione = false);
      await _fermaAscolto(invia: false);
      await _lettore?.ferma();
      return;
    }
    if (!await Dettatura.prepara()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Per parlare con Surrexi consenti microfono e riconoscimento vocale in Impostazioni › Surrexi.')));
      return;
    }
    _vibra('media');
    await _lettore?.ferma();
    setState(() => _conversazione = true);
    if (!_occupata) _ascolta();
  }

  /// Ascolto durante la lettura (prova): l'eco della voce di Mira si ignora; appena
  /// parla una persona la lettura si ferma e quello che dice diventa la domanda.
  Future<void> _ascoltaMentreParla(String risposta) async {
    if (!_conversazione || _ascolto || !mounted) return;
    setState(() {
      _ascolto = true;
      _dettato = '';
    });
    final sessione = _sessione;
    var interrotta = false;
    var eco = ''; // testo sentito che era solo la voce di Mira
    await Dettatura.avvia((sentito, finito) {
      if (!mounted || !_ascolto || sessione != _sessione) return;
      final parla = _lettore?.parlando ?? false;
      final testo = eco.isNotEmpty && sentito.startsWith(eco) ? sentito.substring(eco.length).trim() : sentito;
      if (!interrotta && parla) {
        if (!InterruzioneVoce.vera(testo, risposta)) {
          eco = sentito;
          if (finito) {
            // solo eco: si chiude questo ascolto, a fine lettura riparte quello normale
            Dettatura.ferma();
            setState(() => _ascolto = false);
          }
          return;
        }
        interrotta = true;
        _vibra('media');
        _lettore?.ferma();
      }
      setState(() {
        _dettato = testo;
        _ctl.text = testo;
      });
      if (finito) _fermaAscolto(invia: true);
    });
  }

  Future<void> _ascolta() async {
    if (!_conversazione || _ascolto || !mounted) return;
    setState(() {
      _ascolto = true;
      _dettato = '';
    });
    final sessione = _sessione;
    await Dettatura.avvia((testo, finito) {
      if (!mounted || !_ascolto || sessione != _sessione) return;
      setState(() {
        _dettato = testo;
        _ctl.text = testo;
      });
      if (finito) _fermaAscolto(invia: true);
    }, localeId: _modo == 'surrexi2' ? _modoMira.localeAscolto : 'it_IT');
  }

  Future<void> _fermaAscolto({required bool invia}) async {
    if (!_ascolto) return;
    final sessione = _sessione;
    await Dettatura.ferma();
    if (sessione != _sessione) return;
    final testo = _dettato.trim();
    if (!mounted) return;
    setState(() => _ascolto = false);
    if (invia && testo.isNotEmpty) {
      _silenzi = 0;
      _ctl.clear();
      await _invia(testo, null, true);
    } else if (invia && _conversazione) {
      // silenzio: si riascolta, ma dopo 3 silenzi di fila la conversazione
      // si chiude da sola: il microfono sempre acceso scaldava il telefono
      _silenzi++;
      if (_silenzi >= 3) {
        setState(() => _conversazione = false);
        _silenzi = 0;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Conversazione a voce in pausa: nessuno parlava. Tocca il microfono per riprendere.')));
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      _ascolta();
    }
  }

  /// True solo per Andrei: la chiave admin arriva soltanto accedendo con
  /// l'account Google sascau1607@gmail.com (vedi account.dart). A chiunque
  /// altro pannello admin, accensione del pod e comandi rapidi non compaiono.
  // 2/12/2026: basta la chiave sul telefono (ce l'ha solo l'admin, e il server la fa cancellare se non lo è più).
  // Prima serviva anche la verifica col server: senza rete all'avvio l'admin spariva e con lui stato ed errori.
  bool get _admin => (_surrexi?.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty;

  Color get _coloreStato {
    final s = _statoModello ?? '';
    if (s == 'Accesa') return const Color(0xFF4ADE80);
    if (s.startsWith('Spenta')) return Colors.white38;
    if (s.startsWith('Mi collego')) return kOro;
    return Colors.orangeAccent;
  }

  /// Icona della qualità del collegamento: piena se il server risponde
  /// subito, a metà se è lento, barrata se il telefono è offline.
  Widget _iconaConnessione() {
    final t = _t;
    if (_offline) {
      return Tooltip(message: 'Sei offline', child: Icon(Icons.signal_cellular_connected_no_internet_0_bar, size: 16, color: Colors.orangeAccent));
    }
    final p = _ping;
    if (p == null) return const SizedBox.shrink();
    final (icona, colore, testo) = p < 900
        ? (Icons.signal_cellular_alt, t.testo3, 'Connessione buona')
        : (p < 3000
            ? (Icons.signal_cellular_alt_2_bar, kOro, 'Connessione lenta (${(p / 1000).toStringAsFixed(1)} s)')
            : (Icons.signal_cellular_alt_1_bar, Colors.orangeAccent, 'Connessione molto lenta (${(p / 1000).toStringAsFixed(1)} s)'));
    return Tooltip(message: testo, child: Icon(icona, size: 15, color: colore));
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final scala = _imp?.testo ?? 1.0;
    final ultimaRisposta = _msgs.lastIndexWhere((x) => !x.io && !x.pensa && !x.inDiretta);
    final coda = _codaQui;
    final vuota = _msgs.isEmpty && coda.isEmpty;
    return Theme(
      data: _chiaro ? temaChiaro : temaSurrexi,
      child: Scaffold(
      key: _chiaveScaffold,
      backgroundColor: t.sfondo,
      // Storico: si apre scorrendo dal bordo sinistro (anche a metà schermo).
      drawerEdgeDragWidth: 36,
      drawer: _surrexi == null
          ? null
          : StoricoChat(
              surrexi: _surrexi!,
              apertaId: _conv?.id ?? '',
              onApri: _apriConversazione,
              onNuova: _nuovaChat,
              onNuovaIn: _nuovaChatIn,
              onEliminata: (id) {
                if (_conv?.id == id) _nuovaChat();
              },
            ),
      appBar: AppBar(
        backgroundColor: t.sfondo,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.menu_rounded, color: t.testo2),
          tooltip: 'Conversazioni',
          onPressed: () => _chiaveScaffold.currentState?.openDrawer(),
        ),
        titleSpacing: 4,
        title: Text(_nomeModo),
        actions: [
          if (_admin) IconButton(tooltip: 'Collegamento al modello · ${_statoModello ?? ""} · $_aggiornati file aggiornati', icon: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.circle, size: 7, color: _coloreStato), _iconaConnessione()]), onPressed: _apriCollegamento),
          if ((_lettore?.parlando ?? false))
            IconButton(
              icon: Icon(Icons.stop_circle_outlined, color: t.testo2),
              tooltip: 'Zittisci',
              onPressed: () => _lettore?.ferma(),
            ),
          if (_admin)
            IconButton(
              icon: Icon(Icons.power_settings_new, color: t.testo2),
              tooltip: 'Pod',
              onPressed: _apriPod,
            ),
          // Menu a pannello (2/12/2026): tutte le impostazioni in un solo posto.
          IconButton(
            icon: Icon(Icons.more_horiz, color: t.testo2),
            tooltip: 'Menu',
            onPressed: _apriMenu,
          ),
        ],
      ),
      // SafeArea solo in alto: la barra di scrittura gestisce da sola il bordo
      // basso (colore pieno fino in fondo, niente striscia di sfondo sotto).
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          if (_surrexi != null) _SondaggioBanner(surrexi: _surrexi!),
          Expanded(
            key: _chiaveLista,
            child: RepaintBoundary(
              child: NotificationListener<UserScrollNotification>(
                onNotification: (n) {
                  // Scorrimento a mano mentre arriva la risposta: la chat resta dov'è.
                  if (_occupata) _seguiRisposta = false;
                  return false;
                },
                child: ListView.builder(
                controller: _scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                itemCount: vuota ? 1 : _msgs.length + coda.length,
                itemBuilder: (context, i) {
                  if (vuota) return _inizio(scala);
                  if (i >= _msgs.length) return _bollaInCoda(coda[i - _msgs.length], scala);
                  final x = _msgs[i];
                  final bolla = Bolla(
                    x,
                    scala: scala,
                    mostraTempo: _admin,
                    anteprimaFonti: (_surrexi?.archivio.leggi(Modello.kFontePassi) ?? '1') != '0',
                    inLettura: identical(_inLettura, x),
                    onApriMemoria: _surrexi == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaginaMemoriaPersonale(_surrexi!.personale, significato: _surrexi!.modello.significato, quaderno: _surrexi!.quaderno, archivio: _surrexi!.archivio, surrexi: _surrexi))),
                    onAscolta: x.io || x.pensa || x.inDiretta || x.documento != null || x.testo.trim().isEmpty ? null : () => _ascoltaRisposta(x),
                    onTieniPremuto: (x.io && !x.pensa) || x.domanda != null ? () => _alternaAzioni(x) : null,
                    onRipetiFoto: x.io && x.foto.isNotEmpty ? () => _ripetiFoto(x) : null,
                    azioni: _azioniSotto(x, x.documento != null ? _tastoDocumento(x.documento!) : x.io ? (identical(_azioniAperte, x) ? _azioniMie(x) : null) : (!x.io && !x.pensa && !x.inDiretta && x.domanda != null && (x.riprova || identical(_azioniAperte, x)))
                        ? _azioni(x, i == ultimaRisposta, completa: identical(_azioniAperte, x))
                        : null),
                  );
                  final conSeguito = i == ultimaRisposta && i == _msgs.length - 1 && x.seguito.isNotEmpty && !_occupata && coda.isEmpty
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bolla, _domandeSeguito(x)])
                      : bolla;
                  // La risposta più recente: serve a fermare lo scorrimento al suo inizio.
                  return i == _msgs.length - 1 && !x.io ? KeyedSubtree(key: _chiaveRisposta, child: conSeguito) : conSeguito;
                },
              ),
              ),
            ),
          ),
          if (_risveglio && _admin) _bannerRisveglio(),
          if (_offline && !_risveglio) _bannerOffline(),
          if (_admin && _modo != 'surrexi2') _pulsantiAdmin(),
          KeyedSubtree(
            key: _chiaveBarra,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_fotoInAttesa.isNotEmpty) _anteprimaFoto(),
              if (_modo == 'surrexi2' && _surrexi != null)
                SuggerimentiRichieste(ctl: _ctl, richieste: RichiesteSalvate(_surrexi!.archivio), onScelta: _usaRichiesta),
              _barraScrittura(),
            ]),
          ),
        ]),
      ),
      ),
    );
  }

  /// Chat vuota: saluto e domande di partenza da toccare.
  Widget _inizio(double scala) {
    final t = _t;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sono $_nomeModo.', style: TextStyle(fontSize: 22 * scala, fontWeight: FontWeight.w600, color: t.testo)),
        const SizedBox(height: 4),
        Text('Scrivimi qui sotto, mandami una foto o scegli da dove partire.',
            style: TextStyle(fontSize: 15 * scala, color: t.testo3)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in (_modo == 'allusive' ? const ['Proponimi un enigma', 'Come gioco a Detective?'] : _sug))
            ActionChip(
              label: Text(s, style: TextStyle(fontSize: 13.5, color: t.testo2)),
              backgroundColor: Colors.transparent,
              side: BorderSide(color: t.bordo),
              shape: const StadiumBorder(),
              onPressed: () => _invia(s),
            ),
        ]),
      ]),
    );
  }

  /// Sotto la risposta: tasto per aprire l'app (Mappe, Messaggi, Mail), scelta tra
  /// due risposte e poi le azioni normali.
  Widget? _azioniSotto(Msg x, Widget? normali) {
    final app = _azioniApp[x];
    final confronto = identical(_confronto, x) && _secondaRisposta != null;
    if (app == null && !confronto) return normali;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (app != null) _tastoApp(x, app),
      if (confronto)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SceltaDueRisposte(
            prima: x.testo,
            seconda: _secondaRisposta!,
            formatta: testoFormattato,
            onScelta: (prima) => _sceltaConfronto(x, prima),
          ),
        ),
      if (normali != null) normali,
    ]);
  }

  /// Le azioni sotto una risposta di Surrexi: nascoste finché non si tiene premuta
  /// la risposta. Solo «Riprova» resta sempre visibile quando la risposta è fallita.
  Widget _azioni(Msg x, bool ultima, {bool completa = true}) {
    final t = _t;
    Widget tasto(IconData i, String aiuto, VoidCallback? f, {Color? colore}) => IconButton(
          icon: Icon(i, size: 18, color: colore ?? t.testo3),
          tooltip: aiuto,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          onPressed: f,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (x.riprova)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: _occupata ? null : () => _riprova(x),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Riprova'),
            ),
          ),
        if (_domandaDi(x) case final d? when completa && _testoDomanda(d) != null) ...[
          _tastoTesto(Icons.refresh_rounded, 'Rigenera', _occupata ? null : () => _ripartiDa(d)),
          _tastoTesto(Icons.edit_outlined, 'Modifica', _occupata ? null : () => _modifica(d)),
        ],
        if (completa) ...[
        if (_modo == 'surrexi') tasto(x.voto == true ? Icons.thumb_up_alt : Icons.thumb_up_alt_outlined, 'Buona risposta', () => _vota(x, true),
            colore: x.voto == true ? kViola : null),
        if (_modo == 'surrexi') tasto(x.voto == false ? Icons.thumb_down_alt : Icons.thumb_down_alt_outlined, 'Risposta da migliorare', () => _vota(x, false),
            colore: x.voto == false ? Colors.orangeAccent : null),
        tasto(Icons.copy_rounded, 'Copia', () => _copia(x.testo)),
        tasto(Icons.ios_share, 'Condividi', () => _condividi(x.testo)),
        tasto(Icons.volume_up_outlined, 'Ascolta', () => _ascoltaRisposta(x)),
        if (_modo == 'surrexi2') tasto(Icons.auto_fix_high, 'Azioni rapide', _occupata ? null : () => _azioneRapida(x)),
        if (_modo == 'surrexi2' && _surrexi != null && (_surrexi!.archivio.leggi(Canvas.chiave) ?? '1') != '0')
          tasto(Icons.edit_note, 'Apri nel canvas', _occupata ? null : () => _apriCanvas(x)),
        if (_modo == 'surrexi2' && ultima && !x.riprova) tasto(Icons.compare_arrows, 'Confronta due risposte', _occupata ? null : () => _confronta(x)),
        if (_modo == 'surrexi2' && !x.riprova && _surrexi != null && ConfrontoAffiancato.attivo(_surrexi!.archivio))
          tasto(Icons.vertical_split_outlined, 'Affianca a un\'altra cosa', _occupata ? null : () => _affianca(x)),
        if (_modo == 'surrexi') tasto(Icons.check_circle_outline, 'È giusta', () => _giusta(x)),
        if (_modo == 'surrexi') tasto(Icons.edit_outlined, 'Correggi', () => _correggi(x)),
        if (_modo == 'surrexi') tasto(Icons.flag_outlined, 'Segnala', () => _segnala(x)),
        if (_admin && ultima && _modo == 'surrexi')
          tasto(Icons.help_outline, 'Perché? (admin)',
              _occupata ? null : () => _invia('Perché hai risposto così? Da dove prendi queste informazioni?')),
        ],
      ]),
    );
  }

  Widget _tastoTesto(IconData icona, String etichetta, VoidCallback? f) => TextButton.icon(
        style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            foregroundColor: _t.testo2,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 34)),
        onPressed: f,
        icon: Icon(icona, size: 17),
        label: Text(etichetta, style: const TextStyle(fontSize: 13)),
      );

  /// Azioni sotto un tuo messaggio (tocco prolungato).
  Widget _azioniMie(Msg x) {
    final rifacibile = _testoDomanda(x) != null;
    return Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (rifacibile) _tastoTesto(Icons.edit_outlined, 'Modifica', _occupata ? null : () => _modifica(x)),
      if (rifacibile) _tastoTesto(Icons.refresh_rounded, 'Rigenera', _occupata ? null : () => _ripartiDa(x)),
      _tastoTesto(Icons.copy_rounded, 'Copia', () => _copia(_testoDomanda(x) ?? x.testo)),
    ]);
  }

  Widget _bannerRisveglio() {
    final t = _t;
    final da = _risveglioDa == null ? 0 : DateTime.now().difference(_risveglioDa!).inMinutes;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(14), border: Border.all(color: kOro.withValues(alpha: .5))),
      child: Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kOro)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Surrexi si sta svegliando${da > 0 ? ' (da $da min)' : ''}: di solito ci vogliono alcuni minuti. '
            'Ti avviso io quando è pronta.',
            style: TextStyle(fontSize: 13, color: t.testo2),
          ),
        ),
      ]),
    );
  }

  Widget _bannerOffline() {
    final t = _t;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.wifi_off_rounded, size: 18, color: Colors.orangeAccent),
        const SizedBox(width: 10),
        Expanded(child: Text(
            _coda.isEmpty
                ? 'Sei offline: controlla Wi-Fi o dati mobili.'
                : 'Sei offline: ${_coda.length == 1 ? '1 messaggio in coda parte da solo' : '${_coda.length} messaggi in coda partono da soli'} quando torna la rete.',
            style: TextStyle(fontSize: 13, color: t.testo2))),
        TextButton(onPressed: () => _coda.isEmpty ? _controllaModello() : _provaCoda(), child: const Text('Riprova')),
      ]),
    );
  }

  // Pulsanti rapidi solo per l'admin (1/12/2026): mandano un comando già scritto.
  static const _comandiRapidi = <(String, String)>[
    ('Riepilogo', 'Riepilogo degli enigmi e dei casi Detective'),
    ('Da approvare', 'Quanti feedback sono da approvare?'),
    ('Riaddestra', 'Avvia il riaddestramento ora.'),
    ('Comandi', 'Che comandi hai?'),
  ];

  Widget _pulsantiAdmin() => Container(
        color: _t.sfondo,
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          children: [
            for (final (etichetta, testo) in _comandiRapidi.where((c) => (_modo == 'allusive') == (c.$1 == 'Riepilogo')))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  label: Text(etichetta, style: TextStyle(fontSize: 12, color: _t.testo2)),
                  backgroundColor: Colors.transparent,
                  side: BorderSide(color: _t.bordo),
                  visualDensity: VisualDensity.compact,
                  onPressed: _occupata ? null : () => _invia(testo),
                ),
              ),
          ],
        ),
      );

  // Tasto + (1/12/2026): foto (fotocamera o galleria) o file da far leggere a Surrexi.
  Widget _menuAllega() => PopupMenuButton<String>(
        tooltip: 'Allega',
        icon: Icon(Icons.add, color: _fotoInAttesa.isNotEmpty ? kOro : _t.testo2),
        color: _t.barra,
        enabled: !_occupata,
        onSelected: (v) async {
          if (v == 'web') {
            await _surrexi?.archivio.scrivi('ricerca-web', _ricercaWeb ? '0' : '1');
            if (mounted) setState(() {});
          } else if (v == 'ripasso') {
            _scegliFile(ripasso: true);
          } else if (v == 'interprete') {
            final l = await scegliLinguaInterprete(context);
            if (l == null || !mounted) return;
            setState(() {
              _modoMira.chiudi();
              _modoMira.interprete = l;
            });
            _avviso('Interprete attivo: scrivi o tocca il microfono. Mira traduce tra italiano e ${l.nome.toLowerCase()}.');
          } else if (v == 'file') {
            _scegliFile();
          } else if (v == 'scansione') {
            _scansiona();
          } else if (v == 'verbale') {
            _verbale();
          } else if (v == 'richieste') {
            _richiesteSalvate();
          } else if (v == 'traduci-foto') {
            _traduciFoto();
          } else if (v == 'video') {
            _scegliVideo();
          } else {
            _scegliFoto(v == 'fotocamera' ? ImageSource.camera : ImageSource.gallery);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'fotocamera', child: Text('Scatta una foto')),
          const PopupMenuItem(value: 'galleria', child: Text('Foto dalla galleria')),
          if (_modo != 'allusive') const PopupMenuItem(value: 'file', child: Text('File (PDF, Word, Excel, CSV, testo)')),
          if (_modo == 'surrexi2' && _surrexi != null && (_surrexi!.archivio.leggi(FotogrammiVideo.chiave) ?? '1') != '0')
            const PopupMenuItem(value: 'video', child: Text('Un video (Mira guarda i fotogrammi)')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'ripasso', child: Text('Ripasso da un documento')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'interprete', child: Text('Interprete')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'scansione', child: Text('Scansiona un documento')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'verbale', child: Text('Verbale di una riunione')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'traduci-foto', child: Text('Traduci il testo di una foto')),
          if (_modo == 'surrexi2') const PopupMenuItem(value: 'richieste', child: Text('Richieste salvate')),
          if (_modo != 'allusive') const PopupMenuDivider(),
          if (_modo != 'allusive') CheckedPopupMenuItem(value: 'web', checked: _ricercaWeb, child: const Text('Ricerca web')),
        ],
      );

  /// Video in chat (15/12/2026): fino a 8 fotogrammi distribuiti nel video, con i loro tempi per Mira.
  Future<void> _scegliVideo() async {
    final sessione = _sessione;
    final posto = Surrexi.limiteFoto(_modo) - _fotoInAttesa.length;
    if (posto < 2) {
      _avviso('Togli qualche foto: per un video servono almeno 2 posti.');
      return;
    }
    try {
      final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (x == null) return;
      final c = VideoPlayerController.file(File(x.path));
      Duration durata;
      try {
        await c.initialize();
        durata = c.value.duration;
      } finally {
        await c.dispose();
      }
      final istanti = FotogrammiVideo.istanti(durata, quanti: posto.clamp(2, FotogrammiVideo.massimo));
      _avviso('Prendo ${istanti.length} fotogrammi dal video…');
      final presi = <Uint8List>[];
      final tempi = <int>[];
      for (final ms in istanti) {
        final b = await FcNativeVideoThumbnail().saveThumbnailToBytes(
            srcFile: x.path, width: 1280, height: 1280, quality: 75, at: FcVideoThumbnailTime(ms, FcVideoThumbnailTimeUnit.milliseconds));
        if (b != null) {
          presi.add(AllegatiSurrexi2.preparaFoto(b));
          tempi.add(ms);
        }
      }
      if (!mounted || sessione != _sessione) return;
      if (presi.isEmpty) {
        _avviso('Non riesco a leggere questo video.');
        return;
      }
      setState(() {
        _fotoInAttesa.addAll(presi);
        _notaVideo = FotogrammiVideo.nota(x.name, durata, tempi);
      });
    } catch (_) {
      _avviso('Non riesco ad aprire il video: controlla i permessi dell\'app.');
    }
  }

  Future<void> _scegliFoto(ImageSource origine) async {
    final sessione = _sessione;
    final massimo = Surrexi.limiteFoto(_modo);
    final posto = massimo - _fotoInAttesa.length;
    if (posto <= 0) {
      _avviso('Al massimo $massimo foto per messaggio.');
      return;
    }
    try {
      final picker = ImagePicker();
      final scelte = <XFile>[];
      if (origine == ImageSource.gallery && posto > 1) {
        // limit: la galleria di iOS stessa non lascia scegliere più foto di quante ne entrano.
        scelte.addAll(await picker.pickMultiImage(maxWidth: 1280, maxHeight: 1280, imageQuality: 75, limit: posto));
      } else {
        final x = await picker.pickImage(source: origine, maxWidth: 1280, maxHeight: 1280, imageQuality: 75);
        if (x != null) scelte.add(x);
      }
      if (scelte.isEmpty) return;
      if (scelte.length > posto) _avviso('Ne ho prese $posto: al massimo $massimo foto per messaggio.');
      final dati = <Uint8List>[for (final x in scelte.take(posto)) await x.readAsBytes()];
      if (!mounted || sessione != _sessione) return;
      final pronte = _modo == 'surrexi2' ? dati.map(AllegatiSurrexi2.preparaFoto).toList() : dati;
      setState(() => _fotoInAttesa.addAll(pronte)); // si vede l'anteprima: nessun avviso in basso
    } catch (_) {
      _avviso('Non riesco ad aprire le foto: controlla i permessi dell\'app.');
    }
  }

  Future<void> _ritaglia(int i) async {
    final sessione = _sessione;
    final nuova = await ritagliaFoto(context, _fotoInAttesa[i]);
    if (nuova != null && mounted && sessione == _sessione && i < _fotoInAttesa.length) {
      try {
        final foto = _modo == 'surrexi2' ? AllegatiSurrexi2.preparaFoto(nuova) : nuova;
        setState(() => _fotoInAttesa[i] = foto);
      } on FormatException catch (e) {
        _avviso(e.message);
      }
    }
  }

  /// Scansione di documenti (6/12/2026): si fotografano le pagine una dopo l'altra,
  /// il telefono le pulisce e ne fa un PDF; Mira trascrive ogni pagina (una foto per
  /// richiesta, a piena risoluzione) e il testo resta allegato alla prossima domanda.
  Future<void> _scansiona() async {
    final a = _surrexi;
    if (a == null || _occupata) return;
    final sessione = _sessione;
    final grezze = <Uint8List>[];
    try {
      while (grezze.length < Scansione.massimoPagine) {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2200, maxHeight: 2200, imageQuality: 88);
        if (!mounted || sessione != _sessione) return;
        if (x == null) break;
        grezze.add(await x.readAsBytes());
        if (!mounted || grezze.length >= Scansione.massimoPagine) break;
        final altra = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Pagina ${grezze.length} acquisita'),
            content: const Text('Fotografa la pagina dall\'alto, ben illuminata e intera.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Fine')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Aggiungi pagina')),
            ],
          ),
        );
        if (altra != true) break;
      }
    } catch (_) {
      _avviso('Non riesco ad aprire la fotocamera: controlla i permessi dell\'app.');
      return;
    }
    if (grezze.isEmpty || !mounted || sessione != _sessione || _occupata) return;
    final op = ++_operazioneDocumento;
    bool attiva() => mounted && sessione == _sessione && op == _operazioneDocumento;
    final n = grezze.length;
    setState(() {
      _occupata = _documentoInCorso = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, '📄 Scansione · ${n == 1 ? '1 pagina' : '$n pagine'}'));
      _msgs.add(Msg(false, 'Preparo il PDF…', pensa: true));
    });
    _giu();
    void stato(String t) {
      if (!attiva()) return;
      setState(() {
        final i = _msgs.lastIndexWhere((m) => m.pensa);
        if (i >= 0) _msgs[i] = Msg(false, t, pensa: true);
      });
    }
    String esito;
    String? allegato;
    try {
      final pulite = [for (final g in grezze) await compute(Scansione.pulisci, g)];
      if (!attiva()) return;
      final ora = DateTime.now();
      String due(int v) => v.toString().padLeft(2, '0');
      final nome = 'Scansione ${ora.year}-${due(ora.month)}-${due(ora.day)} ${due(ora.hour)}.${due(ora.minute)}.pdf';
      allegato = await DocumentiChat.salva(DocumentoGenerato(nome, await compute(Scansione.pdf, pulite)));
      final testi = <String>[];
      for (var i = 0; i < n; i++) {
        stato('$_nomeModo sta leggendo la pagina ${i + 1} di $n…');
        final foto = AllegatiSurrexi2.preparaFoto(pulite[i]);
        testi.add(await a.modello.chiedi([Turno(true, Scansione.istruzioneTrascrivi, ['data:image/jpeg;base64,${base64Encode(foto)}'])],
            maxToken: 2000, personalita: 'surrexi2'));
        if (!attiva()) return;
      }
      _file2InAttesa
        ..clear()
        ..add(DocumentoLungo(nome, Scansione.testo(testi)));
      final lungo = _file2InAttesa.single.lungo;
      esito = 'Ho letto ${n == 1 ? 'la pagina' : 'le $n pagine'}: il PDF è qui sotto e il testo è allegato alla prossima domanda. '
          '${lungo ? 'Il documento è lungo: a ogni domanda leggo le parti utili. ' : ''}Cosa vuoi sapere?';
    } catch (e) {
      if (!attiva()) return;
      esito = allegato == null
          ? 'Non sono riuscita a preparare la scansione. Riprova con foto più nitide.'
          : 'Il PDF è pronto, ma non sono riuscita a leggere le pagine${e is String ? ': $e' : '.'}';
    }
    if (!attiva()) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: allegato));
      _occupata = _documentoInCorso = false;
    });
    _salvaConversazione();
    _giu();
    _focus.requestFocus();
  }

  /// Verbale di una riunione (6/12/2026): la dettatura dell'iPhone trascrive (anche a
  /// lungo, ripartendo da sola), poi Mira prende appunti parte per parte e scrive il
  /// verbale con riassunto, decisioni e cose da fare. La trascrizione si può salvare.
  Future<void> _verbale() async {
    final a = _surrexi;
    if (a == null || _occupata) return;
    if (_conversazione) {
      setState(() => _conversazione = false);
      await _fermaAscolto(invia: false);
    }
    await _lettore?.ferma();
    if (!mounted) return;
    final sessione = _sessione;
    final reg = await apriVerbale(context);
    if (reg == null || !mounted || sessione != _sessione || _occupata) return;
    final op = ++_operazioneDocumento;
    bool attiva() => mounted && sessione == _sessione && op == _operazioneDocumento;
    final parti = Verbale.parti(reg.testo);
    final titolo = '🎙 Verbale della riunione · ${Verbale.durata(reg.durata)}';
    setState(() {
      _occupata = _documentoInCorso = true;
      _azioniAperte = null;
      _msgs.add(Msg(true, titolo));
      _msgs.add(Msg(false, '$_nomeModo sta scrivendo il verbale…', pensa: true));
    });
    _giu();
    String? trascrizione;
    String esito;
    // La trascrizione si salva a parte: se il salvataggio non riesce, il verbale si scrive lo stesso.
    try {
      final ora = DateTime.now();
      String due(int v) => v.toString().padLeft(2, '0');
      trascrizione = await DocumentiChat.salva(DocumentoGenerato(
          'Trascrizione_riunione_${ora.year}-${due(ora.month)}-${due(ora.day)}_${due(ora.hour)}${due(ora.minute)}.txt',
          Uint8List.fromList(utf8.encode(reg.testo))));
    } catch (_) {}
    // Se il modello è occupato (per esempio con i lavori di Allusive) si riprova dopo qualche secondo.
    Future<String> chiedi(String testo, int maxToken) async {
      for (var tentativo = 1;; tentativo++) {
        try {
          return await a.modello.chiedi([Turno(true, testo)], maxToken: maxToken, personalita: 'surrexi2');
        } catch (e) {
          if (tentativo >= 3 || !attiva() || (e is String && e.contains('supera'))) rethrow;
          await Future<void>.delayed(Duration(seconds: 8 * tentativo));
        }
      }
    }
    try {
      final appunti = <String>[];
      for (var i = 0; i < parti.length; i++) {
        if (parti.length > 1 && attiva()) {
          setState(() {
            final k = _msgs.lastIndexWhere((m) => m.pensa);
            if (k >= 0) _msgs[k] = Msg(false, '$_nomeModo sta leggendo la parte ${i + 1} di ${parti.length}…', pensa: true);
          });
        }
        appunti.add(await chiedi(Verbale.richiestaParte(parti[i], i, parti.length), parti.length == 1 ? 2500 : 900));
        if (!attiva()) return;
      }
      esito = parti.length == 1
          ? appunti.single
          : await chiedi(Verbale.richiestaUnione(Verbale.accorcia(appunti)), 2500);
      // Il verbale entra nella storia della chat: si può chiedere «mettilo in un Word».
      a.storia
        ..add(Turno(true, titolo))
        ..add(Turno(false, esito));
    } catch (e) {
      final motivo = e is String ? ': $e' : '.';
      esito = trascrizione == null
          ? 'Non sono riuscita a scrivere il verbale$motivo Ecco la trascrizione, così non va persa:\n\n${reg.testo}'
          : 'La trascrizione è salvata qui sotto, ma non sono riuscita a scrivere il verbale$motivo Riprova più tardi.';
    }
    if (!attiva()) return;
    setState(() {
      _msgs.removeWhere((m) => m.pensa);
      _msgs.add(Msg(false, esito, documento: trascrizione, domanda: titolo));
      _occupata = _documentoInCorso = false;
    });
    _salvaConversazione();
    _giu();
  }

  Future<void> _scegliFile({bool ripasso = false}) async {
    final sessione = _sessione;
    final a = _surrexi;
    if (a == null) return;
    try {
      final mira = _modo == 'surrexi2';
      final posto = AllegatiSurrexi2.massimoFile - _file2InAttesa.length;
      if (mira && !ripasso && posto <= 0) {
        _avviso('Al massimo ${AllegatiSurrexi2.massimoFile} file per messaggio.');
        return;
      }
      final r = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: LettoreFile.estensioni, withData: true, allowMultiple: mira && !ripasso && posto > 1);
      if (!mounted || sessione != _sessione || r == null || r.files.isEmpty) return;
      if (mira && ripasso) {
        // Ripasso da un documento: Mira interroga sul file, una domanda alla volta.
        final f = r.files.first;
        if (f.bytes == null) return;
        if (f.size > AllegatiSurrexi2.byteFile) {
          _avviso('File troppo grande per Mira (massimo 5 MB).');
          return;
        }
        try {
          _avviaRipasso(f.name, LettoreFile.leggi(f.name, f.bytes!));
        } on FormatException catch (e) {
          _avviso(e.message);
        } catch (_) {
          _avviso('Non sono riuscita a leggere il file.');
        }
        return;
      }
      if (mira) {
        // Con Mira si possono allegare più file allo stesso messaggio (per esempio per confrontarli).
        if (r.files.length > posto) _avviso('Ne ho presi $posto: al massimo ${AllegatiSurrexi2.massimoFile} file per messaggio.');
        final presi = <DocumentoLungo>[];
        for (final f in r.files.take(posto)) {
          if (f.bytes == null) continue;
          if (f.size > AllegatiSurrexi2.byteFile) {
            _avviso('${f.name}: troppo grande per Mira (massimo 5 MB).');
            continue;
          }
          // Modulo PDF compilabile (15/12/2026): si tengono i byte per riempirlo dopo.
          if (f.name.toLowerCase().endsWith('.pdf') && (_surrexi?.archivio.leggi(ModuloPdf.chiave) ?? '1') != '0') {
            try {
              final campi = ModuliPdf.campi(f.bytes!);
              if (campi.isNotEmpty) {
                _moduloPdf = (nome: f.name, byte: f.bytes!, campi: campi);
                _avviso('È un modulo con ${campi.length} campi: scrivi «compilalo» e Mira lo riempie con te.');
              }
            } catch (_) {}
          }
          try {
            final testo = LettoreFile.leggi(f.name, f.bytes!);
            final p = AllegatiSurrexi2.preparaFile(f.name, testo); // controlla che ci sia testo
            presi.add(DocumentoLungo(p.nome, testo));
          } on FormatException catch (e) {
            _avviso('${f.name}: ${e.message}');
          } catch (_) {
            _avviso('Non sono riuscita a leggere ${f.name}.');
          }
        }
        if (presi.isEmpty || !mounted || sessione != _sessione) return;
        setState(() => _file2InAttesa.addAll(presi));
        _focus.requestFocus();
        return;
      }
      final f = r.files.single;
      if (f.bytes == null) return;
      if (f.size > 15 * 1024 * 1024) {
        _avviso('File troppo grande (massimo 15 MB).');
        return;
      }
      setState(() {
        _occupata = true;
        _msgs.add(Msg(true, '📎 ${f.name}'));
        _msgs.add(Msg(false, 'Surrexi sta leggendo il file…', pensa: true));
      });
      _giu();
      final testo = LettoreFile.leggi(f.name, f.bytes!);
      final esito = await a.modello.mandaFile(f.name, testo);
      if (!mounted || sessione != _sessione) return;
      setState(() {
        _msgs.removeWhere((x) => x.pensa);
        _msgs.add(Msg(false, esito));
        _occupata = false;
      });
    } catch (e) {
      if (!mounted || sessione != _sessione) return;
      setState(() {
        _msgs.removeWhere((x) => x.pensa);
        _msgs.add(Msg(false, e is String ? e : 'Non sono riuscita a leggere il file.'));
        _occupata = false;
      });
    }
    _giu();
    _salvaConversazione();
  }

  /// Anteprima delle foto prima dell'invio: tocca per ingrandire, ✂ per
  /// ritagliare, X per togliere. La domanda si scrive nella barra della chat.
  Widget _anteprimaFoto() {
    final t = _t;
    return Container(
      color: t.sfondo,
      padding: const EdgeInsets.fromLTRB(14, 6, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 78,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < _fotoInAttesa.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Stack(children: [
                  GestureDetector(
                    onTap: () => apriFoto(context, _fotoInAttesa[i]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_fotoInAttesa[i], height: 74, width: 74, fit: BoxFit.cover, cacheHeight: 160),
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: Semantics(button: true, label: 'Togli la foto ${i + 1}', excludeSemantics: true, child: GestureDetector(
                      onTap: () => setState(() => _fotoInAttesa.removeAt(i)),
                      child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                    )),
                  ),
                  Positioned(
                    left: 2,
                    bottom: 2,
                    child: Semantics(button: true, label: 'Ritaglia la foto ${i + 1}', excludeSemantics: true, child: GestureDetector(
                      onTap: () => _ritaglia(i),
                      child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.crop, size: 13, color: Colors.white)),
                    )),
                  ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  bool get _ricercaWeb => (_surrexi?.archivio.leggi('ricerca-web') ?? '1') != '0';

  static const _limiteCaratteri = 4000;
  static const _nomiLunghezza = {'normale': 'Normale', 'breve': 'Breve', 'dettagliata': 'Dettagliata', 'una_frase': '1 frase'};

  /// Tasto accanto alla casella (solo Mira): cambia l'intensità di pensiero con un tocco.
  Future<void> _cambiaPensiero() async {
    final s = _surrexi?.stile;
    if (s == null) return;
    const giro = ['basso', 'medio', 'alto', 'max'];
    await s.impostaPensiero(giro[(giro.indexOf(s.pensiero) + 1) % giro.length]);
    _vibra('click');
    if (mounted) setState(() {});
  }

  /// Tasto accanto alla casella: cambia la lunghezza delle risposte con un tocco.
  Future<void> _cambiaLunghezza() async {
    final s = _surrexi?.stile;
    if (s == null) return;
    const giro = ['normale', 'breve', 'dettagliata', 'una_frase'];
    final prossima = giro[(giro.indexOf(s.lunghezza) + 1) % giro.length];
    await s.impostaLunghezza(prossima);
    _vibra('click');
    if (mounted) setState(() {});
  }

  /// Tasto piccolo a pillola sopra la casella di scrittura.
  Widget _chip(Tinte t, IconData icona, String testo, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(border: Border.all(color: t.bordo), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icona, size: 15, color: t.testo3),
            const SizedBox(width: 4),
            Flexible(
              child: Text(testo, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: t.testo2)),
            ),
          ]),
        ),
      );

  Widget _barraScrittura() {
    final t = _t;
    final n = _ctl.text.characters.length;
    final lunghezza = _surrexi?.stile.lunghezza ?? 'normale';
    return Container(
      color: t.sfondo,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: Row(children: [
                  // Lunghezza delle risposte: breve / dettagliata / una frase.
                  Flexible(
                    child: _chip(t, Icons.short_text_rounded, 'Risposta: ${_nomiLunghezza[lunghezza]}', _cambiaLunghezza),
                  ),
                  // Intensità di pensiero di Mira: basso / medio / alto / max.
                  if (_modo == 'surrexi2') ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: _chip(t, Icons.psychology_outlined,
                          'Pensiero: ${Stile.pensieri[_surrexi?.stile.pensiero ?? 'basso']}', _cambiaPensiero),
                    ),
                  ],
                ]),
              ),
              const SizedBox(width: 6),
              // Contatore dei caratteri (diventa arancione vicino al limite).
              if (n > 0)
                Text('$n / $_limiteCaratteri',
                    style: TextStyle(fontSize: 11, color: n > _limiteCaratteri * .9 ? Colors.orangeAccent : t.testo3)),
            ]),
            if (_modo == 'surrexi2' && _modoMira.attivo)
              BarraModoMira(modo: _modoMira, colore: t.testo2, onTermina: _terminaModoMira,
                  onScambia: () => setState(() => _modoMira.parlaAltro = !_modoMira.parlaAltro)),
            for (final (i, allegato) in _file2InAttesa.indexed)
              ListTile(
                dense: true,
                leading: const Icon(Icons.attach_file),
                title: Text(allegato.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(_file2InAttesa.length > 1
                    ? (_estrattiFile[i].troncato ? 'Estratto iniziale: il file è più lungo' : 'Pronto da inviare')
                    : allegato.troncato
                        ? 'File enorme: Mira userà solo il primo ${DocumentoLungo.byteMassimo ~/ (1024 * 1024)} MB di testo'
                        : allegato.lungo
                            ? 'Documento lungo (${allegato.pezzi.length} parti): a ogni domanda Mira legge le parti utili'
                            : 'Pronto da inviare'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  // Ripasso (6/12/2026): Mira interroga sul file, una domanda alla volta.
                  if (_file2InAttesa.length == 1)
                    TextButton.icon(
                      onPressed: _occupata ? null : () => _avviaRipasso(allegato.nome, allegato.testo),
                      icon: const Icon(Icons.school_outlined, size: 18),
                      label: const Text('Ripassa'),
                    ),
                  IconButton(tooltip: 'Togli allegato', onPressed: () => setState(() => _file2InAttesa.removeAt(i)), icon: const Icon(Icons.close)),
                ]),
              ),
            // Due o più file o foto in attesa: si possono aprire una accanto all'altra (14/12/2026).
            if (_modo == 'surrexi2' && _fotoInAttesa.length + _file2InAttesa.length >= 2 &&
                _surrexi != null && ConfrontoAffiancato.attivo(_surrexi!.archivio))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _occupata ? null : () => _affianca(),
                  icon: const Icon(Icons.vertical_split_outlined, size: 18),
                  label: const Text('Apri affiancati e confronta'),
                ),
              ),
            if (_file2InAttesa.isEmpty)
              if (_surrexi?.documento case final attivo? when _modo == 'surrexi2')
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(attivo.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: const Text('Mira lo consulta quando la domanda lo riguarda'),
                  trailing: IconButton(
                      tooltip: 'Togli documento',
                      onPressed: () => setState(() => _surrexi?.togliDocumento(conversazione: _conv)),
                      icon: const Icon(Icons.close)),
              ),
            const SizedBox(height: 4),
            Container(
              decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(26)),
              padding: const EdgeInsets.fromLTRB(2, 2, 6, 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                _menuAllega(),
                Expanded(
                  child: TextField(
                    controller: _ctl,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: _limiteCaratteri,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    textInputAction: TextInputAction.newline,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(fontSize: 16, color: t.testo),
                    decoration: InputDecoration(
                      hintText: _ascolto
                          ? 'Ti ascolto…'
                          : _occupata && _rispostaInCorso && _modo == 'surrexi2' && !_modoMira.attivo &&
                                  _surrexi != null && CorrezioneInCorsa.attiva(_surrexi!.archivio)
                              ? 'Scrivi una correzione: Mira si ferma e riparte'
                          : (_conversazione
                              ? 'Conversazione a voce…'
                              : (_fotoInAttesa.isNotEmpty ? 'Cosa vuoi sapere delle foto?' : (_file2InAttesa.isNotEmpty ? (_file2InAttesa.length == 1 ? 'Cosa vuoi sapere del file?' : 'Cosa vuoi sapere dei file?') : 'Scrivi a $_nomeModo'))),
                      hintStyle: TextStyle(color: t.testo3),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
                    ),
                  ),
                ),
                // Dettatura: tieni premuto per dettare il messaggio; tocco = conversazione a voce.
                IconButton(
                  icon: Icon(_conversazione ? Icons.mic : Icons.mic_none,
                      color: _conversazione ? (_ascolto ? Colors.redAccent : const Color(0xFFFF8A9A)) : t.testo2),
                  tooltip: _conversazione ? 'Conversazione a voce attiva: tocca per terminare' : 'Parla con $_nomeModo',
                  onPressed: _microfono,
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4, left: 2),
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: IconButton.filled(
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        backgroundColor: t.invio,
                        disabledBackgroundColor: t.bordo,
                      ),
                      // Mentre Surrexi scrive, il tasto diventa «ferma»; con Mira, se nella casella
                      // c'è una correzione, «ferma e correggi» (14/12/2026).
                      icon: Icon(_correggibile ? Icons.edit_note_rounded : (_occupata ? Icons.stop_rounded : Icons.arrow_upward_rounded),
                          size: 22, color: t.invioIcona),
                      tooltip: _correggibile ? 'Ferma e correggi' : (_occupata ? 'Ferma la risposta' : 'Invia'),
                      onPressed: _correggibile ? _correggiInCorsa : (_occupata ? _ferma : () => _invia()),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Sondaggio rapido (idea pannello admin "sondaggio rapido agli utenti"):
/// se l'admin ne ha aperto uno, compare qui sopra la chat finché non si
/// vota (poi resta nascosto su questo telefono, vedi _votatoKey).
/// Finestra «Modifica messaggio». Tiene lei la casella di testo, così questa
/// resta valida anche durante l'animazione di chiusura.
class _DialogoModifica extends StatefulWidget {
  final String testo;
  final int limite;
  const _DialogoModifica(this.testo, this.limite);
  @override
  State<_DialogoModifica> createState() => _DialogoModificaState();
}

class _DialogoModificaState extends State<_DialogoModifica> {
  late final _ctl = TextEditingController(text: widget.testo);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Modifica messaggio'),
        content: TextField(
            controller: _ctl,
            autofocus: true,
            maxLines: 8,
            minLines: 2,
            maxLength: widget.limite,
            decoration: InputDecoration(
                filled: true,
                helperText: 'I messaggi successivi verranno sostituiti.',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, _ctl.text.trim()), child: const Text('Invia')),
        ],
      );
}

class _SondaggioBanner extends StatefulWidget {
  final Surrexi surrexi;
  const _SondaggioBanner({required this.surrexi});
  @override
  State<_SondaggioBanner> createState() => _SondaggioBannerState();
}

class _SondaggioBannerState extends State<_SondaggioBanner> {
  final _http = http.Client();
  Map<String, dynamic>? _sondaggio;
  bool _votato = false;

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

  String _votatoKey(int id) => 'sondaggio-votato-$id';

  Future<void> _carica() async {
    try {
      final base = widget.surrexi.modello.serverBase;
      final r = await _http.get(Uri.parse('$base/api/surrexi/sondaggio-attivo')).timeout(const Duration(seconds: 10));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final s = j['sondaggio'] as Map<String, dynamic>?;
      if (!mounted || s == null) return;
      final id = (s['id'] as num).toInt();
      setState(() {
        _sondaggio = s;
        _votato = widget.surrexi.archivio.leggi(_votatoKey(id)) == '1';
      });
    } catch (_) {
      // niente di grave: il banner resta semplicemente invisibile
    }
  }

  Future<void> _vota(int opzione) async {
    final s = _sondaggio;
    if (s == null) return;
    final id = (s['id'] as num).toInt();
    try {
      final base = widget.surrexi.modello.serverBase;
      await _http
          .post(
            Uri.parse('$base/api/surrexi/sondaggio-vota'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'dispositivo': widget.surrexi.feedback.dispositivo, 'opzione': opzione}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
    await widget.surrexi.archivio.scrivi(_votatoKey(id), '1');
    if (mounted) setState(() => _votato = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = _sondaggio;
    if (s == null || _votato) return const SizedBox.shrink();
    final opzioni = (s['opzioni'] as List?) ?? const [];
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Tinte.di(context).barra, borderRadius: BorderRadius.circular(14), border: Border.all(color: kViola)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s['domanda'] as String? ?? '', style: TextStyle(color: Tinte.di(context).testo, fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int i = 0; i < opzioni.length; i++)
              OutlinedButton(
                onPressed: () => _vota(i),
                child: Text(opzioni[i] as String, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ]),
    );
  }
}
