import 'dart:convert';
import 'archivio.dart';

/// Una coppia domanda-risposta imparata.
class Coppia {
  final String q;
  final String a;
  Coppia(this.q, this.a);
  Map<String, String> toJson() => {'q': q, 'a': a};
}

/// Memoria di Surrexi: ricorda ciò che ha imparato e risponde da sola.
/// Le chiavi di salvataggio sono le stesse della versione 0.3: aggiornando l'app
/// non si perde niente.
class Memoria {
  static const _kQa = 'surrexi-qa';
  static const _kStat = 'surrexi-stat';
  static const _kLez = 'surrexi-lez';
  static const massimo = 3000;
  static const _stop = {
    'il', 'lo', 'la', 'i', 'gli', 'le', 'un', 'uno', 'una', 'di', 'a', 'da', 'in', 'con',
    'su', 'per', 'tra', 'fra', 'e', 'o', 'che', 'cosa', 'come', 'mi', 'ti', 'si', 'sono',
    'sei', 'ho', 'hai', 'ha', 'del', 'della', 'dei', 'delle', 'al', 'alla', 'nel',
    'nella', 'questo', 'quello'
  };

  final Archivio _p;
  final List<Coppia> _items = [];
  List<Coppia> _base = [];
  int totale = 0, autonome = 0, maestro = 0;
  int ultimaLezione = 0;

  Memoria(this._p) {
    try {
      final raw = _p.leggi(_kQa);
      if (raw != null) {
        for (final e in jsonDecode(raw) as List) {
          _items.add(Coppia(e['q'] as String, e['a'] as String));
        }
      }
      final st = _p.leggi(_kStat);
      if (st != null) {
        final j = jsonDecode(st) as Map<String, dynamic>;
        totale = (j['t'] ?? 0) as int;
        autonome = (j['a'] ?? 0) as int;
        maestro = (j['m'] ?? 0) as int;
      }
    } catch (_) {}
    ultimaLezione = _p.leggiInt(_kLez) ?? 0;
  }

  int get quante => _items.length + _base.length;

  /// Conoscenza di base scaricata dal server (non si salva qui: arriva dal file lezioni.json).
  void caricaBase(List<dynamic> l) {
    _base = [
      for (final e in l)
        if (e is Map && e['q'] is String && e['a'] is String) Coppia(e['q'] as String, e['a'] as String)
    ];
  }

  /// Percentuale di risposte date da sola.
  int get autonomia => totale == 0 ? 0 : (100 * autonome / totale).round();

  static String _fold(String s) {
    const da = 'àèéìòùáíóú';
    const a = 'aeeiouaiou';
    final b = StringBuffer();
    for (final c in s.toLowerCase().runes) {
      final ch = String.fromCharCode(c);
      final i = da.indexOf(ch);
      b.write(i >= 0 ? a[i] : ch);
    }
    return b.toString();
  }

  static List<String> _toks(String s) => _fold(s)
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.length > 1 && !_stop.contains(w))
      .map((w) => w.length > 5 ? w.substring(0, 5) : w)
      .toList();

  /// Cerca una risposta già imparata a una domanda simile.
  Coppia? ricorda(String q) {
    final a = _toks(q);
    if (a.isEmpty) return null;
    Coppia? best;
    double bs = 0;
    int bestShared = 0;
    for (final e in [..._items.reversed, ..._base]) {
      final b = _toks(e.q);
      if (b.isEmpty) continue;
      final shared = a.where((x) => b.contains(x)).length;
      final sc = shared / (a.length + b.length - shared);
      if (sc > bs) {
        bs = sc;
        best = e;
        bestShared = shared;
      }
    }
    if (best != null && bs >= .5 && (a.length < 2 || bestShared >= 2)) return best;
    return null;
  }

  Future<void> impara(String q, String a) async {
    _items.add(Coppia(q, a));
    if (_items.length > massimo) _items.removeRange(0, _items.length - massimo);
    await _salva();
  }

  Future<void> segna(String tipo) async {
    totale++;
    if (tipo == 'auto') autonome++;
    if (tipo == 'maestro') maestro++;
    await _p.scrivi(_kStat, jsonEncode({'t': totale, 'a': autonome, 'm': maestro}));
  }

  Future<void> salvaUltimaLezione(int n) async {
    ultimaLezione = n;
    await _p.scriviInt(_kLez, n);
  }

  Future<void> _salva() => _p.scrivi(_kQa, jsonEncode(_items.map((e) => e.toJson()).toList()));
}
