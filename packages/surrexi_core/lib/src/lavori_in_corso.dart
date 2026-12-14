import 'dart:convert';

import 'archivio.dart';

/// Un lavoro rimasto a metà: cosa chiedeva l'utente, a che punto è, cosa resta da fare.
class LavoroInCorso {
  final String argomento;
  final String richiesta;
  final String stato;
  final String prossimoPasso;
  final int aggiornata;
  /// Chat in cui è stato visto l'ultima volta: nella stessa chat non serve riproporlo.
  final String chat;
  const LavoroInCorso(this.argomento, this.richiesta, this.stato, this.prossimoPasso, this.aggiornata, this.chat);

  Map<String, Object> toJson() => {
        'argomento': argomento,
        'richiesta': richiesta,
        'stato': stato,
        'prossimo_passo': prossimoPasso,
        'aggiornata': aggiornata,
        'chat': chat,
      };

  static LavoroInCorso? daJson(Object? j) {
    if (j is! Map) return null;
    final a = j['argomento'], r = j['richiesta'], s = j['stato'], p = j['prossimo_passo'];
    if (a is! String || r is! String || s is! String || p is! String) return null;
    return LavoroInCorso(a, r, s, p, (j['aggiornata'] as num?)?.toInt() ?? 0, (j['chat'] as String?) ?? '');
  }
}

/// Memoria dei lavori in corso di Mira (14/12/2026): quando l'utente apre una chat nuova,
/// Mira sa cosa era rimasto a metà e lo propone, senza imporlo. Le voci le annota Mira
/// dopo gli scambi (insieme al quaderno, con la stessa richiesta); l'utente le vede e le
/// cancella dalla pagina Memoria. Restano solo su questo telefono. Acceso di default.
class LavoriInCorso {
  static const _k = 'mira-lavori', _kAttivo = 'mira-lavori-attivo';
  static const maxLavori = 8, maxRichiesta = 200, maxStato = 300, maxPasso = 200;
  /// Oltre questi giorni un lavoro non si propone più (e al prossimo salvataggio sparisce).
  static const giorniValidi = 30;
  static final _segreti = RegExp(
      r"\b(password|passcode|pin|token|iban|carta di credito|cvv|otp|chiave api|codice fiscale|credenzial\w*)\b|\d{9,}",
      caseSensitive: false);

  final Archivio _a;
  final int Function() _adesso;
  LavoriInCorso(this._a, {int Function()? adesso}) : _adesso = adesso ?? (() => DateTime.now().millisecondsSinceEpoch);

  bool get attivo => _a.leggi(_kAttivo) != '0';
  Future<void> impostaAttivo(bool v) => _a.scrivi(_kAttivo, v ? '1' : '0');

  List<LavoroInCorso> get lavori {
    try {
      final j = jsonDecode(_a.leggi(_k) ?? '[]');
      return [for (final n in j as List) LavoroInCorso.daJson(n)].whereType<LavoroInCorso>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _salva(List<LavoroInCorso> l) => _a.scrivi(_k, jsonEncode([for (final x in l) x.toJson()]));

  bool _recente(LavoroInCorso l) => _adesso() - l.aggiornata <= giorniValidi * 86400000;

  /// I lavori da proporre in una chat nuova [chat]: quelli recenti, più freschi prima,
  /// escluso ciò che è stato visto in questa stessa chat.
  List<LavoroInCorso> daProporre(String chat) {
    if (!attivo) return const [];
    final l = lavori.where((x) => _recente(x) && x.chat != chat).toList()
      ..sort((a, b) => b.aggiornata.compareTo(a.aggiornata));
    return l.take(3).toList();
  }

  /// Elenco per la richiesta di aggiornamento a Mira (tutti i lavori, anche della stessa chat).
  List<Map<String, String>> get perAggiornamento =>
      [for (final l in lavori.where(_recente)) {'argomento': l.argomento, 'richiesta': l.richiesta, 'stato': l.stato, 'prossimo_passo': l.prossimoPasso}];

  static String _corto(Object? v, int n) {
    final s = (v is String ? v : '').replaceAll('\r', '').trim();
    return s.length > n ? s.substring(0, n).trimRight() : s;
  }

  static String _slug(String s) {
    final a = s.toLowerCase().replaceAll(RegExp(r'[^a-zà-ÿ0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return a.length > 40 ? a.substring(0, 40) : a;
  }

  /// Applica le azioni di Mira: «lavoro» crea o aggiorna, «lavoro_finito» toglie.
  /// Le altre azioni (del quaderno) vengono ignorate. Restituisce le richieste cambiate.
  Future<List<String>> applica(List<dynamic> azioni, String chat) async {
    final lista = lavori.where(_recente).toList();
    final prima = lavori.length;
    final cambiate = <String>[];
    for (final az in azioni.take(6)) {
      if (az is! Map) continue;
      final tipo = az['azione'];
      if (tipo != 'lavoro' && tipo != 'lavoro_finito') continue;
      final arg = _slug(_corto(az['argomento'], 60));
      if (arg.isEmpty) continue;
      final i = lista.indexWhere((n) => n.argomento == arg);
      if (tipo == 'lavoro_finito') {
        if (i >= 0) cambiate.add('${lista.removeAt(i).richiesta} (finito)');
        continue;
      }
      final vecchio = i >= 0 ? lista[i] : null;
      final richiesta = _corto(az['richiesta'], maxRichiesta).isNotEmpty ? _corto(az['richiesta'], maxRichiesta) : (vecchio?.richiesta ?? '');
      final stato = _corto(az['stato'], maxStato);
      final passo = _corto(az['prossimo_passo'], maxPasso);
      if (richiesta.isEmpty || (stato.isEmpty && passo.isEmpty)) continue;
      if ('$richiesta $stato $passo'.contains(_segreti)) continue;
      if (vecchio != null && vecchio.richiesta == richiesta && vecchio.stato == stato && vecchio.prossimoPasso == passo) continue;
      if (i >= 0) {
        lista.removeAt(i);
      } else if (lista.length >= maxLavori) {
        lista.sort((a, b) => a.aggiornata.compareTo(b.aggiornata));
        lista.removeAt(0);
      }
      lista.add(LavoroInCorso(arg, richiesta, stato, passo, _adesso(), chat));
      cambiate.add(richiesta);
    }
    if (cambiate.isNotEmpty || lista.length != prima) await _salva(lista);
    return cambiate;
  }

  Future<void> cancella(String argomento) async => _salva(lavori..removeWhere((n) => n.argomento == argomento));
  Future<void> cancellaTutto() => _salva(const []);

  /// Il blocco di dati per una chat nuova, o null se non c'è nulla da proporre.
  static List<Map<String, String>>? contesto(List<LavoroInCorso> l, {int Function()? adesso}) {
    if (l.isEmpty) return null;
    final ora = (adesso ?? () => DateTime.now().millisecondsSinceEpoch)();
    return [
      for (final x in l)
        {
          'richiesta': x.richiesta,
          if (x.stato.isNotEmpty) 'stato': x.stato,
          if (x.prossimoPasso.isNotEmpty) 'prossimo_passo': x.prossimoPasso,
          'giorni_fa': '${((ora - x.aggiornata) / 86400000).floor()}',
        }
    ];
  }
}
