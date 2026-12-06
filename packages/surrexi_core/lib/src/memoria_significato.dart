import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'archivio.dart';
import 'conversazioni.dart';
import 'quaderno.dart';

/// Un ricordo ritrovato per significato: da un'altra chat o dalla memoria personale.
class Ricordo {
  final String testo;
  final double somiglianza;
  final String? chat;
  const Ricordo(this.testo, this.somiglianza, {this.chat});
}

/// Memoria per significato di Mira (6/12/2026).
///
/// Il pod trasforma i testi in vettori (BAAI/bge-m3 su CPU, vedi
/// server/pubblico/pod/surrexi2_significato.py) e non conserva nulla. Le chat,
/// le voci e i vettori restano in questo file sul telefono, che li confronta
/// da solo. Così Mira ritrova una chat passata anche quando la domanda usa
/// parole diverse («il viaggio in Giappone» trova «le vacanze a Tokyo»).
class MemoriaSignificato {
  static const _kAttiva = 'mira-significato';
  /// Somiglianza minima (coseno) perché un ricordo entri nella risposta. Misurata
  /// sul pod il 6/12/2026 con bge-m3 su frasi italiane: scambi di chat giusti 0,48-0,57,
  /// sbagliati al massimo 0,39; voci brevi giuste 0,55-0,62, a caso fino a 0,50;
  /// note del quaderno giuste 0,57-0,59, a caso fino a 0,45.
  static const sogliaChat = 0.45, sogliaVoci = 0.53, sogliaNote = 0.5;
  static const maxRighe = 20000;
  static const maxRicordiChat = 3, maxVoci = 6;
  static const _lotto = 16;

  final File file;
  final Archivio _a;
  /// Chiede al server i vettori dei testi (int8 normalizzati, uno per testo).
  final Future<List<Int8List>> Function(List<String> testi) vettori;
  Database? _aperto;
  List<(int, String, String?, String, Int8List)>? _cache;

  MemoriaSignificato(this.file, this._a, this.vettori);

  bool get attiva => _a.leggi(_kAttiva) != '0';
  Future<void> impostaAttiva(bool v) => _a.scrivi(_kAttiva, v ? '1' : '0');

  Database get _db {
    final esistente = _aperto;
    if (esistente != null) return esistente;
    file.parent.createSync(recursive: true);
    final db = sqlite3.open(file.path);
    db.execute('''
      CREATE TABLE IF NOT EXISTS pezzi(
        id INTEGER PRIMARY KEY, chiave TEXT NOT NULL UNIQUE, chat TEXT,
        testo TEXT NOT NULL, vettore BLOB NOT NULL, quando INTEGER NOT NULL);
      CREATE INDEX IF NOT EXISTS per_chat ON pezzi(chat);
      CREATE TABLE IF NOT EXISTS indicizzate(chat TEXT PRIMARY KEY, fino INTEGER NOT NULL, impronta INTEGER NOT NULL DEFAULT 0);
    ''');
    return _aperto = db;
  }

  List<(int, String, String?, String, Int8List)> get _righe => _cache ??= [
        for (final r in _db.select('SELECT id,chiave,chat,testo,vettore FROM pezzi'))
          (r['id'] as int, r['chiave'] as String, r['chat'] as String?, r['testo'] as String,
              Int8List.fromList(r['vettore'] as List<int>))
      ];

  int get numero => _db.select('SELECT count(*) AS n FROM pezzi').single['n'] as int;

  static Uint8List _blob(Int8List v) => Uint8List.view(v.buffer, v.offsetInBytes, v.length);

  static double somiglianza(Int8List a, Int8List b) {
    if (a.length != b.length) return 0;
    var s = 0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s / (127 * 127);
  }

  static String _data(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    const mesi = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];
    return '${d.day} ${mesi[d.month - 1]} ${d.year}';
  }

  static String _taglia(String t, int n) {
    final s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length <= n ? s : '${s.substring(0, n).trimRight()}…';
  }

  /// Coppie domanda e risposta di [c] ancora senza vettore, nel testo che si salva.
  static List<(int, String)> coppieNuove(Conversazione c, int da) {
    final m = c.messaggi;
    final out = <(int, String)>[];
    for (var i = max(0, da); i + 1 < m.length; i++) {
      if (!m[i].io || m[i + 1].io) continue;
      final q = m[i].testoContesto.trim(), r = m[i + 1].testoContesto.trim();
      if (q.isEmpty || r.isEmpty) continue;
      out.add((i, '[${_data(c.aggiornata)}, chat «${_taglia(c.titolo, 60)}»] '
          'Tu: ${_taglia(q, 500)} — Mira: ${_taglia(r, 700)}'));
    }
    return out;
  }

  /// Impronta (FNV-1a a 32 bit) dei primi [n] messaggi, per accorgersi delle modifiche.
  static int impronta(Conversazione c, int n) {
    var h = 0x811c9dc5;
    for (final m in c.messaggi.take(n)) {
      for (final u in utf8.encode('${m.io ? 1 : 0}${m.testoContesto}\u0000')) {
        h = ((h ^ u) * 0x01000193) & 0xffffffff;
      }
    }
    return h;
  }

  Future<void> _coda = Future.value();
  Future<T> _inOrdine<T>(Future<T> Function() azione) {
    final lavoro = _coda.then((_) => azione());
    _coda = lavoro.then((_) {}, onError: (Object _) {});
    return lavoro;
  }

  /// Aggiunge i vettori delle coppie nuove di una chat di Mira. Si chiama dopo
  /// ogni salvataggio; se il pod non risponde si riprova alla volta successiva.
  Future<void> indicizza(Conversazione c) => _inOrdine(() async {
        if (!attiva || c.personalita != 'surrexi2' || c.id.isEmpty || _eliminate.contains(c.id)) return;
        final riga = _db.select('SELECT fino,impronta FROM indicizzate WHERE chat=?', [c.id]).firstOrNull;
        var fino = riga?['fino'] as int? ?? 0;
        // Messaggi modificati, rigenerati o tolti: si rifà l'indice di tutta la chat.
        if (fino > 0 && (fino > c.messaggi.length || impronta(c, fino) != riga!['impronta'])) {
          _db.execute('DELETE FROM pezzi WHERE chat=?', [c.id]);
          _cache = null;
          fino = 0;
        }
        final nuove = coppieNuove(c, fino);
        if (nuove.isEmpty) return;
        for (var p = 0; p < nuove.length; p += _lotto) {
          final parte = nuove.sublist(p, min(p + _lotto, nuove.length));
          final v = await vettori([for (final n in parte) n.$2]);
          if (v.length != parte.length || _eliminate.contains(c.id)) return;
          final db = _db;
          db.execute('BEGIN');
          try {
            for (var i = 0; i < parte.length; i++) {
              db.execute('INSERT OR REPLACE INTO pezzi(chiave,chat,testo,vettore,quando) VALUES (?,?,?,?,?)',
                  ['chat:${c.id}:${parte[i].$1}', c.id, parte[i].$2, _blob(v[i]), c.aggiornata]);
            }
            db.execute('INSERT OR REPLACE INTO indicizzate(chat,fino,impronta) VALUES (?,?,?)',
                [c.id, parte.last.$1 + 2, impronta(c, parte.last.$1 + 2)]);
            db.execute('COMMIT');
          } catch (_) {
            db.execute('ROLLBACK');
            rethrow;
          }
          _cache = null;
        }
        _limita();
      });

  /// Indicizza in sottofondo le chat di Mira salvate prima di questa funzione.
  Future<void> recupera(Iterable<Conversazione> chat) async {
    for (final c in chat) {
      try {
        await indicizza(c);
      } catch (_) {
        return; // pod spento o servizio in preparazione: si riprova al prossimo avvio
      }
    }
  }

  void _limita() {
    final n = numero;
    if (n <= maxRighe) return;
    _db.execute('DELETE FROM pezzi WHERE id IN (SELECT id FROM pezzi WHERE chat IS NOT NULL ORDER BY quando LIMIT ?)', [n - maxRighe]);
    _cache = null;
  }

  /// Toglie i vettori di una chat cancellata.
  final _eliminate = <String>{};
  void eliminaChat(String id) {
    _eliminate.add(id);
    if (_aperto == null && !file.existsSync()) return;
    _db.execute('DELETE FROM pezzi WHERE chat=?', [id]);
    _db.execute('DELETE FROM indicizzate WHERE chat=?', [id]);
    _cache = null;
  }

  void eliminaTutto() {
    if (_aperto == null && !file.existsSync()) return;
    _db.execute('DELETE FROM pezzi');
    _db.execute('DELETE FROM indicizzate');
    _cache = null;
  }

  /// Allinea i vettori alle voci della memoria personale: nuove e corrette entrano,
  /// quelle cancellate escono subito.
  Future<void> sincronizzaVoci(List<String> voci) =>
      _sincronizza('voce:', {for (final v in voci) if (v.trim().isNotEmpty) 'voce:${v.trim()}': (v.trim(), v.trim())});

  /// Allinea i vettori alle note del quaderno di Mira (si salva solo l'argomento).
  Future<void> sincronizzaNote(List<NotaQuaderno> note) => _sincronizza('nota:', {
        for (final n in note)
          'nota:${n.argomento}:${_fnv(n.perSignificato)}': (n.perSignificato, n.argomento)
      });

  static int _fnv(String t) {
    var h = 0x811c9dc5;
    for (final u in utf8.encode(t)) {
      h = ((h ^ u) * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  Future<void> _sincronizza(String prefisso, Map<String, (String, String)> volute) => _inOrdine(() async {
        final presenti = {
          for (final r in _db.select('SELECT chiave FROM pezzi WHERE chat IS NULL AND substr(chiave,1,?)=?',
              [prefisso.length, prefisso]))
            r['chiave'] as String
        };
        for (final k in presenti.difference(volute.keys.toSet())) {
          _db.execute('DELETE FROM pezzi WHERE chiave=?', [k]);
          _cache = null;
        }
        final mancanti = volute.keys.where((k) => !presenti.contains(k)).toList();
        for (var p = 0; p < mancanti.length; p += _lotto) {
          final parte = mancanti.sublist(p, min(p + _lotto, mancanti.length));
          final v = await vettori([for (final k in parte) volute[k]!.$1]);
          if (v.length != parte.length) return;
          final ora = DateTime.now().millisecondsSinceEpoch;
          for (var i = 0; i < parte.length; i++) {
            _db.execute('INSERT OR REPLACE INTO pezzi(chiave,chat,testo,vettore,quando) VALUES (?,NULL,?,?,?)',
                [parte[i], volute[parte[i]]!.$2, _blob(v[i]), ora]);
          }
          _cache = null;
        }
      });

  /// I ricordi più vicini per significato alla [domanda]: dalle altre chat di Mira
  /// (mai da quella aperta, che è già nel contesto) e dalle voci personali.
  Future<({List<Ricordo> chat, List<Ricordo> voci, List<Ricordo> note})> cerca(String domanda,
      {String? chatAperta, bool conVoci = true, bool conNote = true}) async {
    const vuoto = (chat: <Ricordo>[], voci: <Ricordo>[], note: <Ricordo>[]);
    if (!attiva || domanda.trim().length < 3) return vuoto;
    if (_righe.isEmpty) return vuoto;
    final q = (await vettori([domanda.trim()])).single;
    final chat = <Ricordo>[], voci = <Ricordo>[], note = <Ricordo>[];
    for (final (_, chiave, idChat, testo, v) in _righe) {
      final s = somiglianza(q, v);
      if (idChat == null) {
        if (conVoci && chiave.startsWith('voce:') && s >= sogliaVoci) voci.add(Ricordo(testo, s));
        if (conNote && chiave.startsWith('nota:') && s >= sogliaNote) note.add(Ricordo(testo, s));
      } else if (idChat != chatAperta && s >= sogliaChat) {
        chat.add(Ricordo(testo, s, chat: idChat));
      }
    }
    chat.sort((a, b) => b.somiglianza.compareTo(a.somiglianza));
    voci.sort((a, b) => b.somiglianza.compareTo(a.somiglianza));
    // Al massimo due ricordi dalla stessa chat, così ne arrivano da conversazioni diverse.
    final perChat = <String, int>{};
    final scelti = <Ricordo>[];
    for (final r in chat) {
      if ((perChat[r.chat!] = (perChat[r.chat!] ?? 0) + 1) > 2) continue;
      scelti.add(r);
      if (scelti.length == maxRicordiChat) break;
    }
    note.sort((a, b) => b.somiglianza.compareTo(a.somiglianza));
    return (chat: scelti, voci: voci.take(maxVoci).toList(), note: note.take(Quaderno.maxNoteAperte).toList());
  }

  /// Decodifica la risposta di /api/surrexi/significato-qwen4.
  static List<Int8List> leggiVettori(String corpo) {
    final j = jsonDecode(corpo) as Map;
    return [for (final v in j['vettori'] as List) Int8List.fromList(base64Decode(v as String))];
  }

  void chiudi() {
    _aperto?.dispose();
    _aperto = null;
    _cache = null;
  }
}
