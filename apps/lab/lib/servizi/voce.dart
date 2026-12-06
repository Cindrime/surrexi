import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:surrexi_core/surrexi_core.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'senza_chiavi.dart';

/// Parlare con Surrexi a voce (30/11/2026).
///
/// - [Dettatura]: il riconoscimento vocale dell'iPhone trasforma in testo
///   quello che dici (stessa libreria della dettatura nel gioco AFFINITY).
/// - [Lettore]: legge ad alta voce le risposte con la voce di Surrexi, sintetizzata
///   sul pod. Il testo viene diviso in frasi: la prima suona appena è pronta e
///   intanto si prepara la successiva, così non si aspetta tutta la risposta.
class Dettatura {
  static final SpeechToText _stt = SpeechToText();
  static bool? _pronta;

  // Ascolto in corso (2/12/2026): dalla seconda frase in poi, su iPhone, il riconoscimento
  // a volte finiva (pausa senza risultato finale, oppure errore dopo che la voce di Surrexi
  // aveva usato l'audio) senza mai dire «finito»: il microfono restava rosso e la conversazione
  // non andava avanti. Ora la fine arriva sempre, anche dallo stato o da un errore.
  static void Function(String testo, bool finito)? _cb;
  static String _ultimo = '';

  static void _chiudi() {
    final cb = _cb;
    _cb = null;
    cb?.call(_ultimo, true);
  }

  static Future<bool> prepara() async {
    if (_pronta == true) return true;
    try {
      _pronta = await _stt.initialize(
        onError: (_) => _chiudi(),
        onStatus: (s) {
          if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) _chiudi();
        },
      );
    } catch (_) {
      _pronta = false;
    }
    return _pronta!;
  }

  static bool get ascolta => _stt.isListening;

  /// Ascolta una frase: [onTesto] riceve il testo man mano, con finito=true
  /// quando hai smesso di parlare (circa un secondo di pausa), dopo 60 secondi, o se
  /// il riconoscimento si ferma da solo. «finito» arriva una volta sola.
  /// [localeId]: lingua del riconoscimento (l'interprete di Mira la cambia a ogni turno).
  static Future<void> avvia(void Function(String testo, bool finito) onTesto, {String localeId = 'it_IT'}) async {
    _ultimo = '';
    _cb = onTesto;
    try {
      await _stt.listen(
        onResult: (SpeechRecognitionResult r) {
          if (_cb == null) return;
          _ultimo = r.recognizedWords;
          if (r.finalResult) {
            _chiudi();
          } else {
            _cb?.call(_ultimo, false);
          }
        },
        localeId: localeId,
        listenFor: const Duration(seconds: 60),
        // 2/12/2026: da 2 s a 1,1 s di silenzio per capire che hai finito di parlare
        pauseFor: const Duration(milliseconds: 1100),
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true),
      );
    } catch (_) {
      _chiudi();
    }
  }

  static Future<void> ferma() async {
    _cb = null; // chi ferma a mano non vuole un «finito» in più
    try {
      await _stt.stop();
    } catch (_) {}
  }
}

class Lettore {
  Lettore(this._modello);
  final Modello _modello;
  final AudioPlayer _player = AudioPlayer()..setReleaseMode(ReleaseMode.stop);
  int _giro = 0; // cambia a ogni nuova lettura o stop: le vecchie si fermano da sole

  /// true mentre sta leggendo una risposta.
  bool parlando = false;
  void Function()? onCambio;

  /// Divide il testo in frasi brevi (al massimo ~300 caratteri ciascuna).
  /// Con [primaCorta] il primo pezzo resta breve (frase da sola, spezzata
  /// alla prima virgola se lunga): così la voce parte prima.
  static List<String> frasi(String testo, {bool primaCorta = false}) {
    final pulito = testo
        .replaceAll(RegExp(r'[*_#`>]'), '')
        .replaceAll(RegExp(r'\[([^\]]*)\]\([^)]*\)'), r'$1')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final pezzi = RegExp(r'[^.!?…]+[.!?…]+["»”]?|[^.!?…]+$').allMatches(pulito).map((m) => m[0]!.trim()).toList();
    final out = <String>[];
    if (primaCorta && pezzi.isNotEmpty) {
      final p = pezzi.removeAt(0);
      // 2/12/2026: prima a 90 caratteri; più corto = la sintesi della prima frase finisce prima
      final virgola = p.length > 50 ? p.indexOf(RegExp(r'[,;:]\s'), 12) : -1;
      if (virgola > 0 && virgola < p.length - 15) {
        out.add(p.substring(0, virgola + 1).trim());
        pezzi.insert(0, p.substring(virgola + 1).trim());
      } else {
        out.add(p);
      }
    }
    var corrente = '';
    for (final p in pezzi) {
      if (p.isEmpty) continue;
      if (corrente.isEmpty) {
        corrente = p;
      } else if (corrente.length + p.length < 140) {
        corrente = '$corrente $p'; // frasi molto corte insieme: suonano più naturali
      } else {
        out.add(corrente);
        corrente = p;
      }
    }
    if (corrente.isNotEmpty) out.add(corrente);
    return out
        .expand((f) => f.length <= 300
            ? [f]
            : RegExp(r'.{1,300}(\s|$)').allMatches(f).map((m) => m[0]!.trim()).where((s) => s.isNotEmpty))
        .toList();
  }

  /// Legge [testo] ad alta voce tutto insieme. Restituisce un messaggio
  /// d'errore se la voce non è disponibile, altrimenti null a lettura finita.
  Future<String?> leggi(String testo, {bool frasiIntere = false}) async {
    await inizia(frasiIntere: frasiIntere);
    aggiungi(testo);
    return concludi();
  }

  // --- Lettura in diretta (streaming, 30/11/2026) ---------------------------
  // inizia() → aggiungi(testoFinora) a ogni pezzo → concludi(): ogni frase
  // completa viene sintetizzata e suonata appena pronta, mentre Surrexi sta
  // ancora scrivendo il resto.
  final List<_Frase> _coda = [];
  int _consumato = 0;
  bool _frasiIntere = false;
  bool _chiusa = true;
  Completer<void>? _novita;
  Completer<String?>? _finito;

  Future<void> inizia({bool frasiIntere = false}) async {
    await ferma();
    _frasiIntere = frasiIntere;
    _giro++;
    _segnalaStop();
    _coda.clear();
    _consumato = 0;
    _chiusa = false;
    _finito = Completer<String?>();
    _ciclo(_giro);
  }

  /// [testoFinora] è tutto il testo scritto finora: si prendono le frasi nuove
  /// già concluse (punto, ! o ? seguiti da spazio).
  void aggiungi(String testoFinora, {bool tutto = false}) {
    if (_chiusa || testoFinora.length <= _consumato) return;
    final nuovo = testoFinora.substring(_consumato);
    var fine = nuovo.length;
    if (!tutto) {
      // 。！？ per cinese e giapponese (interprete): lì dopo il punto non c'è spazio
      final m = RegExp(r'[.!?…]["»”)]?\s|[。！？]').allMatches(nuovo);
      if (m.isEmpty) {
        // 2/12/2026: per il primissimo pezzo basta una virgola dopo almeno 25 caratteri:
        // la voce parte senza aspettare la fine di una frase lunga
        final v = !_frasiIntere && _consumato == 0 ? RegExp(r'[,;:]\s').allMatches(nuovo).where((x) => x.end >= 25).firstOrNull : null;
        if (v == null) return;
        fine = v.end;
      } else {
        fine = m.last.end;
      }
      if (fine < 12 && !nuovo.contains('\n')) return; // evita di partire con "Ok." da solo
    }
    final pezzo = nuovo.substring(0, fine);
    final prima = _consumato == 0;
    _consumato += fine;
    // La voce non legge i simboli del Markdown (asterischi, cancelletti, trattini d'elenco).
    final parlato = pezzo
        .replaceAll(RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '')
        .replaceAll(RegExp(r'[*_`]{1,3}'), '');
    _coda.addAll(frasi(parlato, primaCorta: prima && !_frasiIntere).map(_Frase.new));
    _prepara();
    _segnala();
  }

  /// Il testo è finito: legge anche l'ultimo pezzo. Il Future si completa
  /// quando ha finito di parlare (null) o con il messaggio d'errore.
  Future<String?> concludi([String? testoCompleto]) {
    if (testoCompleto != null) aggiungi(testoCompleto, tutto: true);
    _chiusa = true;
    _segnala();
    return _finito?.future ?? Future.value(null);
  }

  /// Chiede subito al server l'audio delle prossime frasi in coda: il pod le
  /// genera una dopo l'altra mentre la precedente sta suonando.
  void _prepara() {
    if (!_flussoNo) return; // con la voce a flusso le frasi si chiedono una alla volta, in ordine
    for (final f in _coda.take(2)) {
      f.audio ??= _modello.parla(f.testo);
    }
  }

  void _segnala() {
    final n = _novita;
    if (n != null && !n.isCompleted) n.complete();
  }

  Future<void> _ciclo(int giro) async {
    _imposta(true);
    String? errore;
    try {
      var i = 0;
      while (giro == _giro) {
        if (_coda.isEmpty) {
          if (_chiusa) break;
          _novita = Completer<void>();
          await Future.any([_novita!.future, _attendiStop(giro)]);
          continue;
        }
        final frase = _coda.removeAt(0);
        // Voce a flusso (2/12/2026): i pezzi di audio suonano mentre il pod li genera.
        // Non si aspetta la fine della frase: si passa subito a chiedere la successiva.
        if (!_flussoNo && frase.audio == null) {
          try {
            await _suonaFlusso(frase.testo, giro);
            continue;
          } catch (e) {
            if (giro != _giro) break;
            // strada che non c'è (pod o server vecchi): da qui in poi si usa il file .wav
            final t = e.toString();
            if (t.contains('(404)') || t.contains('(405)')) _flussoNo = true;
          }
        }
        await _aspettaFineSuono(giro);
        if (giro != _giro) break;
        final audio = await (frase.audio ??= _modello.parla(frase.testo));
        if (giro != _giro) break;
        // mentre questa suona, si preparano già le successive
        _prepara();
        // Su iOS il lettore deve riconoscere il formato: con i byte grezzi
        // non suonava nulla. Ogni frase va in un file .wav temporaneo.
        final file = await _fileTemporaneo(i++ % 3);
        await file.writeAsBytes(audio, flush: true);
        final fine = Completer<void>();
        final sub = _player.onPlayerComplete.listen((_) {
          if (!fine.isCompleted) fine.complete();
        });
        // Dopo il microfono iOS tende a mandare l'audio all'auricolare (quasi
        // muto): si chiede ogni volta l'altoparlante.
        try {
          await _player.setAudioContext(AudioContextConfig(route: AudioContextConfigRoute.speaker).build());
        } catch (_) {}
        await _player.play(DeviceFileSource(file.path));
        await Future.any([fine.future, _attendiStop(giro)]);
        await sub.cancel();
      }
      // finito di chiedere: si aspetta che l'ultimo pezzo a flusso abbia finito di suonare
      await _aspettaFineSuono(giro);
    } catch (e) {
      if (e is String) {
        errore = e;
      } else {
        final testo = senzaChiavi(e);
        errore = 'La voce di Surrexi non è disponibile: ${testo.length > 160 ? testo.substring(0, 160) : testo}';
      }
    } finally {
      if (giro == _giro) await _chiudiFlusso(); // se nel frattempo è partita un'altra lettura, il lettore è suo
      if (giro == _giro) _imposta(false);
      final f = _finito;
      if (f != null && !f.isCompleted) f.complete(errore);
    }
  }

  // --- Voce a flusso (2/12/2026) ---------------------------------------------
  bool _flussoNo = false; // true se server o pod non hanno ancora la strada a flusso
  bool _pcmPronto = false;
  int _campioni = 24000;
  DateTime _fineSuono = DateTime.fromMillisecondsSinceEpoch(0); // quando finisce l'audio già dato al lettore

  Future<void> _suonaFlusso(String testo, int giro) async {
    var resto = Uint8List(0); // un byte avanzato se un pezzo arriva spezzato a metà campione
    await for (final pezzo in _modello.parlaFlusso(testo, onCampioni: (c) => _campioni = c)) {
      if (giro != _giro) break;
      if (!_pcmPronto) {
        await FlutterPcmSound.setup(sampleRate: _campioni, channelCount: 1, iosAudioCategory: IosAudioCategory.playback);
        _pcmPronto = true;
      }
      final b = resto.isEmpty ? pezzo : Uint8List.fromList([...resto, ...pezzo]);
      final pari = b.length & ~1;
      resto = Uint8List.fromList(b.sublist(pari));
      if (pari == 0) continue;
      await FlutterPcmSound.feed(PcmArrayInt16(bytes: ByteData.sublistView(Uint8List.fromList(b.sublist(0, pari)))));
      final durata = Duration(microseconds: (pari ~/ 2) * 1000000 ~/ _campioni);
      final ora = DateTime.now();
      _fineSuono = (_fineSuono.isAfter(ora) ? _fineSuono : ora).add(durata);
    }
  }

  Future<void> _aspettaFineSuono(int giro) async {
    final resta = _fineSuono.difference(DateTime.now());
    if (resta <= Duration.zero || giro != _giro) return;
    await Future.any([Future<void>.delayed(resta + const Duration(milliseconds: 150)), _attendiStop(giro)]);
  }

  /// Libera il lettore a flusso: così il microfono può riprendersi l'audio dell'iPhone.
  Future<void> _chiudiFlusso() async {
    _fineSuono = DateTime.fromMillisecondsSinceEpoch(0);
    if (!_pcmPronto) return;
    _pcmPronto = false;
    try {
      await FlutterPcmSound.release();
    } catch (_) {}
  }

  Directory? _cartella;
  Future<File> _fileTemporaneo(int n) async {
    _cartella ??= await getTemporaryDirectory();
    return File('${_cartella!.path}/surrexi_voce_$n.wav');
  }

  // Prima controllava ogni 200 ms se la lettura era stata fermata (consumo
  // continuo della CPU): ora aspetta un segnale che arriva solo allo stop.
  Completer<void> _stop = Completer<void>();
  Future<void> _attendiStop(int giro) {
    if (giro != _giro) return Future.value();
    return _stop.future;
  }

  void _segnalaStop() {
    if (!_stop.isCompleted) _stop.complete();
    _stop = Completer<void>();
  }

  Future<void> ferma() async {
    _giro++;
    _segnalaStop();
    _chiusa = true;
    _segnala();
    final f = _finito;
    if (f != null && !f.isCompleted) f.complete(null);
    try {
      await _player.stop();
    } catch (_) {}
    await _chiudiFlusso();
    _imposta(false);
  }

  void _imposta(bool v) {
    if (parlando == v) return;
    parlando = v;
    onCambio?.call();
  }

  void chiudi() {
    _giro++;
    _segnalaStop();
    _player.dispose();
  }
}

class _Frase {
  _Frase(this.testo);
  final String testo;
  Future<Uint8List>? audio;
}
