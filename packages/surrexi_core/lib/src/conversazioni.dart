import 'dart:convert';
import 'dart:math';
import 'archivio.dart';

/// Un messaggio salvato sul telefono (senza le foto, che pesano troppo:
/// resta solo il segno che c'erano).
class MessaggioSalvato {
  final bool io;
  final String testo;
  final String? domanda;
  final int? ms;
  final int foto;
  const MessaggioSalvato(this.io, this.testo, {this.domanda, this.ms, this.foto = 0});

  Map<String, dynamic> toJson() => {
        'io': io,
        't': testo,
        if (domanda != null) 'd': domanda,
        if (ms != null) 'ms': ms,
        if (foto > 0) 'f': foto,
      };

  static MessaggioSalvato daJson(Map j) => MessaggioSalvato(j['io'] == true, (j['t'] as String?) ?? '',
      domanda: j['d'] as String?, ms: (j['ms'] as num?)?.toInt(), foto: (j['f'] as num?)?.toInt() ?? 0);
}

/// Una conversazione: titolo (la prima domanda), date e messaggi.
class Conversazione {
  final String id;
  String titolo;
  final int creata;
  int aggiornata;
  bool archiviata;
  final List<MessaggioSalvato> messaggi;
  Conversazione(this.id, this.titolo, this.creata, this.aggiornata, this.messaggi, {this.archiviata = false});

  Map<String, dynamic> toJson() => {
        'id': id,
        'titolo': titolo,
        'creata': creata,
        'aggiornata': aggiornata,
        if (archiviata) 'archiviata': true,
        'messaggi': messaggi.map((m) => m.toJson()).toList(),
      };

  static Conversazione daJson(Map j) => Conversazione(
        j['id'] as String,
        (j['titolo'] as String?) ?? 'Conversazione',
        (j['creata'] as num?)?.toInt() ?? 0,
        (j['aggiornata'] as num?)?.toInt() ?? 0,
        [for (final m in (j['messaggi'] as List? ?? const [])) MessaggioSalvato.daJson(m as Map)],
        archiviata: j['archiviata'] == true,
      );

  /// La conversazione come testo semplice (per esportarla o condividerla).
  String comeTesto() {
    final b = StringBuffer('$titolo\n\n');
    for (final m in messaggi) {
      b.writeln(m.io ? 'Tu: ${m.testo}' : 'Surrexi: ${m.testo}');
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
  Conversazioni(this._a);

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

  /// Tutte le conversazioni, dalla più recente.
  List<Conversazione> elenco({bool archiviate = false}) {
    final out = <Conversazione>[];
    for (final id in _ids) {
      final c = leggi(id);
      if (c != null && c.archiviata == archiviate) out.add(c);
    }
    out.sort((a, b) => b.aggiornata.compareTo(a.aggiornata));
    return out;
  }

  Future<void> salva(Conversazione c) async {
    await _a.scrivi('conv-${c.id}', jsonEncode(c.toJson()));
    final ids = _ids;
    if (!ids.contains(c.id)) {
      ids.add(c.id);
      // Oltre il massimo si toglie la più vecchia (non archiviata prima).
      while (ids.length > massimo) {
        final via = ids.removeAt(0);
        await _a.scrivi('conv-$via', '');
      }
      await _salvaIds(ids);
    }
  }

  Future<void> elimina(String id) async {
    await _a.scrivi('conv-$id', '');
    await _salvaIds(_ids..remove(id));
  }

  Future<void> eliminaTutte() async {
    for (final id in _ids) {
      await _a.scrivi('conv-$id', '');
    }
    await _salvaIds([]);
  }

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
