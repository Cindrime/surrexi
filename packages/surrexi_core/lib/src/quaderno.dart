import 'dart:convert';

import 'archivio.dart';

/// Una nota del quaderno di Mira: un argomento, una riga per l'indice e il testo.
class NotaQuaderno {
  final String argomento;
  final String titolo;
  final String descrizione;
  final String testo;
  final int aggiornata;
  const NotaQuaderno(this.argomento, this.titolo, this.descrizione, this.testo, this.aggiornata);

  Map<String, Object> toJson() =>
      {'argomento': argomento, 'titolo': titolo, 'descrizione': descrizione, 'testo': testo, 'aggiornata': aggiornata};

  static NotaQuaderno? daJson(Object? j) {
    if (j is! Map) return null;
    final a = j['argomento'], t = j['titolo'], d = j['descrizione'], x = j['testo'];
    if (a is! String || t is! String || d is! String || x is! String) return null;
    return NotaQuaderno(a, t, d, x, (j['aggiornata'] as num?)?.toInt() ?? 0);
  }

  /// Il testo con cui si calcola il vettore per la memoria per significato.
  String get perSignificato => '$titolo. $descrizione\n$testo';
}

/// Il quaderno di Mira (6/12/2026): note scritte da Mira stessa, una per argomento,
/// con un indice che legge all'inizio di ogni chat. Dopo ogni scambio Mira decide
/// se aggiungere, correggere o cancellare una nota; l'utente vede e modifica tutto
/// dalla pagina Memoria personale. Resta solo su questo telefono, come la memoria
/// personale: la memoria personale tiene i fatti brevi sull'utente, il quaderno
/// i progetti, le decisioni e il filo dei lavori in corso.
class Quaderno {
  static const _k = 'mira-quaderno', _kAttivo = 'mira-quaderno-attivo';
  static const maxNote = 30, maxTesto = 1200, maxTitolo = 60, maxDescrizione = 140;
  static const maxNoteAperte = 2;
  // Mai nel quaderno: credenziali, dati di pagamento, codici lunghi (come nella memoria personale).
  static final _segreti = RegExp(
      r"\b(password|passcode|pin|token|iban|carta di credito|cvv|otp|chiave api|codice fiscale|credenzial\w*)\b|\d{9,}",
      caseSensitive: false);

  final Archivio _a;
  Quaderno(this._a);

  bool get attivo => _a.leggi(_kAttivo) != '0';
  Future<void> impostaAttivo(bool v) => _a.scrivi(_kAttivo, v ? '1' : '0');

  List<NotaQuaderno> get note {
    try {
      final j = jsonDecode(_a.leggi(_k) ?? '[]');
      return [for (final n in j as List) NotaQuaderno.daJson(n)].whereType<NotaQuaderno>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _salva(List<NotaQuaderno> n) => _a.scrivi(_k, jsonEncode([for (final x in n) x.toJson()]));

  /// L'indice che Mira legge all'inizio di ogni chat: una riga per nota.
  List<String> get indice => [for (final n in note) '${n.argomento} — ${n.titolo}: ${n.descrizione}'];

  static String argomentoDa(String s) {
    final a = s.toLowerCase().replaceAll(RegExp(r'[^a-zà-ÿ0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return a.length > 40 ? a.substring(0, 40) : a;
  }

  static String _corto(Object? v, int n) {
    final s = (v is String ? v : '').replaceAll('\r', '').trim();
    return s.length > n ? s.substring(0, n).trimRight() : s;
  }

  /// Applica le azioni proposte da Mira, controllandole una per una.
  /// Restituisce i titoli delle note cambiate (per l'avviso in chat).
  Future<List<String>> applica(List<dynamic> azioni) async {
    final lista = note;
    final cambiate = <String>[];
    final ora = DateTime.now().millisecondsSinceEpoch;
    for (final az in azioni.take(4)) {
      if (az is! Map) continue;
      final tipo = az['azione'];
      final arg = argomentoDa(_corto(az['argomento'], 60));
      if (arg.isEmpty) continue;
      final i = lista.indexWhere((n) => n.argomento == arg);
      if (tipo == 'cancella') {
        if (i >= 0) cambiate.add('${lista.removeAt(i).titolo} (cancellata)');
        continue;
      }
      if (tipo != 'scrivi' && tipo != 'aggiungi') continue;
      final prima = i >= 0 ? lista[i] : null;
      var testo = _corto(az['testo'], maxTesto);
      if (tipo == 'aggiungi' && prima != null) testo = _corto('${prima.testo}\n$testo', maxTesto);
      if (testo.isEmpty || _segreti.hasMatch(testo)) continue;
      final titolo = _corto(az['titolo'], maxTitolo).isNotEmpty ? _corto(az['titolo'], maxTitolo) : (prima?.titolo ?? arg);
      final descr = _corto(az['descrizione'], maxDescrizione).isNotEmpty
          ? _corto(az['descrizione'], maxDescrizione)
          : (prima?.descrizione ?? '');
      if (prima != null && prima.testo == testo && prima.titolo == titolo && prima.descrizione == descr) continue;
      final nuova = NotaQuaderno(arg, titolo, descr, testo, ora);
      if (i >= 0) {
        lista.removeAt(i);
      } else if (lista.length >= maxNote) {
        lista.sort((a, b) => a.aggiornata.compareTo(b.aggiornata));
        lista.removeAt(0); // si toglie la nota più vecchia
      }
      lista.add(nuova);
      cambiate.add(titolo);
    }
    if (cambiate.isNotEmpty) await _salva(lista);
    return cambiate;
  }

  Future<void> modifica(String argomento, String testo) async {
    final lista = note;
    final i = lista.indexWhere((n) => n.argomento == argomento);
    final t = _corto(testo, maxTesto);
    if (i < 0 || t.isEmpty) return;
    final p = lista[i];
    lista[i] = NotaQuaderno(p.argomento, p.titolo, p.descrizione, t, DateTime.now().millisecondsSinceEpoch);
    await _salva(lista);
  }

  Future<void> cancella(String argomento) async => _salva(note..removeWhere((n) => n.argomento == argomento));
  Future<void> cancellaTutto() => _salva(const []);

  /// Note da aprire senza la memoria per significato: parole in comune con titolo e descrizione.
  List<NotaQuaderno> pertinentiPerParole(String domanda, Set<String> Function(String) parole) {
    final q = parole(domanda);
    if (q.isEmpty) return [];
    final punti = <NotaQuaderno, int>{
      for (final n in note) n: parole('${n.titolo} ${n.descrizione}').intersection(q).length
    }..removeWhere((_, p) => p == 0);
    final ordinate = punti.keys.toList()..sort((a, b) => punti[b]!.compareTo(punti[a]!));
    return ordinate.take(maxNoteAperte).toList();
  }

  /// Il blocco di dati che parte con la domanda: indice completo e note aperte.
  /// [lavori]: lavori rimasti a metà da riproporre in una chat nuova (vedi lavori_in_corso.dart).
  static Map<String, Object>? contesto(List<String> indice, List<NotaQuaderno> aperte,
          {List<Map<String, String>>? lavori}) =>
      indice.isEmpty && (lavori == null || lavori.isEmpty)
          ? null
          : {
              if (indice.isNotEmpty) 'indice': indice,
              if (aperte.isNotEmpty) 'note_aperte': {for (final n in aperte) n.argomento: n.testo},
              if (lavori != null && lavori.isNotEmpty) 'lavori_in_corso': lavori,
            };
}
