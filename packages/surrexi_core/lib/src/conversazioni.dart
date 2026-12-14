import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'archivio.dart';
import 'archivio_fatti.dart';
import 'memoria_significato.dart';
import 'nota_contesto.dart';

String normalizzaPersonalitaChat(Object? valore) => switch (valore) {
  'allusive' => 'allusive',
  'surrexi2' => 'surrexi2',
  _ => 'surrexi',
};

String nomePersonalitaChat(String modo) => switch (modo) {
  'allusive' => 'Allusive',
  'surrexi2' => 'Mira',
  _ => 'Surrexi',
};

/// Una fonte web della risposta di Mira (6/12/2026): risultato di ricerca o
/// pagina di un link incollato. L'app la mostra come link sotto la risposta.
class FonteWeb {
  final String titolo;
  final String url;
  /// Il passo della pagina usato per la risposta (14/12/2026), dal testo già letto.
  final String? passo;
  /// Parole della domanda trovate nel passo, da mettere in evidenza.
  final List<String> parole;
  const FonteWeb(this.titolo, this.url, {this.passo, this.parole = const []});

  Map<String, dynamic> toJson() => {
        't': titolo,
        'u': url,
        if (passo != null) 'p': passo,
        if (parole.isNotEmpty) 'w': parole,
      };

  /// null se l'indirizzo non è un link http(s) valido.
  static FonteWeb? daJson(Object? j) {
    if (j is! Map) return null;
    final url = (j['u'] ?? j['url']);
    final titolo = (j['t'] ?? j['titolo']);
    if (url is! String) return null;
    final u = Uri.tryParse(url);
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || u.host.isEmpty) return null;
    final p = j['p'] ?? j['passo'];
    final w = j['w'] ?? j['parole'];
    final passo = p is String && p.trim().isNotEmpty ? (p.length > 700 ? p.substring(0, 700) : p.trim()) : null;
    return FonteWeb(titolo is String && titolo.trim().isNotEmpty ? titolo.trim() : u.host, url,
        passo: passo, parole: passo == null || w is! List ? const [] : w.whereType<String>().take(8).toList());
  }

  static List<FonteWeb> lista(Object? j) =>
      j is List ? j.map(daJson).whereType<FonteWeb>().take(6).toList() : const [];
}

/// Un messaggio salvato sul telefono (senza le foto, che pesano troppo:
/// resta solo il segno che c'erano).
class MessaggioSalvato {
  final bool io;
  final String testo;
  final String? domanda;
  final int? ms;
  /// Millisecondi fino alla prima parola visibile (misura dal tocco su Invia).
  final int? msPrima;
  final int foto;
  final String? documento;
  final List<FonteWeb> fonti;
  /// Ricordi usati da Mira per questa risposta (voci, note, chat passate).
  final List<String> ricordi;
  // Intervalli nel testo visibile che provengono dal profilo. In questo modo
  // spegnere o cancellare il profilo funziona anche per una chat già aperta.
  final List<int> partiPersonali;
  String get testoContesto {
    var risultato = testo;
    for (var i = partiPersonali.length - 2; i >= 0; i -= 2) {
      final da = partiPersonali[i], a = partiPersonali[i + 1];
      if (da >= 0 && da < a && a <= risultato.length) {
        risultato = risultato.replaceRange(da, a, '[dato personale]');
      }
    }
    return risultato;
  }
  const MessaggioSalvato(this.io, this.testo, {this.domanda, this.ms, this.msPrima, this.foto = 0, this.documento, this.partiPersonali = const [], this.fonti = const [], this.ricordi = const []});

  Map<String, dynamic> toJson() => {
        'io': io,
        if (partiPersonali.isNotEmpty) 'partiPersonali': partiPersonali,
        't': testo,
        if (domanda != null) 'd': domanda,
        if (ms != null) 'ms': ms,
        if (msPrima != null) 'mp': msPrima,
        if (foto > 0) 'f': foto,
        if (documento != null) 'doc': documento,
        if (fonti.isNotEmpty) 'fonti': fonti.map((f) => f.toJson()).toList(),
        if (ricordi.isNotEmpty) 'ru': ricordi,
      };

  static MessaggioSalvato daJson(Map j) => MessaggioSalvato(j['io'] == true, (j['t'] as String?) ?? '',
      partiPersonali: (j['partiPersonali'] as List?)?.whereType<int>().toList() ?? const [],
      domanda: j['d'] as String?, ms: (j['ms'] as num?)?.toInt(), msPrima: (j['mp'] as num?)?.toInt(), foto: (j['f'] as num?)?.toInt() ?? 0, documento: j['doc'] is String ? j['doc'] as String : null, fonti: FonteWeb.lista(j['fonti']), ricordi: (j['ru'] as List?)?.whereType<String>().toList() ?? const []);
}

/// Una conversazione: titolo (la prima domanda), date e messaggi.
class Conversazione {
  final String id;
  String titolo;
  final int creata;
  int aggiornata;
  final String personalita;
  bool archiviata;
  /// Fissata in cima all'elenco (6/12/2026).
  bool fissata;
  /// Cartella o etichetta scelta dall'utente ('' = nessuna).
  String cartella;
  NotaContesto nota = NotaContesto.vuota;
  final List<MessaggioSalvato> messaggi;
  Conversazione(this.id, this.titolo, this.creata, this.aggiornata, this.messaggi, {this.archiviata = false, this.personalita = 'surrexi', this.fissata = false, this.cartella = ''});

  Map<String, dynamic> toJson() => {
        'id': id,
        'personalita': personalita,
        'titolo': titolo,
        'creata': creata,
        'aggiornata': aggiornata,
        if (archiviata) 'archiviata': true,
        if (fissata) 'fissata': true,
        if (cartella.isNotEmpty) 'cartella': cartella,
        if (personalita == 'surrexi2' && nota.finoA > 0) 'notaContesto': nota.toJson(),
        'messaggi': messaggi.map((m) => m.toJson()).toList(),
      };

  static Conversazione daJson(Map j) => Conversazione(
        j['id'] as String,
        (j['titolo'] as String?) ?? 'Conversazione',
        (j['creata'] as num?)?.toInt() ?? 0,
        (j['aggiornata'] as num?)?.toInt() ?? 0,
        [for (final m in (j['messaggi'] as List? ?? const [])) MessaggioSalvato.daJson(m as Map)],
        personalita: normalizzaPersonalitaChat(j['personalita']),
        archiviata: j['archiviata'] == true,
        fissata: j['fissata'] == true,
        cartella: Conversazioni.nomeCartella(j['cartella']),
      )..nota = j['personalita'] == 'surrexi2'
          ? NotaContesto.daJson(j['notaContesto'], (j['messaggi'] as List?)?.length ?? 0)
          : NotaContesto.vuota;

  /// La conversazione come testo semplice (per esportarla o condividerla).
  String comeTesto() {
    final nome = nomePersonalitaChat(personalita);
    final b = StringBuffer('$titolo\n\n');
    for (final m in messaggi) {
      b.writeln(m.io ? 'Tu: ${m.testo}' : '$nome: ${m.testo}');
      b.writeln();
    }
    return b.toString().trim();
  }
}

/// Le conversazioni salvate sul telefono (2/12/2026): restano anche chiudendo
/// l'app, si riaprono dallo storico e si cercano per parola. Non lasciano mai
/// il telefono.
class Conversazioni {
  static const _kIndice = 'conv-indice';
  static const massimo = 60;
  final Archivio _a;
  final ArchivioFatti? fatti;
  /// Vettori per la memoria per significato di Mira (6/12/2026): si aggiornano
  /// dopo ogni salvataggio e spariscono con la chat.
  MemoriaSignificato? significato;
  Conversazioni(this._a, {this.fatti, this.significato});
  bool esisteAncora(String id) => !_eliminate.contains(id);

  List<String> get _ids {
    try {
      return (jsonDecode(_a.leggi(_kIndice) ?? '[]') as List).cast<String>();
    } catch (_) {
      return [];
    }
  }

  Future<void> _salvaIds(List<String> ids) => _a.scrivi(_kIndice, jsonEncode(ids));

  static String nuovoId() {
    final r = Random();
    return '${DateTime.now().millisecondsSinceEpoch}${r.nextInt(9999).toString().padLeft(4, '0')}';
  }

  Conversazione? leggi(String id) {
    final s = _a.leggi('conv-$id');
    if (s == null || s.isEmpty) return null;
    try {
      return Conversazione.daJson(jsonDecode(s) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Tutte le conversazioni: prima le fissate, poi dalla più recente. Con
  /// [cartella] solo quelle di quella cartella.
  List<Conversazione> elenco({bool archiviate = false, String? cartella}) {
    final out = <Conversazione>[];
    for (final id in _ids) {
      final c = leggi(id);
      if (c != null && c.archiviata == archiviate && (cartella == null || c.cartella == cartella)) out.add(c);
    }
    out.sort((a, b) => a.fissata != b.fissata ? (a.fissata ? -1 : 1) : b.aggiornata.compareTo(a.aggiornata));
    return out;
  }

  /// Le cartelle usate dalle conversazioni salvate, in ordine alfabetico.
  List<String> get cartelle {
    final s = <String>{};
    for (final id in _ids) {
      final c = leggi(id);
      if (c != null && c.cartella.isNotEmpty) s.add(c.cartella);
    }
    return s.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Nome di cartella pulito: una riga, al massimo 30 caratteri.
  static String nomeCartella(Object? v) {
    final s = (v is String ? v : '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 30 ? s.substring(0, 30).trim() : s;
  }

  // Serializza indice e record anche se un salvataggio e una cancellazione
  // si sovrappongono. Gli ID eliminati non sono mai riutilizzati dall'app.
  final _eliminate = <String>{};
  Future<void> _coda = Future.value();
  Future<void> _inOrdine(Future<void> Function() azione) {
    final lavoro = _coda.then((_) => azione());
    _coda = lavoro.catchError((Object _) {});
    return lavoro;
  }

  Future<void> salva(Conversazione c) => _inOrdine(() async {
    if (_eliminate.contains(c.id)) return;
    await _a.scrivi('conv-${c.id}', jsonEncode(c.toJson()));
    final ids = _ids;
    if (!ids.contains(c.id)) {
      ids.add(c.id);
      // Oltre il massimo si toglie la più vecchia; le fissate restano.
      while (ids.length > massimo) {
        final i = ids.indexWhere((id) => id != c.id && leggi(id)?.fissata != true);
        if (i < 0) break;
        final via = ids.removeAt(i);
        _eliminate.add(via);
        fatti?.elimina(via);
        _eliminaVettori(via);
        await _a.scrivi('conv-$via', '');
      }
      await _salvaIds(ids);
    }
    final sig = significato;
    if (sig != null && c.personalita == 'surrexi2') unawaited(sig.indicizza(c).catchError((Object _) {}));
  });

  void _eliminaVettori(String id) {
    try {
      significato?.eliminaChat(id);
    } catch (_) {}
  }

  Future<void> elimina(String id) {
    _eliminate.add(id);
    return _inOrdine(() async {
      fatti?.elimina(id);
      _eliminaVettori(id);
      await _a.scrivi('conv-$id', '');
      await _salvaIds(_ids..remove(id));
    });
  }

  Future<void> eliminaTutte() => _inOrdine(() async {
    _eliminate.addAll(_ids);
    for (final id in _ids) {
      fatti?.elimina(id);
      _eliminaVettori(id);
      await _a.scrivi('conv-$id', '');
    }
    await _salvaIds([]);
  });

  /// Conversazioni che contengono [parola] nel titolo o nei messaggi.
  List<Conversazione> cerca(String parola) {
    final q = parola.trim().toLowerCase();
    if (q.isEmpty) return elenco();
    return [
      for (final c in [...elenco(), ...elenco(archiviate: true)])
        if (c.titolo.toLowerCase().contains(q) || c.messaggi.any((m) => m.testo.toLowerCase().contains(q))) c
    ];
  }

  /// Quanto occupano (caratteri) le conversazioni salvate: per la pagina dei dati.
  int get dimensione => _ids.fold(0, (n, id) => n + (_a.leggi('conv-$id')?.length ?? 0));
  int get numero => _ids.length;
}
