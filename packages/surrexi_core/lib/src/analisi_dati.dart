/// Analisi dati di CSV ed Excel (15/12/2026): i conti si fanno sul telefono, su TUTTE le righe,
/// e Mira riceve numeri esatti (somme, medie, totali per categoria e per mese) da spiegare e
/// disegnare nei grafici. Così non deve sommare a mente migliaia di righe.
class TabellaDati {
  final List<String> intestazioni;
  final List<List<String>> righe;
  TabellaDati(this.intestazioni, this.righe);

  static const chiave = 'mira-analisi-dati';

  static final _richiesta = RegExp(
      r"(?<![\p{L}\d])(?:analizz\w*|analisi|statistic\w*|medi[ae]|totali?|somm\w*|andament\w*|tendenz\w*|trend|grafic\w*|"
      r"confront\w*|riepilog\w*|quant[ie]\s|massim\w*|minim\w*|percentual\w*|crescit\w*|cosa\s+(?:dicono|emerge)|dati)(?![\p{L}\d])",
      caseSensitive: false,
      unicode: true);

  /// La domanda chiede di lavorare sui numeri del file?
  static bool richiesta(String domanda) => _richiesta.hasMatch(domanda);

  /// Le tabelle nel testo (al massimo 3, una per foglio). Vuota se non sembra un foglio di dati.
  static List<TabellaDati> leggi(String testo) {
    final out = <TabellaDati>[];
    for (final blocco in testo.split(RegExp(r'\n\s*\n'))) {
      final t = _tabella(blocco);
      if (t != null) out.add(t);
      if (out.length == 3) break;
    }
    return out;
  }

  static TabellaDati? _tabella(String blocco) {
    final linee = blocco.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
    if (linee.length < 4) return null;
    final prova = linee.take(50).toList();
    String? sep;
    for (final s in const ['\t', ';', ',', '|']) {
      final n = _celle(prova.first, s).length;
      if (n < 2) continue;
      if (prova.where((l) => _celle(l, s).length == n).length >= prova.length * 0.8) {
        sep = s;
        break;
      }
    }
    if (sep == null) return null;
    final tutte = [for (final l in linee) _celle(l, sep)];
    final n = tutte.first.length;
    final prima = tutte.first;
    final intestazione = prima.where((c) => numero(c) == null && c.trim().isNotEmpty).length >= (n / 2).ceil();
    final nomi = [for (var i = 0; i < n; i++) intestazione && prima[i].trim().isNotEmpty ? prima[i].trim() : 'Colonna ${i + 1}'];
    final righe = [
      for (final r in intestazione ? tutte.skip(1) : tutte) [for (var i = 0; i < n; i++) i < r.length ? r[i].trim() : ''],
    ];
    if (righe.length < 3) return null;
    return TabellaDati(nomi, righe);
  }

  static List<String> _celle(String linea, String sep) {
    if (sep != ',' && sep != ';') return linea.split(sep);
    // CSV con virgolette: «"Rossi, Mario";12»
    final out = <String>[];
    final b = StringBuffer();
    var dentro = false;
    for (var i = 0; i < linea.length; i++) {
      final c = linea[i];
      if (c == '"') {
        if (dentro && i + 1 < linea.length && linea[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          dentro = !dentro;
        }
      } else if (c == sep && !dentro) {
        out.add(b.toString());
        b.clear();
      } else {
        b.write(c);
      }
    }
    out.add(b.toString());
    return out;
  }

  /// «1.234,56 €» → 1234.56; «1,234.56» → 1234.56; «12%» → 12; null se non è un numero.
  static double? numero(String s) {
    var t = s.trim().replaceAll(RegExp(r'[€$£%\s ]'), '');
    if (t.isEmpty || !RegExp(r'^[-+]?[\d.,]+$').hasMatch(t) || !RegExp(r'\d').hasMatch(t)) return null;
    final v = t.lastIndexOf(','), p = t.lastIndexOf('.');
    if (v >= 0 && p >= 0) {
      t = v > p ? t.replaceAll('.', '').replaceAll(',', '.') : t.replaceAll(',', '');
    } else if (v >= 0) {
      t = RegExp(r',\d{3}$').hasMatch(t) && RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(t.replaceFirst(RegExp(r'^[-+]'), ''))
          ? t.replaceAll(',', '')
          : t.replaceAll(',', '.');
    } else if (p >= 0 && RegExp(r'^[-+]?\d{1,3}(\.\d{3}){2,}$').hasMatch(t)) {
      t = t.replaceAll('.', '');
    }
    return double.tryParse(t);
  }

  /// Date «2026-03-05», «05/03/2026», «5/3/26», «2026-03» e numeri seriali di Excel (con [seriale]).
  static DateTime? data(String s, {bool seriale = false}) {
    final t = s.trim();
    var m = RegExp(r'^(\d{4})[-/.](\d{1,2})(?:[-/.](\d{1,2}))?(?:[ T].*)?$').firstMatch(t);
    if (m != null) return _d(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3) ?? '1'));
    m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})(?:\s.*)?$').firstMatch(t);
    if (m != null) {
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      return _d(y, int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
    if (seriale) {
      final n = int.tryParse(t);
      if (n != null && n > 20000 && n < 80000) return DateTime.utc(1899, 12, 30).add(Duration(days: n));
    }
    return null;
  }

  static DateTime? _d(int y, int mese, int g) =>
      mese >= 1 && mese <= 12 && g >= 1 && g <= 31 && y > 1900 && y < 2200 ? DateTime(y, mese, g) : null;

  static String n(double v) {
    if (v == v.roundToDouble() && v.abs() < 1e15) return _migliaia(v.toInt().toString());
    final s = v.toStringAsFixed(v.abs() >= 100 ? 2 : 3).replaceFirst(RegExp(r'0+$'), '');
    final parti = s.split('.');
    return '${_migliaia(parti[0])},${parti[1]}';
  }

  static String _migliaia(String s) {
    final neg = s.startsWith('-');
    final c = neg ? s.substring(1) : s;
    final b = StringBuffer();
    for (var i = 0; i < c.length; i++) {
      if (i > 0 && (c.length - i) % 3 == 0) b.write('.');
      b.write(c[i]);
    }
    return '${neg ? '-' : ''}$b';
  }

  /// Tipo di ogni colonna: 'numero', 'data' o 'testo' (se almeno l'80% delle celle piene lo è).
  late final List<String> tipi = [
    for (var i = 0; i < intestazioni.length; i++) _tipo(i),
  ];

  String _tipo(int i) {
    final piene = [for (final r in righe) if (r[i].isNotEmpty) r[i]];
    if (piene.isEmpty) return 'testo';
    final nomeData = RegExp(r'data|date|giorno|mese|day|month', caseSensitive: false).hasMatch(intestazioni[i]);
    if (piene.where((c) => data(c, seriale: nomeData) != null).length >= piene.length * 0.8) return 'data';
    if (piene.where((c) => numero(c) != null).length >= piene.length * 0.8) return 'numero';
    return 'testo';
  }

  /// Il riepilogo esatto, in testo, per Mira (entro circa [max] caratteri).
  String riepilogo({int max = 6000}) {
    final b = StringBuffer('Righe di dati: ${righe.length}. Colonne: '
        '${[for (var i = 0; i < intestazioni.length; i++) '${intestazioni[i]} (${tipi[i]})'].join(', ')}.\n');
    final numeriche = [for (var i = 0; i < tipi.length; i++) if (tipi[i] == 'numero') i];
    final categorie = <int>[];
    for (var i = 0; i < tipi.length; i++) {
      final valori = [for (final r in righe) if (r[i].isNotEmpty) r[i]];
      if (tipi[i] == 'numero') {
        final v = [for (final c in valori) numero(c)!]..sort();
        if (v.isEmpty) continue;
        final somma = v.fold<double>(0, (a, x) => a + x);
        final mediana = v.length.isOdd ? v[v.length ~/ 2] : (v[v.length ~/ 2 - 1] + v[v.length ~/ 2]) / 2;
        b.writeln('- ${intestazioni[i]}: somma ${n(somma)}, media ${n(somma / v.length)}, mediana ${n(mediana)}, '
            'minimo ${n(v.first)}, massimo ${n(v.last)}, valori ${v.length}${v.length < righe.length ? ', vuote ${righe.length - v.length}' : ''}.');
      } else if (tipi[i] == 'data') {
        final nomeData = RegExp(r'data|date|giorno|mese|day|month', caseSensitive: false).hasMatch(intestazioni[i]);
        final d = [for (final c in valori) data(c, seriale: nomeData)]..removeWhere((x) => x == null);
        if (d.isEmpty) continue;
        d.sort();
        b.writeln('- ${intestazioni[i]}: dal ${_g(d.first!)} al ${_g(d.last!)}.');
        for (final j in numeriche.take(3)) {
          final perMese = <String, double>{};
          for (final r in righe) {
            final x = data(r[i], seriale: nomeData), v = numero(r[j]);
            if (x == null || v == null) continue;
            final k = '${x.year}-${x.month.toString().padLeft(2, '0')}';
            perMese[k] = (perMese[k] ?? 0) + v;
          }
          if (perMese.length >= 2) {
            final chiavi = perMese.keys.toList()..sort();
            final ultime = chiavi.length > 24 ? chiavi.sublist(chiavi.length - 24) : chiavi;
            b.writeln('  ${intestazioni[j]} per mese: ${[for (final k in ultime) '$k ${n(perMese[k]!)}'].join('; ')}.');
          }
        }
      } else {
        final conta = <String, int>{};
        for (final c in valori) {
          conta[c] = (conta[c] ?? 0) + 1;
        }
        final ordinati = conta.entries.toList()..sort((x, y) => y.value - x.value);
        b.writeln('- ${intestazioni[i]}: ${conta.length} valori diversi; i più frequenti: '
            '${[for (final e in ordinati.take(8)) '${e.key} (${e.value})'].join(', ')}.');
        if (conta.length >= 2 && conta.length <= 30 && conta.length < righe.length) categorie.add(i);
      }
    }
    for (final c in categorie.take(2)) {
      for (final j in numeriche.take(3)) {
        final somme = <String, double>{}, quante = <String, int>{};
        for (final r in righe) {
          final v = numero(r[j]);
          if (v == null || r[c].isEmpty) continue;
          somme[r[c]] = (somme[r[c]] ?? 0) + v;
          quante[r[c]] = (quante[r[c]] ?? 0) + 1;
        }
        if (somme.length < 2) continue;
        final ordinati = somme.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
        b.writeln('- ${intestazioni[j]} per ${intestazioni[c]} (somma, media): '
            '${[for (final e in ordinati.take(15)) '${e.key} ${n(e.value)} (${n(e.value / quante[e.key]!)})'].join('; ')}.');
      }
    }
    var s = b.toString();
    if (s.length > max) s = '${s.substring(0, max)}…';
    return s;
  }

  static String _g(DateTime d) => '${d.day}/${d.month}/${d.year}';

  /// Il blocco da aggiungere alla domanda per Mira.
  static String perDomanda(String nome, List<TabellaDati> tabelle) {
    final parti = [
      for (var i = 0; i < tabelle.length; i++) '${tabelle.length > 1 ? 'Foglio/tabella ${i + 1}. ' : ''}${tabelle[i].riepilogo(max: 6000 ~/ tabelle.length)}',
    ];
    return '\n\n[Analisi di «$nome» calcolata sul telefono su TUTTE le righe: questi numeri sono esatti, usali così come sono '
        'e non rifare i conti a mente.\n${parti.join('\n')}\n'
        'Spiega cosa emerge (valori più alti e più bassi, andamento nel tempo, differenze tra categorie, cose strane come '
        'celle vuote o valori fuori scala) e cosa si potrebbe guardare dopo.]';
  }
}
