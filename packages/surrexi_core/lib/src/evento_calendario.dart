import 'promemoria.dart';

/// «Mettimi in calendario il dentista giovedì alle 15» (15/12/2026): Mira prepara l'evento,
/// tu lo confermi, l'app lo scrive nel calendario del telefono. Data e ora si leggono come nei
/// promemoria (RichiestaPromemoria), sul telefono, senza chiedere al modello.
class EventoCalendario {
  final String titolo;
  final DateTime inizio;
  final DateTime fine;
  final bool tuttoIlGiorno;
  const EventoCalendario(this.titolo, this.inizio, this.fine, {this.tuttoIlGiorno = false});

  static const chiave = 'mira-calendario-scrivi';

  static final _inizio = RegExp(
      r"^\s*(?:(?:ehi\s+|ciao\s+)?mira\s*[,:!]?\s*)?(?:per\s+favore\s+)?(?:(?:mi\s+)?(?:puoi|potresti)\s+)?"
      r"(?:(?:mett|aggiung|segn|scriv|inser|annot|fiss)\w*\s+(?:(?:in|nel|sul|al|alla|nell'|nella)\s*(?:mio\s+|mia\s+)?(?:calendario|agenda)\b"
      r"|(?:un\s+|l')?(?:evento|appuntamento|impegno)\s+(?:(?:in|nel|sul)\s+(?:mio\s+)?(?:calendario|agenda)\b)?)"
      r"|(?:crea|creami|fammi)\s+(?:un\s+)?(?:evento|appuntamento|impegno)(?:\s+(?:in|nel|sul)\s+(?:mio\s+)?(?:calendario|agenda))?\b)"
      r"\s*(?:che\s+|:|,|per\s+)?\s*",
      caseSensitive: false,
      unicode: true);
  static final _intervallo = RegExp(
      r"\bdalle\s+(\d{1,2})(?:[:.](\d{2}))?\s+alle\s+(\d{1,2})(?:[:.](\d{2}))?\b",
      caseSensitive: false);
  static final _durata = RegExp(
      r"\bper\s+(?:(un'ora|un\s+ora|mezz'ora|mezz\s+ora|un'ora\s+e\s+mezza)|(\d{1,2})\s+or[ae](?:\s+e\s+mezza)?|(\d{1,3})\s+minuti)\b",
      caseSensitive: false);
  static final _haOra = RegExp(
      r"\b(?:alle|all'|a\s+mezzogiorno|mezzogiorno|mezzanotte|ore\s+\d)|\b\d{1,2}[:.]\d{2}\b",
      caseSensitive: false);

  /// L'evento chiesto, o null se la frase non è una richiesta di calendario con una data o un'ora.
  static EventoCalendario? leggi(String frase, [DateTime? adesso]) {
    final m = _inizio.matchAsPrefix(frase);
    if (m == null) return null;
    var resto = frase.substring(m.end).trim();
    if (resto.isEmpty) return null;
    Duration durata = const Duration(hours: 1);
    final iv = _intervallo.firstMatch(resto);
    if (iv != null) {
      final h1 = int.parse(iv.group(1)!), m1 = int.parse(iv.group(2) ?? '0');
      var h2 = int.parse(iv.group(3)!);
      final m2 = int.parse(iv.group(4) ?? '0');
      if (h2 < h1) h2 += 12; // «dalle 11 alle 2»
      final minuti = (h2 * 60 + m2) - (h1 * 60 + m1);
      if (minuti <= 0 || minuti > 24 * 60) return null;
      durata = Duration(minutes: minuti);
      resto = resto.replaceRange(iv.start, iv.end, 'alle ${iv.group(1)}${iv.group(2) != null ? ':${iv.group(2)}' : ''}');
    } else {
      final d = _durata.firstMatch(resto);
      if (d != null) {
        final t = d.group(0)!.toLowerCase();
        if (d.group(1) != null) {
          durata = t.contains('mezz') && !t.contains('ora e') ? const Duration(minutes: 30)
              : t.contains('mezza') ? const Duration(minutes: 90) : const Duration(hours: 1);
        } else if (d.group(2) != null) {
          durata = Duration(minutes: int.parse(d.group(2)!) * 60 + (t.contains('mezza') ? 30 : 0));
        } else {
          durata = Duration(minutes: int.parse(d.group(3)!));
        }
        resto = resto.replaceRange(d.start, d.end, ' ');
      }
    }
    final conOra = _haOra.hasMatch(resto);
    final r = RichiestaPromemoria.leggi('ricordami $resto', adesso);
    if (r == null || r.ripeti != null) return null;
    var titolo = r.testo.replaceFirst(RegExp(r"^(?:il|lo|la|l'|i|gli|le|un|una|uno)\s+", caseSensitive: false), '').trim();
    if (titolo.isEmpty || titolo == 'Promemoria') titolo = 'Impegno';
    titolo = titolo[0].toUpperCase() + titolo.substring(1);
    if (!conOra) {
      final g = DateTime(r.quando.year, r.quando.month, r.quando.day);
      return EventoCalendario(titolo, g, DateTime(g.year, g.month, g.day + 1), tuttoIlGiorno: true);
    }
    return EventoCalendario(titolo, r.quando, r.quando.add(durata));
  }

  static String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// «giovedì 18 dicembre dalle 15:00 alle 16:00»
  String quando(DateTime adesso) {
    final giorno = RichiestaPromemoria.descriviQuando(DateTime(inizio.year, inizio.month, inizio.day, 12), adesso)
        .replaceFirst(RegExp(r'\s+alle\s+12:00$'), '')
        .replaceFirst(RegExp(r'\s+a mezzogiorno$'), '');
    return tuttoIlGiorno ? '$giorno, tutto il giorno' : '$giorno dalle ${_hm(inizio)} alle ${_hm(fine)}';
  }

  String domanda(DateTime adesso) => 'Aggiungo al calendario «$titolo», ${quando(adesso)}?';
  String fatto(DateTime adesso, String calendario) =>
      'Fatto: «$titolo» è nel calendario${calendario.isEmpty ? '' : ' «$calendario»'}, ${quando(adesso)}.';
}
