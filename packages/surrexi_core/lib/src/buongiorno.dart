import 'lavori_in_corso.dart';

/// Buongiorno di Mira (15/12/2026): ogni mattina una notifica con gli impegni del giorno, i promemoria
/// e un lavoro rimasto a metà. Toccandola Mira fa il riepilogo in chat, con il meteo vero del server.
/// Le notifiche si preparano sul telefono per i prossimi 7 giorni a ogni apertura dell'app.
abstract final class Buongiorno {
  static const chiave = 'mira-buongiorno';
  static const chiaveOra = 'mira-buongiorno-ora';
  static const giorni = 7;
  static const payload = 'buongiorno';

  /// Ora del buongiorno (ore, minuti); di default le 8:00.
  static (int, int) ora(String? salvata) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(salvata ?? '');
    if (m == null) return (8, 0);
    final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
    return h < 24 && mi < 60 ? (h, mi) : (8, 0);
  }

  /// Le prossime [giorni] mattine dopo [adesso].
  static List<DateTime> mattine(DateTime adesso, (int, int) ora) {
    var g = DateTime(adesso.year, adesso.month, adesso.day, ora.$1, ora.$2);
    if (!g.isAfter(adesso)) g = DateTime(g.year, g.month, g.day + 1, ora.$1, ora.$2);
    return [for (var i = 0; i < giorni; i++) DateTime(g.year, g.month, g.day + i, ora.$1, ora.$2)];
  }

  /// Testo della notifica di un giorno.
  static String testo({List<String> impegni = const [], List<String> promemoria = const [], String? lavoro}) {
    final parti = <String>[
      if (impegni.isEmpty) 'Nessun impegno in calendario' else 'Oggi: ${impegni.take(3).join(' · ')}${impegni.length > 3 ? ' e altri ${impegni.length - 3}' : ''}',
      if (promemoria.isNotEmpty) 'Promemoria: ${promemoria.take(2).join(' · ')}${promemoria.length > 2 ? '…' : ''}',
      if (lavoro != null) 'Da riprendere: «$lavoro»',
    ];
    return '${parti.join('. ')}. Tocca per il riepilogo con il meteo.';
  }

  /// La domanda che parte toccando la notifica.
  static const domanda = 'Buongiorno Mira! Fammi il riepilogo di oggi: che tempo fa qui, i miei impegni di oggi '
      'e cosa avevo lasciato a metà.';
}

/// Riprendere il filo all'apertura (15/12/2026): se l'app non si apriva da qualche ora e c'è un
/// lavoro rimasto a metà negli ultimi 7 giorni, Mira lo ricorda con un tasto «Riprendi».
abstract final class RipresaFilo {
  static const chiave = 'mira-riprendi-filo';
  static const chiaveUltima = 'mira-ultima-apertura';
  static const pausa = Duration(hours: 3);

  static LavoroInCorso? daRiprendere(List<LavoroInCorso> lavori, int? ultimaApertura, int adesso) {
    if (ultimaApertura == null || adesso - ultimaApertura < pausa.inMilliseconds) return null;
    final recenti = lavori.where((l) => adesso - l.aggiornata < const Duration(days: 7).inMilliseconds).toList()
      ..sort((a, b) => b.aggiornata.compareTo(a.aggiornata));
    return recenti.isEmpty ? null : recenti.first;
  }

  static String testo(LavoroInCorso l) => 'Bentornato! L’ultima volta stavamo lavorando a «${l.argomento}»'
      '${l.prossimoPasso.isEmpty ? '' : ': il prossimo passo era ${l.prossimoPasso}'}. Vuoi riprendere?';

  static String domanda(LavoroInCorso l) => 'Riprendiamo «${l.argomento}»'
      '${l.prossimoPasso.isEmpty ? '' : ': il prossimo passo era ${l.prossimoPasso}'}.';
}
