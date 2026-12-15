import 'dart:convert';

import 'archivio.dart';

/// Un materiale da ripassare a intervalli: dopo ogni ripasso Mira programma il prossimo
/// (1, 3, 7, 14, 30 giorni) e la volta dopo insiste sui punti deboli.
class Ripassabile {
  final String id;
  final String nome;
  final String testo;
  String deboli;
  int passo;
  DateTime prossima;
  Ripassabile(this.id, this.nome, this.testo, {this.deboli = '', this.passo = 0, required this.prossima});

  Map<String, dynamic> toJson() =>
      {'id': id, 'nome': nome, 'testo': testo, 'deboli': deboli, 'passo': passo, 'prossima': prossima.toIso8601String()};

  static Ripassabile? daJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['testo'] is! String) return null;
    final p = DateTime.tryParse('${j['prossima']}');
    if (p == null) return null;
    return Ripassabile(j['id'] as String, '${j['nome'] ?? 'Ripasso'}', j['testo'] as String,
        deboli: '${j['deboli'] ?? ''}', passo: (j['passo'] as num?)?.toInt() ?? 0, prossima: p);
  }
}

/// Ripasso a intervalli (15/12/2026). Resta tutto sul telefono.
class RipassoIntervalli {
  final Archivio _a;
  RipassoIntervalli(this._a);

  static const chiave = 'mira-ripasso-intervalli';
  static const _dati = 'mira-ripassi';
  static const giorni = [1, 3, 7, 14, 30];
  static const massimo = 10;
  static const prefissoPayload = 'ripasso:';

  bool get attivo => _a.leggi(chiave) != '0';

  List<Ripassabile> get elenco {
    try {
      return [
        for (final j in (jsonDecode(_a.leggi(_dati) ?? '[]') as List))
          if (Ripassabile.daJson(j) case final r?) r,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _salva(List<Ripassabile> l) => _a.scrivi(_dati, jsonEncode([for (final r in l) r.toJson()]));

  Ripassabile? leggi(String id) => elenco.where((r) => r.id == id).firstOrNull;

  static String idDi(String nome, String testo) {
    var h = 0;
    for (final c in '$nome|${testo.length}|${testo.length > 200 ? testo.substring(0, 200) : testo}'.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h.toRadixString(36);
  }

  /// Fine di un ripasso: avanza di un passo (o lo crea) e restituisce quando si ripassa di nuovo.
  /// null quando gli intervalli sono finiti (il materiale esce dall'elenco).
  Future<Ripassabile?> fatto(String nome, String testo, String riepilogo, DateTime adesso) async {
    final l = elenco;
    final id = idDi(nome, testo);
    var r = l.where((x) => x.id == id).firstOrNull;
    if (r == null) {
      r = Ripassabile(id, nome, testo, prossima: adesso);
      l.add(r);
    } else {
      r.passo++;
    }
    r.deboli = riepilogo.length > 1500 ? riepilogo.substring(0, 1500) : riepilogo;
    if (r.passo >= giorni.length) {
      l.remove(r);
      await _salva(l);
      return null;
    }
    final g = adesso.add(Duration(days: giorni[r.passo]));
    r.prossima = DateTime(g.year, g.month, g.day, 18);
    while (l.length > massimo) {
      l.removeAt(0);
    }
    await _salva(l);
    return r;
  }

  Future<void> togli(String id) => _salva(elenco..removeWhere((r) => r.id == id));

  /// Notifica: id intero stabile per il materiale.
  static int idNotifica(String id) => 0x4D520000 + (int.tryParse(id, radix: 36) ?? 0) % 0xFFFF;

  static String titolo(Ripassabile r) => 'Ripasso: ${r.nome}';
  static String corpo(Ripassabile r) =>
      '${r.passo == 0 ? 'Primo' : '${r.passo + 1}°'} ripasso a intervalli: tocca e Mira ti fa qualche domanda.';

  /// Il messaggio con cui parte il ripasso programmato.
  static String inizio(Ripassabile r) => r.deboli.trim().isEmpty
      ? 'Ripasso a intervalli: fammi la prima domanda.'
      : 'Ripasso a intervalli. L\'ultima volta il riepilogo era: «${r.deboli.trim()}». '
          'Fammi la prima domanda, partendo dalle cose che dovevo ripassare.';

  static String conferma(Ripassabile? r, DateTime adesso) {
    if (r == null) return 'Hai finito tutti i ripassi a intervalli di questo materiale. 🎉';
    final g = DateTime(r.prossima.year, r.prossima.month, r.prossima.day).difference(DateTime(adesso.year, adesso.month, adesso.day)).inDays;
    return 'Prossimo ripasso ${g == 1 ? 'domani' : 'tra $g giorni'} alle 18: ti arriva una notifica.';
  }
}
