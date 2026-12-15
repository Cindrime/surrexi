/// Promemoria detti in chat a Mira (6/12/2026): «ricordami alle 18 di chiamare Marco».
///
/// La frase si interpreta sul telefono, senza chiedere al modello: così l'orario è
/// sempre quello giusto e il promemoria funziona anche se il pod è spento.
/// L'app programma poi una notifica locale (vedi servizi/promemoria.dart).
class RichiestaPromemoria {
  final DateTime quando;
  final String testo;

  /// Promemoria che si ripete (15/12/2026): 'giorno', 'settimana' o 'mese'; null = una volta sola.
  /// [quando] è la prima volta.
  final String? ripeti;

  /// Chat da riaprire toccando la notifica (15/12/2026): «ricordami domani di riprendere questo lavoro».
  final String? conversazione;

  /// Compito programmato (15/12/2026): «ogni mattina alle 7 dimmi le notizie»: toccando la notifica
  /// Mira fa [testo] in una chat nuova.
  final bool compito;
  const RichiestaPromemoria(this.quando, this.testo, {this.ripeti, this.conversazione, this.compito = false});

  static final _imperativo = RegExp(
      r"^(?:cercami|cerca|dimmi|fammi|trovami|trova|riassumi|riassumimi|controlla|preparami|prepara|scrivimi|scrivi|"
      r"mandami|elencami|spiegami|aggiornami|leggimi|consigliami|calcola|traduci)\b",
      caseSensitive: false);
  static final _inizioTempo = RegExp(
      r"^\s*(?:ogni|tutti\s+i|tutte\s+le|domani|dopodomani|stasera|stamattina|domattina|oggi|alle|tra|fra|luned|marted|mercoled|gioved|venerd|sabato|domenica|il\s+\d)",
      caseSensitive: false);

  /// «Ogni mattina alle 7 dimmi le notizie sull'Italia»: un compito per Mira a un'ora data.
  static RichiestaPromemoria? leggiCompito(String frase, [DateTime? adesso]) {
    final f = frase.trim().replaceFirst(RegExp(r'^(?:(?:ehi\s+|ciao\s+)?mira\s*[,:!]?\s*)', caseSensitive: false), '');
    if (!_inizioTempo.hasMatch(f)) return null;
    final r = leggi('ricordami $f', adesso);
    if (r == null || !_imperativo.hasMatch(r.testo)) return null;
    return RichiestaPromemoria(r.quando, r.testo, ripeti: r.ripeti, compito: true);
  }

  /// Il promemoria parla di riprendere il lavoro di questa chat?
  static bool riguardaQuestaChat(String testo) => RegExp(
          r"\b(?:riprend\w*|continu\w*|finir\w*|completar\w*|torn\w*\s+(?:su|a))\b.*\b(?:quest[oa]|lavoro|chat|discorso|qui|dove\s+eravamo|da\s+dove)\b|"
          r"\b(?:te\s+lo|me\s+lo)\s+ricord\w*",
          caseSensitive: false)
      .hasMatch(testo);

  /// Lo stesso promemoria legato a una chat, con il titolo della chat nel testo.
  RichiestaPromemoria perChat(String id, String titolo) {
    final t = titolo.trim();
    return RichiestaPromemoria(quando, t.isEmpty ? testo : 'Riprendere «${t.length > 80 ? '${t.substring(0, 79)}…' : t}»',
        ripeti: ripeti, conversazione: id);
  }

  /// Conferma di un compito programmato.
  String confermaCompito(DateTime adesso) => 'Fatto: ${ripeti == null ? descriviQuando(quando, adesso) : descriviRipeti(quando, ripeti!)} '
      'ti arriva una notifica; toccandola faccio questo: «$testo». Lo togli dal menu ☰ › Promemoria.';

  /// Dati salvati nella notifica: «quando|ripeti|chat|c» (c = compito per Mira).
  String get payload =>
      [quando.toIso8601String(), ripeti ?? '', conversazione ?? '', if (compito) ...['c', testo]].join('|').replaceFirst(RegExp(r'\|+$'), '');

  @override
  String toString() => 'RichiestaPromemoria($quando, $testo${ripeti == null ? '' : ', ogni $ripeti'})';

  // «ogni giorno», «tutti i giorni», «ogni mattina», «ogni lunedì», «tutti i venerdì», «ogni settimana»,
  // «ogni mese il 5», «il 5 di ogni mese».
  static final _ripeti = RegExp(
      r"\b(?:(?:il\s+)?(\d{1,2})\s+(?:di\s+)?ogni\s+mese|ogni\s+mese(?:\s+(?:il\s+)?(\d{1,2})\b)?|"
      r"(?:ogni|tutti\s+i|tutte\s+le)\s+(giorn[oi]|mattin[ae]|ser[ae]|settiman[ae]|"
      r"luned[iì]|marted[iì]|mercoled[iì]|gioved[iì]|venerd[iì]|sabat[oi]|domenich?e|domenica))(?=$|[\s,.;:!?])",
      caseSensitive: false);

  /// La volta dopo [q] per un promemoria che si ripete.
  static DateTime prossima(DateTime q, String ripeti) => switch (ripeti) {
        'giorno' => DateTime(q.year, q.month, q.day + 1, q.hour, q.minute),
        'settimana' => DateTime(q.year, q.month, q.day + 7, q.hour, q.minute),
        _ => DateTime(q.year, q.month + 1, q.day, q.hour, q.minute),
      };

  /// La prossima volta, a partire da [adesso], di un promemoria iniziato a [inizio].
  static DateTime prossimaDopo(DateTime inizio, String? ripeti, DateTime adesso) {
    if (ripeti == null) return inizio;
    var q = inizio;
    for (var i = 0; i < 2000 && !q.isAfter(adesso); i++) {
      q = prossima(q, ripeti);
    }
    return q;
  }

  static final _inizio = RegExp(
      r"^\s*(?:(?:ehi\s+|ciao\s+)?mira\s*[,:!]?\s*)?(?:per\s+favore\s+|per\s+piacere\s+)?"
      r"(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+ricordarmi|ricordami|ricorda(?:ti)?\s+di\s+ricordarmi|"
      r"(?:mettimi|metti|imposta(?:mi)?|crea(?:mi)?|fammi)\s+(?:un\s+)?promemoria(?:\s+per)?|promemoria\s*:?)\s*",
      caseSensitive: false);
  // «ricordami cosa ti ho detto», «ricordami chi è…»: sono domande, non promemoria.
  static final _domanda = RegExp(
      r"^(?:cosa|che\s+cosa|chi|come|dove|qual[ei]?|quant[oiae]|perch[eé]|se\s|quando\s+(?:è|era|ho|hai|abbiamo))\b",
      caseSensitive: false);

  static const _giorni = {
    'lunedì': 1, 'lunedi': 1, 'martedì': 2, 'martedi': 2, 'mercoledì': 3, 'mercoledi': 3,
    'giovedì': 4, 'giovedi': 4, 'venerdì': 5, 'venerdi': 5, 'sabato': 6, 'domenica': 7,
  };
  static const _mesi = {
    'gennaio': 1, 'febbraio': 2, 'marzo': 3, 'aprile': 4, 'maggio': 5, 'giugno': 6, 'luglio': 7,
    'agosto': 8, 'settembre': 9, 'ottobre': 10, 'novembre': 11, 'dicembre': 12,
  };
  static const _numeri = {
    'un': 1, 'uno': 1, 'una': 1, "un'": 1, 'due': 2, 'tre': 3, 'quattro': 4, 'cinque': 5, 'sei': 6,
    'sette': 7, 'otto': 8, 'nove': 9, 'dieci': 10, 'undici': 11, 'dodici': 12, 'quindici': 15,
    'venti': 20, 'trenta': 30, 'quaranta': 40, 'quarantacinque': 45, 'cinquanta': 50,
  };

  static int? _numero(String s) => int.tryParse(s) ?? _numeri[s.toLowerCase()];

  static const _n = r"(\d{1,3}|un'|una|un|uno|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|undici|dodici|quindici|venti|trenta|quaranta|quarantacinque|cinquanta)";
  static final _relativo = RegExp(
      r"\b(?:tra|fra)\s+(?:(mezz'?ora|mezza\s+ora)|" + _n + r"\s*(minut[oi]|min|or[ae]|giorn[oi])(?:\s+e\s+mezz[ao])?)",
      caseSensitive: false);
  static final _giorno = RegExp(
      r"\b(oggi|stasera|stanotte|stamattina|domattina|dopodomani|domani(?:\s+(?:mattina|pomeriggio|sera))?|"
      r"(?:(?:il\s+)?prossimo\s+|questo\s+|(?:la\s+)?prossima\s+|questa\s+)?(?:luned[iì]|marted[iì]|mercoled[iì]|gioved[iì]|venerd[iì]|sabato|domenica)(?:\s+prossim[oa])?(?:\s+(?:mattina|pomeriggio|sera))?)(?=$|[\s,.;:!?])",
      caseSensitive: false);
  static final _data = RegExp(
      r"\b(?:il\s+|l'|per\s+il\s+)?(\d{1,2})(?:\s+(gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre)|[/.-](\d{1,2}))(?:[/.-]?\s*(\d{4}))?\b",
      caseSensitive: false);
  static final _ora = RegExp(
      r"\b(?:alle(?:\s+ore)?|all'|verso\s+le|per\s+le|ore)\s*(\d{1,2}|una|uno)(?:\s*[:.]\s*(\d{2})|\s+e\s+(mezza|mezzo|un\s+quarto|quindici|trenta|\d{1,2})|\s+meno\s+(un\s+quarto|\d{1,2}))?"
      r"(?:\s+(?:di|del|della)\s+(mattina|pomeriggio|sera|notte))?\b",
      caseSensitive: false);
  static final _mezzogiorno = RegExp(r"\b(?:a\s+)?(mezzogiorno|mezzanotte)\b", caseSensitive: false);

  /// Riconosce un promemoria nella frase. Restituisce null se la frase non è un
  /// promemoria o se non dice quando (allora la domanda va a Mira come sempre).
  static RichiestaPromemoria? leggi(String frase, [DateTime? adesso]) {
    final ora0 = adesso ?? DateTime.now();
    final m = _inizio.matchAsPrefix(frase);
    if (m == null) return null;
    var resto = frase.substring(m.end).trim();
    if (resto.isEmpty || _domanda.hasMatch(resto)) return null;
    String? ripeti;
    final rp = _ripeti.firstMatch(resto);
    if (rp != null) {
      final giornoMese = rp.group(1) ?? rp.group(2);
      final w = (rp.group(3) ?? '').toLowerCase();
      String sostituto;
      if (rp.group(0)!.toLowerCase().contains('mese')) {
        ripeti = 'mese';
        if (giornoMese != null) {
          final n = int.parse(giornoMese);
          if (n < 1 || n > 28) return null; // 29-31 non esistono tutti i mesi
          // Questo mese se il giorno non è passato, altrimenti il prossimo (l'orario si controlla dopo).
          final mese = n >= ora0.day ? ora0.month : ora0.month % 12 + 1;
          sostituto = 'il $n ${_mesi.keys.elementAt(mese - 1)}';
        } else {
          sostituto = 'il ${ora0.day.clamp(1, 28)} ${_mesi.keys.elementAt(ora0.month - 1)}';
        }
      } else if (w.startsWith('giorn') || w.startsWith('mattin') || w.startsWith('ser')) {
        ripeti = 'giorno';
        sostituto = w.startsWith('mattin') ? ' stamattina ' : w.startsWith('ser') ? ' stasera ' : ' oggi ';
      } else if (w.startsWith('settiman')) {
        ripeti = 'settimana';
        sostituto = ' oggi ';
      } else {
        ripeti = 'settimana';
        sostituto = ' ${w.startsWith('sabat') ? 'sabato' : w.startsWith('domenic') ? 'domenica' : w} ';
      }
      resto = resto.replaceRange(rp.start, rp.end, sostituto).trim();
      // Senza orario: mattina alle 9, sera alle 20, altrimenti alle 9.
      if (_ora.firstMatch(resto) == null && _mezzogiorno.firstMatch(resto) == null) {
        resto = '$resto ${w.startsWith('ser') ? 'alle 20' : 'alle 9 di mattina'}';
      }
    }
    final tolti = <Match>[];
    DateTime? quando;
    String? parteGiorno;

    final rel = _relativo.firstMatch(resto);
    if (rel != null) {
      tolti.add(rel);
      if (rel.group(1) != null) {
        quando = ora0.add(const Duration(minutes: 30));
      } else {
        final n = _numero(rel.group(2)!)!;
        final unita = rel.group(3)!.toLowerCase();
        final mezza = rel.group(0)!.toLowerCase().contains(' e mezz');
        if (unita.startsWith('min')) {
          quando = ora0.add(Duration(minutes: n));
        } else if (unita.startsWith('or')) {
          quando = ora0.add(Duration(minutes: n * 60 + (mezza ? 30 : 0)));
        } else {
          final g = ora0.add(Duration(days: n));
          quando = DateTime(g.year, g.month, g.day, ora0.hour, ora0.minute);
        }
      }
      if (!quando.isAfter(ora0)) return null;
    }

    DateTime? giorno;
    if (quando == null) {
      // L'orario si cerca per primo, così «18.30» non diventa una data.
      final o = _ora.firstMatch(resto);
      final senzaOra = o == null ? resto : resto.replaceRange(o.start, o.end, ' ' * (o.end - o.start));
      final d = _data.firstMatch(senzaOra);
      final g = _giorno.firstMatch(senzaOra);
      if (d != null) {
        tolti.add(d);
        final gg = int.parse(d.group(1)!);
        final mese = d.group(2) != null ? _mesi[d.group(2)!.toLowerCase()]! : int.parse(d.group(3)!);
        var anno = d.group(4) != null ? int.parse(d.group(4)!) : ora0.year;
        if (mese < 1 || mese > 12 || gg < 1 || gg > 31) return null;
        var c = DateTime(anno, mese, gg);
        if (c.month != mese) return null;
        if (d.group(4) == null && c.isBefore(DateTime(ora0.year, ora0.month, ora0.day))) {
          anno++;
          c = DateTime(anno, mese, gg);
        }
        giorno = c;
      } else if (g != null) {
        tolti.add(g);
        final w = g.group(1)!.toLowerCase();
        final oggi = DateTime(ora0.year, ora0.month, ora0.day);
        for (final p in ['mattina', 'pomeriggio', 'sera']) {
          if (w.endsWith(p)) parteGiorno = p;
        }
        if (w.startsWith('dopodomani')) {
          giorno = DateTime(oggi.year, oggi.month, oggi.day + 2);
        } else if (w.startsWith('domani') || w == 'domattina') {
          giorno = DateTime(oggi.year, oggi.month, oggi.day + 1);
          if (w == 'domattina') parteGiorno = 'mattina';
        } else if (w == 'oggi' || w == 'stasera' || w == 'stanotte' || w == 'stamattina') {
          giorno = oggi;
          parteGiorno ??= switch (w) { 'stasera' => 'sera', 'stanotte' => 'notte', 'stamattina' => 'mattina', _ => null };
        } else {
          final nome = _giorni.keys.firstWhere((k) => w.contains(k));
          var diff = (_giorni[nome]! - ora0.weekday) % 7;
          if (diff == 0 && w.contains('prossim')) diff = 7;
          giorno = DateTime(oggi.year, oggi.month, oggi.day + diff);
        }
      }

      int? h;
      var min = 0;
      final mz = _mezzogiorno.firstMatch(senzaOra);
      if (o != null) {
        tolti.add(o);
        final hs = o.group(1)!.toLowerCase();
        h = hs == 'una' || hs == 'uno' ? 1 : int.parse(hs);
        if (o.group(2) != null) {
          min = int.parse(o.group(2)!);
        } else if (o.group(3) != null) {
          final e = o.group(3)!.toLowerCase();
          min = e.startsWith('mezz') || e == 'trenta' ? 30 : e == 'un quarto' || e == 'quindici' ? 15 : int.parse(e);
        } else if (o.group(4) != null) {
          final meno = o.group(4)!.toLowerCase() == 'un quarto' ? 15 : int.parse(o.group(4)!);
          h = h - 1;
          min = 60 - meno;
        }
        final p = o.group(5)?.toLowerCase() ?? parteGiorno;
        if (p != null && h < 12 && (p == 'pomeriggio' || p == 'sera')) h += 12;
        if (p == 'notte' && h == 12) h = 0;
      } else if (mz != null) {
        tolti.add(mz);
        h = mz.group(1)!.toLowerCase() == 'mezzogiorno' ? 12 : 0;
        if (h == 0 && giorno != null) giorno = DateTime(giorno.year, giorno.month, giorno.day + 1);
      }
      if (h != null && (h < 0 || h > 23 || min < 0 || min > 59)) return null;

      if (h == null && giorno == null) return null;
      if (h == null) {
        h = switch (parteGiorno) { 'pomeriggio' => 15, 'sera' => 20, 'notte' => 22, _ => 9 };
        if (giorno == DateTime(ora0.year, ora0.month, ora0.day) && parteGiorno == null) return null;
      }
      if (giorno == null) {
        var c = DateTime(ora0.year, ora0.month, ora0.day, h, min);
        // «alle 6» detto alle 15 vuol dire le 18; detto alle 22, domani alle 6.
        if (!c.isAfter(ora0) && h < 12 && o?.group(5) == null) {
          final sera = c.add(const Duration(hours: 12));
          c = sera.isAfter(ora0) ? sera : DateTime(ora0.year, ora0.month, ora0.day + 1, h, min);
        } else if (!c.isAfter(ora0)) {
          c = DateTime(ora0.year, ora0.month, ora0.day + 1, h, min);
        }
        quando = c;
      } else {
        quando = DateTime(giorno.year, giorno.month, giorno.day, h, min);
        if (!quando.isAfter(ora0)) {
          if (ripeti == null && giorno == DateTime(ora0.year, ora0.month, ora0.day) && h < 12 && o?.group(5) == null &&
              quando.add(const Duration(hours: 12)).isAfter(ora0) && parteGiorno != 'mattina') {
            quando = quando.add(const Duration(hours: 12));
          } else if (ripeti != null) {
            quando = prossimaDopo(quando, ripeti, ora0);
          } else {
            return null;
          }
        }
      }
    }

    // Il testo del promemoria è ciò che resta, senza «di», «che» e punteggiatura finale.
    tolti.sort((a, b) => b.start - a.start);
    for (final t in tolti) {
      resto = resto.replaceRange(t.start, t.end, ' ');
    }
    resto = resto.replaceAll(RegExp(r'\s+'), ' ').trim();
    resto = resto.replaceFirst(RegExp(r"^(?:[,:;-]\s*)?(?:e\s+)?(?:di\s+|che\s+|d'|per\s+|a\s+)?", caseSensitive: false), '');
    resto = resto.replaceFirst(RegExp(r"[\s,;:.!?]*(?:,?\s*(?:per\s+favore|grazie))?[\s,;:.!?]*$", caseSensitive: false), '');
    resto = resto.replaceFirst(RegExp(r"\s+(?:di|che|e|per)$", caseSensitive: false), '').trim();
    if (resto.isEmpty) resto = 'Promemoria';
    resto = resto[0].toUpperCase() + resto.substring(1);
    if (resto.length > 180) resto = '${resto.substring(0, 177)}…';
    return RichiestaPromemoria(quando, resto, ripeti: ripeti);
  }

  /// Frase di conferma mostrata in chat.
  String conferma(DateTime adesso) => ripeti == null
      ? 'Fatto: ti ricorderò «$testo» ${descriviQuando(quando, adesso)}. '
          'Arriverà come notifica sul telefono, anche con l’app chiusa.'
      : 'Fatto: ti ricorderò «$testo» ${descriviRipeti(quando, ripeti!)}, la prima volta ${descriviQuando(quando, adesso)}. '
          'Arriverà come notifica sul telefono, anche con l’app chiusa; lo togli dal menu ☰ › Promemoria.';

  /// Conferma con la chat da riaprire.
  String confermaConChat(DateTime adesso) => '${conferma(adesso)} Toccando la notifica si riapre questa chat.';

  static String descriviRipeti(DateTime q, String ripeti) {
    final ora = '${q.hour.toString().padLeft(2, '0')}:${q.minute.toString().padLeft(2, '0')}';
    return switch (ripeti) {
      'giorno' => 'ogni giorno alle $ora',
      'settimana' => 'ogni ${_nomiGiorni[q.weekday - 1]} alle $ora',
      _ => 'il ${q.day} di ogni mese alle $ora',
    };
  }

  static const _nomiGiorni = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];
  static const _nomiMesi = ['gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio', 'agosto',
    'settembre', 'ottobre', 'novembre', 'dicembre'];

  static String descriviQuando(DateTime q, DateTime adesso) {
    final ora = '${q.hour.toString().padLeft(2, '0')}:${q.minute.toString().padLeft(2, '0')}';
    final oggi = DateTime(adesso.year, adesso.month, adesso.day);
    final g = DateTime(q.year, q.month, q.day);
    final diff = g.difference(oggi).inHours ~/ 24;
    final giorno = switch (diff) {
      0 => 'oggi',
      1 => 'domani',
      2 => 'dopodomani',
      _ when diff < 7 => _nomiGiorni[q.weekday - 1],
      _ => '${_nomiGiorni[q.weekday - 1]} ${q.day} ${_nomiMesi[q.month - 1]}${q.year != adesso.year ? ' ${q.year}' : ''}',
    };
    return '$giorno alle $ora';
  }
}
