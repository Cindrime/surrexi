/// Sorveglia una pagina (15/12/2026): «avvisami quando il prezzo di https://… scende sotto 50 €»,
/// «avvisami quando su https://… compare "disponibile"», «tienimi d'occhio https://…».
/// Il server la riapre ogni 30 minuti e manda una notifica push (server/surrexi/sorveglia.js).
class SorvegliaPagina {
  SorvegliaPagina(this.url, this.modo, {this.soglia, this.parola});

  static const chiave = 'mira-sorveglia';

  final String url;

  /// 'prezzo', 'parola' o 'cambia'.
  final String modo;
  final double? soglia;
  final String? parola;

  static final _url = RegExp(r'https?://[^\s<>"«»]+', caseSensitive: false);
  static final _avvisami = RegExp(
      r'\b(avvisami|avvertimi|dimmi|fammi sapere|notificami|sorveglia|tieni d.occhio|tienimi d.occhio|controlla ogni tanto|monitora)\b',
      caseSensitive: false,
      unicode: true);
  static final _prezzo = RegExp(
      r'(?:scende|cala|va|arriva|costa|sotto|meno di|inferiore a)\D{0,25}?(\d{1,3}(?:[.\s]\d{3})*(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?)\s*(?:€|(?:euro|eur)\b)',
      caseSensitive: false,
      unicode: true);
  static final _parola = RegExp(
      r'(?:compare|appare|c.è|ci sarà|esce|trovi|scritto)\s+(?:la parola\s+|la scritta\s+)?["“«]([^"”»]{2,80})["”»]',
      caseSensitive: false,
      unicode: true);

  /// La richiesta di sorvegliare una pagina, o null.
  static SorvegliaPagina? leggi(String q) {
    final u = _url.firstMatch(q);
    if (u == null || !_avvisami.hasMatch(q)) return null;
    final url = u.group(0)!.replaceAll(RegExp(r'[.,;:!?)\]]+$'), '');
    final resto = q.replaceRange(u.start, u.end, ' ');
    final p = _prezzo.firstMatch(resto);
    if (p != null) {
      final v = numero(p.group(1)!);
      if (v != null && v > 0) return SorvegliaPagina(url, 'prezzo', soglia: v);
    }
    final w = _parola.firstMatch(resto);
    if (w != null) return SorvegliaPagina(url, 'parola', parola: w.group(1)!.trim());
    if (RegExp(r'\b(cambia|cambiamenti|novità|aggiorna|si aggiorna|tieni d.occhio|tienimi d.occhio|sorveglia|monitora)\b',
            caseSensitive: false, unicode: true)
        .hasMatch(resto)) {
      return SorvegliaPagina(url, 'cambia');
    }
    return null;
  }

  /// «1.299,00» → 1299; «59.90» → 59.9; «59,9» → 59.9.
  static double? numero(String s) {
    var t = s.replaceAll(RegExp(r'\s'), '');
    if (RegExp(r',\d{1,2}$').hasMatch(t)) {
      t = t.replaceAll('.', '').replaceAll(',', '.');
    } else if (RegExp(r'\.\d{3}(?:\.|$)').hasMatch(t)) {
      t = t.replaceAll('.', '');
    }
    return double.tryParse(t);
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'modo': modo,
        if (soglia != null) 'soglia': soglia,
        if (parola != null) 'parola': parola,
      };

  static String euro(num v) {
    final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll('.', ',');
    return '$s €';
  }

  /// Cosa sorveglia, in una riga.
  static String descrivi(Map<String, dynamic> v) {
    final s = v['soglia'];
    switch (v['modo']) {
      case 'prezzo':
        return 'prezzo sotto ${euro(s is num ? s : 0)}';
      case 'parola':
        return 'quando compare «${v['parola']}»';
      default:
        return 'quando cambia';
    }
  }

  /// Risposta in chat dopo che il server ha letto la pagina la prima volta.
  String conferma(String titolo, Map<String, dynamic> stato) {
    final nome = titolo.trim().isEmpty ? Uri.tryParse(url)?.host ?? url : titolo.trim();
    final adesso = switch (modo) {
      'prezzo' => stato['valore'] is num
          ? 'Adesso il prezzo più basso che vedo è ${euro(stato['valore'] as num)}'
              '${(stato['valore'] as num) <= soglia! ? ': è già sotto la soglia, ti avviso se risale e poi riscende' : ''}.'
          : 'Adesso non trovo prezzi in euro nella pagina: ti avviso appena ne compare uno sotto la soglia.',
      'parola' => stato['presente'] == true
          ? '«$parola» c’è già adesso: ti avviso se sparisce e poi ricompare.'
          : 'Adesso «$parola» non c’è.',
      _ => 'Ho preso nota di com’è adesso.',
    };
    return 'D’accordo, sorveglio «$nome» (${descrivi(toJson())}). $adesso '
        'La ricontrollo ogni mezz’ora per 30 giorni e ti mando una notifica. '
        'Le pagine sorvegliate sono in Strumenti di Mira › Pagine sorvegliate.';
  }
}
