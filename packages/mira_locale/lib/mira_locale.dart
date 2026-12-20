// Mira sul telefono: llama.cpp dentro l'app tramite dart:ffi.
// Il lavoro pesante gira in un isolate separato, così l'interfaccia non si blocca.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _CaricaC = Int32 Function(Pointer<Utf8>, Int32, Int32, Int32, Int32, Int32);
typedef _CaricaD = int Function(Pointer<Utf8>, int, int, int, int, int);
typedef _AvviaC = Int32 Function(Pointer<Utf8>, Int32, Float, Float, Int32, Float);
typedef _AvviaD = int Function(Pointer<Utf8>, int, double, double, int, double);
typedef _TestoC = Pointer<Utf8> Function();
typedef _VuotoC = Void Function();
typedef _VuotoD = void Function();

class _Nativo {
  _Nativo(DynamicLibrary l)
      : carica = l.lookupFunction<_CaricaC, _CaricaD>('ml_carica'),
        avvia = l.lookupFunction<_AvviaC, _AvviaD>('ml_avvia'),
        passo = l.lookupFunction<_TestoC, _TestoC>('ml_passo'),
        stato = l.lookupFunction<_TestoC, _TestoC>('ml_stato'),
        errore = l.lookupFunction<_TestoC, _TestoC>('ml_errore'),
        log = l.lookupFunction<_TestoC, _TestoC>('ml_log'),
        ferma = l.lookupFunction<_VuotoC, _VuotoD>('ml_ferma'),
        libera = l.lookupFunction<_VuotoC, _VuotoD>('ml_libera');

  final _CaricaD carica;
  final _AvviaD avvia;
  final Pointer<Utf8> Function() passo, stato, errore, log;
  final void Function() ferma, libera;

  static _Nativo? _unico;
  static _Nativo apri() => _unico ??= _Nativo(_libreria());

  static DynamicLibrary _libreria() {
    // per le prove sul PC: libreria compilata a mano (vedi test/)
    final prova = Platform.environment['MIRA_LOCALE_LIB'];
    if (prova != null && prova.isNotEmpty) return DynamicLibrary.open(prova);
    if (Platform.isIOS || Platform.isMacOS) {
      try {
        return DynamicLibrary.open('mira_locale.framework/mira_locale');
      } catch (_) {
        return DynamicLibrary.process();
      }
    }
    throw UnsupportedError('Mira sul telefono per ora c\'è solo su iPhone');
  }
}

/// Opzioni di caricamento. I valori predefiniti sono pensati per un iPhone con 6 GB.
class OpzioniMiraLocale {
  const OpzioniMiraLocale({
    this.contesto = 4096,
    this.gpu = true,
    this.espertiDalDisco = true,
    this.thread = 4,
    this.tabellaDalDisco = true,
    this.letturaAPezzi = true,
  });
  final int contesto;
  final bool gpu;
  final bool espertiDalDisco;
  final int thread;
  final bool tabellaDalDisco;

  /// Esperti e tabelle letti a pezzi dal disco quando servono, senza mappare il file
  /// (iOS concede al massimo ~6 GB per mappatura). Solo processore.
  final bool letturaAPezzi;

  Map<String, Object> toJson() => {
        'contesto': contesto,
        'gpu': gpu,
        'espertiDalDisco': espertiDalDisco,
        'thread': thread,
        'tabellaDalDisco': tabellaDalDisco,
        'letturaAPezzi': letturaAPezzi,
      };
}

/// Un messaggio della conversazione: ruolo "system", "user" o "assistant".
class MessaggioLocale {
  const MessaggioLocale(this.ruolo, this.testo);
  final String ruolo;
  final String testo;
}

/// Formato chat di Qwen4 con il ragionamento spento (come la chat di Mira sul server:
/// enable_thinking=false). Vedi tokenizer-compat/chat_template.jinja di Qwen/Qwen4-35B-A3B.
String promptQwen4(List<MessaggioLocale> messaggi, {String sforzo = 'off'}) {
  final b = StringBuffer('<|im_start|>system\nReasoning effort is set to $sforzo.<|im_end|>\n');
  for (final m in messaggi) {
    if (m.ruolo == 'assistant') {
      b.write('<|im_start|>assistant\n<think>');
      if (sforzo == 'off') b.write('</think>');
      b.write('${m.testo.trim()}<|im_end|>\n');
    } else {
      b.write('<|im_start|>${m.ruolo}\n${m.testo}<|im_end|>\n');
    }
  }
  b.write('<|im_start|>assistant\n<think>');
  if (sforzo == 'off') b.write('</think>');
  return b.toString();
}

/// Errore di Mira sul telefono, con il messaggio già in italiano e il log di llama.cpp.
class ErroreMiraLocale implements Exception {
  ErroreMiraLocale(this.messaggio, [this.log = '']);
  final String messaggio;
  final String log;
  @override
  String toString() => messaggio;
}

/// Mira sul telefono. Un solo modello alla volta in tutta l'app.
class MiraLocale {
  MiraLocale._();
  static final MiraLocale istanza = MiraLocale._();

  SendPort? _comandi;
  Isolate? _isolate;
  final _risposte = <int, StreamController<Object?>>{};
  int _prossimoId = 0;
  bool caricato = false;
  String? percorsoCaricato;

  Future<void> _avviaIsolate() async {
    if (_comandi != null) return;
    final ricevi = ReceivePort();
    final pronto = Completer<SendPort>();
    ricevi.listen((msg) {
      if (msg is SendPort) {
        pronto.complete(msg);
        return;
      }
      final m = msg as List;
      final id = m[0] as int;
      final c = _risposte[id];
      if (c == null) return;
      switch (m[1]) {
        case 'dato':
          c.add(m[2]);
        case 'errore':
          c.addError(ErroreMiraLocale(m[2] as String, m[3] as String));
          c.close();
          _risposte.remove(id);
        case 'fine':
          c.close();
          _risposte.remove(id);
      }
    });
    _isolate = await Isolate.spawn(_lavoratore, ricevi.sendPort, debugName: 'mira-locale');
    _comandi = await pronto.future;
  }

  Stream<Object?> _invia(String comando, Object? dati) async* {
    await _avviaIsolate();
    final id = _prossimoId++;
    final c = StreamController<Object?>();
    _risposte[id] = c;
    _comandi!.send([id, comando, dati]);
    yield* c.stream;
  }

  /// Apre Mira dal disco. [percorso] è il primo pezzo del GGUF (…-00001-of-0000N.gguf).
  /// Ritorna le misure (memoria, tempo di caricamento).
  Future<Map<String, dynamic>> carica(String percorso, {OpzioniMiraLocale opzioni = const OpzioniMiraLocale()}) async {
    final r = await _invia('carica', [percorso, jsonEncode(opzioni.toJson())]).last;
    caricato = true;
    percorsoCaricato = percorso;
    return jsonDecode(r as String) as Map<String, dynamic>;
  }

  /// Scrive la risposta un pezzo alla volta.
  Stream<String> genera(String prompt, {int maxToken = 1024, double temperatura = 0.7, double topP = 0.95, int topK = 20, double ripetizione = 1.05}) =>
      _invia('genera', [prompt, maxToken, temperatura, topP, topK, ripetizione]).map((e) => e as String);

  /// Misure correnti in JSON (memoria, velocità).
  Future<Map<String, dynamic>> stato() async =>
      jsonDecode(await _invia('stato', null).last as String) as Map<String, dynamic>;

  /// Ferma la risposta in corso (anche mentre legge il testo).
  void ferma() {
    try {
      _Nativo.apri().ferma();
    } catch (_) {}
  }

  Future<void> libera() async {
    if (_comandi == null) return;
    await _invia('libera', null).drain<void>();
    caricato = false;
    percorsoCaricato = null;
  }

  /// Esclude un file dal backup iCloud (i pezzi del modello pesano decine di GB).
  static void escludiDalBackup(String percorso) {
    try {
      final f = _Nativo._libreria().lookupFunction<Int32 Function(Pointer<Utf8>), int Function(Pointer<Utf8>)>('ml_escludi_backup');
      final p = percorso.toNativeUtf8();
      f(p);
      malloc.free(p);
    } catch (_) {}
  }

  /// Tiene acceso lo schermo (durante lo scaricamento iOS sospende l'app a schermo spento).
  static void schermoAcceso(bool acceso) {
    try {
      _Nativo._libreria().lookupFunction<Void Function(Int32), void Function(int)>('ml_schermo_acceso')(acceso ? 1 : 0);
    } catch (_) {}
  }

  /// Diagnosi: quanto file iOS lascia mappare a questa app (spazio di indirizzi).
  /// Scrive il registro di llama.cpp e le misure su [percorso] (resta anche se iOS chiude l'app).
  static bool apriRegistro(String percorso) {
    try {
      final f = _Nativo._libreria().lookupFunction<Int32 Function(Pointer<Utf8>), int Function(Pointer<Utf8>)>('ml_registro');
      final p = percorso.toNativeUtf8();
      final r = f(p);
      malloc.free(p);
      return r == 0;
    } catch (_) {
      return false;
    }
  }

  /// Quanta memoria serve per aprire il modello in lettura a pezzi (solo intestazioni, veloce).
  static Map<String, dynamic> stima(String primoPezzo) {
    try {
      final f = _Nativo._libreria().lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>), Pointer<Utf8> Function(Pointer<Utf8>)>('ml_stima');
      final p = primoPezzo.toNativeUtf8();
      final r = _leggi(f(p));
      malloc.free(p);
      return jsonDecode(r) as Map<String, dynamic>;
    } catch (e) {
      return {'errore': '$e'};
    }
  }

  static String diagnosiMmap(List<String> pezzi) {
    try {
      final f = _Nativo._libreria().lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>)>('ml_diagnosi_mmap');
      final p = [for (var i = 0; i < 3; i++) (i < pezzi.length ? pezzi[i] : '').toNativeUtf8()];
      final r = _leggi(f(p[0], p[1], p[2]));
      for (final x in p) {
        malloc.free(x);
      }
      return r;
    } catch (e) {
      return 'diagnosi non disponibile: $e';
    }
  }

  /// Spazio libero sul telefono in MB, -1 se non si sa.
  static double spazioLiberoMb() {
    try {
      return _Nativo._libreria().lookupFunction<Double Function(), double Function()>('ml_spazio_libero_mb')();
    } catch (_) {
      return -1;
    }
  }

  void chiudi() {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _comandi = null;
    caricato = false;
  }
}

String _leggi(Pointer<Utf8> p) => p.address == 0 ? '' : p.toDartString();

void _lavoratore(SendPort risposte) {
  final comandi = ReceivePort();
  risposte.send(comandi.sendPort);
  comandi.listen((msg) {
    final m = msg as List;
    final id = m[0] as int;
    final dati = m[2];
    try {
      final n = _Nativo.apri();
      switch (m[1]) {
        case 'carica':
          final d = dati as List;
          final o = jsonDecode(d[1] as String) as Map<String, dynamic>;
          final p = (d[0] as String).toNativeUtf8();
          final r = n.carica(p, o['contesto'] as int, (o['gpu'] as bool) ? 1 : 0,
              (o['letturaAPezzi'] as bool? ?? false) ? 2 : ((o['espertiDalDisco'] as bool) ? 1 : 0), o['thread'] as int, (o['tabellaDalDisco'] as bool) ? 1 : 0);
          malloc.free(p);
          if (r != 0) {
            risposte.send([id, 'errore', _leggi(n.errore()), _leggi(n.log())]);
            return;
          }
          risposte.send([id, 'dato', _leggi(n.stato())]);
        case 'genera':
          final d = dati as List;
          final p = (d[0] as String).toNativeUtf8();
          final r = n.avvia(p, d[1] as int, d[2] as double, d[3] as double, d[4] as int, d[5] as double);
          malloc.free(p);
          if (r < 0) {
            if (r == -6) break; // fermata dall'utente mentre leggeva
            risposte.send([id, 'errore', _leggi(n.errore()), _leggi(n.log())]);
            return;
          }
          // byte di un carattere spezzato fra due pezzi: si tengono finché è completo
          final resto = <int>[];
          while (true) {
            final pezzo = n.passo();
            final byte = pezzo.cast<Uint8>();
            var len = 0;
            while (byte[len] != 0) {
              len++;
            }
            if (len == 0) break;
            if (len == 1 && byte[0] == 1) continue;
            resto.addAll(byte.asTypedList(len));
            final pronto = _utf8Completo(resto);
            if (pronto > 0) {
              risposte.send([id, 'dato', utf8.decode(resto.sublist(0, pronto), allowMalformed: true)]);
              resto.removeRange(0, pronto);
            }
          }
          if (resto.isNotEmpty) risposte.send([id, 'dato', utf8.decode(resto, allowMalformed: true)]);
          final e = _leggi(n.errore());
          if (e.isNotEmpty) {
            risposte.send([id, 'errore', e, _leggi(n.log())]);
            return;
          }
        case 'stato':
          risposte.send([id, 'dato', _leggi(n.stato())]);
        case 'libera':
          n.libera();
      }
      risposte.send([id, 'fine']);
    } catch (e) {
      risposte.send([id, 'errore', 'Mira sul telefono non è disponibile: $e', '']);
    }
  });
}

/// Quanti byte iniziali di [b] formano caratteri UTF-8 completi.
int _utf8Completo(List<int> b) {
  var i = b.length;
  // risale al massimo di 3 byte di continuazione
  var k = i - 1;
  var cont = 0;
  while (k >= 0 && cont < 4 && (b[k] & 0xC0) == 0x80) {
    k--;
    cont++;
  }
  if (k < 0) return 0;
  final c = b[k];
  final serve = c < 0x80 ? 1 : (c >> 5) == 0x6 ? 2 : (c >> 4) == 0xE ? 3 : (c >> 3) == 0x1E ? 4 : 1;
  return (i - k) >= serve ? i : k;
}
