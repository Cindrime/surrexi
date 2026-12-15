import 'dart:convert';

import 'archivio.dart';

/// Una spesa letta da uno scontrino.
class Spesa {
  final String negozio;
  final DateTime data;
  final double totale;
  final String categoria;
  final List<({String nome, double prezzo})> voci;
  const Spesa(this.negozio, this.data, this.totale, this.categoria, this.voci);

  Map<String, dynamic> toJson() => {
        'n': negozio,
        'd': data.toIso8601String().substring(0, 10),
        't': totale,
        'c': categoria,
        'v': [for (final v in voci) [v.nome, v.prezzo]],
      };

  static Spesa? daJson(Object? j) {
    if (j is! Map) return null;
    final d = DateTime.tryParse('${j['d']}');
    final t = j['t'];
    if (d == null || t is! num) return null;
    return Spesa('${j['n'] ?? ''}', d, t.toDouble(), '${j['c'] ?? 'altro'}', [
      for (final v in (j['v'] as List? ?? const []))
        if (v is List && v.length == 2 && v[1] is num) (nome: '${v[0]}', prezzo: (v[1] as num).toDouble()),
    ]);
  }
}

/// Scontrini → foglio spese (15/12/2026): foto di uno scontrino + «aggiungilo alle spese»,
/// Mira legge negozio, data, totale e voci; il telefono tiene il foglio e lo esporta in Excel.
class FoglioSpese {
  final Archivio _a;
  FoglioSpese(this._a);

  static const chiave = 'mira-scontrini';
  static const _dati = 'mira-foglio-spese';
  static const massimo = 2000;
  static const categorie = ['spesa', 'ristorante', 'benzina', 'casa', 'salute', 'abbigliamento', 'trasporti', 'svago', 'altro'];

  static final _scontrino = RegExp(r'(?<![\p{L}])(?:scontrin\w*|ricevut\w*|fattur\w*|conto del ristorante)(?![\p{L}])',
      caseSensitive: false, unicode: true);
  static final _aggiungi = RegExp(
      r'(?<![\p{L}])(?:aggiung\w*|segn\w*|mett\w*|registr\w*|salv\w*|inser\w*|spes[ae]|foglio|excel)(?![\p{L}])',
      caseSensitive: false,
      unicode: true);
  static final _esporta = RegExp(
      r'(?<![\p{L}])(?:foglio\s+(?:delle\s+)?spese|spese\s+(?:in|su)\s+excel|excel\s+(?:delle|con\s+le)\s+spese|esporta\w*\s+(?:le\s+)?spese)(?![\p{L}])',
      caseSensitive: false,
      unicode: true);

  /// Con una foto: «aggiungi questo scontrino alle spese».
  static bool richiesta(String q) => _scontrino.hasMatch(q) && _aggiungi.hasMatch(q);

  /// Senza foto: «mandami il foglio spese in Excel».
  static bool esporta(String q) => _esporta.hasMatch(q);

  static String istruzioneFoto(DateTime oggi) =>
      'Leggi lo scontrino (o ricevuta) nella foto. Rispondi SOLO con JSON: '
      '{"negozio":"","data":"AAAA-MM-GG","totale":0.00,"categoria":"${categorie.join('|')}","voci":[{"nome":"","prezzo":0.00}]}. '
      'Il totale è quello pagato. Se la data non si legge usa ${oggi.toIso8601String().substring(0, 10)}. '
      'Se la foto non è uno scontrino rispondi {"errore":"non è uno scontrino"}.';

  static Spesa? leggi(String risposta, DateTime oggi) {
    final s = risposta.trim();
    final i = s.indexOf('{'), f = s.lastIndexOf('}');
    if (i < 0 || f <= i) return null;
    try {
      final j = jsonDecode(s.substring(i, f + 1));
      if (j is! Map || j['errore'] != null) return null;
      double? n(Object? x) => x is num ? x.toDouble() : double.tryParse('$x'.replaceAll('€', '').replaceAll(',', '.').trim());
      final totale = n(j['totale']);
      if (totale == null || totale <= 0 || totale > 100000) return null;
      final c = '${j['categoria'] ?? ''}'.toLowerCase().trim();
      return Spesa(
        '${j['negozio'] ?? ''}'.trim(),
        DateTime.tryParse('${j['data']}') ?? DateTime(oggi.year, oggi.month, oggi.day),
        totale,
        categorie.contains(c) ? c : 'altro',
        [
          for (final v in (j['voci'] as List? ?? const []))
            if (v is Map)
              if (n(v['prezzo']) case final p?) (nome: '${v['nome'] ?? ''}'.trim(), prezzo: p),
        ].take(60).toList(),
      );
    } catch (_) {
      return null;
    }
  }

  List<Spesa> get spese {
    try {
      return [
        for (final j in jsonDecode(_a.leggi(_dati) ?? '[]') as List)
          if (Spesa.daJson(j) case final s?) s,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> aggiungi(Spesa s) async {
    final l = spese..add(s);
    while (l.length > massimo) {
      l.removeAt(0);
    }
    await _a.scrivi(_dati, jsonEncode([for (final x in l) x.toJson()]));
  }

  Future<void> togliUltima() async {
    final l = spese;
    if (l.isEmpty) return;
    l.removeLast();
    await _a.scrivi(_dati, jsonEncode([for (final x in l) x.toJson()]));
  }

  static String euro(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} €';
  static String _g(DateTime d) => '${d.day}/${d.month}/${d.year}';

  /// Totale del mese di [d].
  double totaleMese(DateTime d) =>
      spese.where((s) => s.data.year == d.year && s.data.month == d.month).fold(0.0, (a, s) => a + s.totale);

  String conferma(List<Spesa> aggiunte, DateTime adesso) {
    final righe = aggiunte.map((s) => '${s.negozio.isEmpty ? 'Scontrino' : s.negozio} del ${_g(s.data)}: ${euro(s.totale)} (${s.categoria})');
    final mese = aggiunte.last.data;
    return 'Aggiunt${aggiunte.length == 1 ? 'o' : 'i'} al foglio spese: ${righe.join('; ')}. '
        'Nel foglio ci sono ${spese.length} scontrini; totale di ${_mesi[mese.month - 1]} ${euro(totaleMese(mese))}. '
        'Scrivi «foglio spese in Excel» per averlo.';
  }

  static const _mesi = ['gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio', 'agosto', 'settembre',
      'ottobre', 'novembre', 'dicembre'];

  /// I dati per l'Excel: foglio Scontrini, foglio Voci, foglio Per mese e categoria.
  Map<String, dynamic> perExcel() {
    final l = [...spese]..sort((a, b) => a.data.compareTo(b.data));
    final perMese = <String, Map<String, double>>{};
    for (final s in l) {
      final k = '${s.data.year}-${s.data.month.toString().padLeft(2, '0')}';
      final m = perMese.putIfAbsent(k, () => {});
      m[s.categoria] = (m[s.categoria] ?? 0) + s.totale;
    }
    return {
      'titolo': 'Foglio spese',
      'fogli': [
        {
          'nome': 'Scontrini',
          'righe': [
            ['Data', 'Negozio', 'Categoria', 'Totale €'],
            for (final s in l) [s.data.toIso8601String().substring(0, 10), s.negozio, s.categoria, s.totale],
          ],
        },
        {
          'nome': 'Voci',
          'righe': [
            ['Data', 'Negozio', 'Voce', 'Prezzo €'],
            for (final s in l)
              for (final v in s.voci) [s.data.toIso8601String().substring(0, 10), s.negozio, v.nome, v.prezzo],
          ],
        },
        {
          'nome': 'Per mese',
          'righe': [
            ['Mese', ...categorie, 'Totale €'],
            for (final e in perMese.entries)
              [e.key, for (final c in categorie) e.value[c] ?? 0, e.value.values.fold(0.0, (a, b) => a + b)],
          ],
        },
      ],
    };
  }
}
