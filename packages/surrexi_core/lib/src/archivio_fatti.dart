import 'dart:io';
import 'package:sqlite3/sqlite3.dart';

/// Archivio delle citazioni delle singole chat di Mira. L'indice e i dati
/// condividono la stessa quota. SQLite riusa anche le pagine liberate.
class ArchivioFatti {
  static const quotaTelefono = 2000000000;
  final File file;
  final int quota;
  Database? _aperto;
  ArchivioFatti(this.file, {this.quota = quotaTelefono});

  Database get _db {
    final esistente = _aperto;
    if (esistente != null) return esistente;
    file.parent.createSync(recursive: true);
    final db = sqlite3.open(file.path);
    try {
      final pagina = db.select('PRAGMA page_size').single.values.first as int;
      db.execute('PRAGMA max_page_count = ${quota ~/ pagina}');
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('''
        CREATE TABLE IF NOT EXISTS chat(id TEXT PRIMARY KEY, cursore INTEGER NOT NULL, valutato INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS fatti(
          id INTEGER PRIMARY KEY, chat TEXT NOT NULL REFERENCES chat(id) ON DELETE CASCADE,
          chiave TEXT NOT NULL, testo TEXT NOT NULL, corretto INTEGER NOT NULL,
          uso INTEGER NOT NULL, UNIQUE(chat,chiave));
        CREATE INDEX IF NOT EXISTS recenti ON fatti(chat,uso DESC);
        CREATE INDEX IF NOT EXISTS scarto ON fatti(uso,corretto,id);
        CREATE TABLE IF NOT EXISTS parole(
          chat TEXT NOT NULL, parola TEXT NOT NULL,
          fatto INTEGER NOT NULL REFERENCES fatti(id) ON DELETE CASCADE,
          PRIMARY KEY(chat,parola,fatto)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS per_fatto ON parole(fatto);
        CREATE TABLE IF NOT EXISTS documenti(
          chat TEXT PRIMARY KEY REFERENCES chat(id) ON DELETE CASCADE,
          nome TEXT NOT NULL, testo TEXT NOT NULL, troncato INTEGER NOT NULL);
      ''');
      return _aperto = db;
    } catch (_) {
      db.dispose();
      rethrow;
    }
  }

  int? cursore(String chat) => _db.select(
          'SELECT cursore FROM chat WHERE id=?', [chat]).firstOrNull?['cursore']
      as int?;

  void aggiorna(String chat, int fine, void Function() applica) {
    final db = _db;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('INSERT OR IGNORE INTO chat(id,cursore) VALUES (?,0)', [chat]);
      applica();
      db.execute('UPDATE chat SET cursore=? WHERE id=?', [fine, chat]);
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
  }

  void rimuovi(String chat, String chiave) => _db
      .execute('DELETE FROM fatti WHERE chat=? AND chiave=?', [chat, chiave]);

  void salva(String chat, String chiave, String testo, bool corretto,
      Set<String> parole) {
    final db = _db;
    final prima = db.select(
        'SELECT id,testo,corretto FROM fatti WHERE chat=? AND chiave=?',
        [chat, chiave]).firstOrNull;
    if (prima != null && prima['testo'] == testo) return;
    _liberaSpazio();
    final ora = DateTime.now().microsecondsSinceEpoch;
    final int id;
    if (prima == null) {
      db.execute(
          'INSERT INTO fatti(chat,chiave,testo,corretto,uso) VALUES (?,?,?,?,?)',
          [chat, chiave, testo, corretto ? 1 : 0, ora]);
      id = db.lastInsertRowId;
    } else {
      id = prima['id'] as int;
      db.execute('UPDATE fatti SET testo=?,corretto=1,uso=? WHERE id=?',
          [testo, ora, id]);
      db.execute('DELETE FROM parole WHERE fatto=?', [id]);
    }
    for (final parola in parole) {
      db.execute('INSERT INTO parole VALUES (?,?,?)', [chat, parola, id]);
    }
  }

  void _liberaSpazio() {
    final db = _db;
    int valore(String nome) =>
        db.select('PRAGMA $nome').single.values.first as int;
    final pagine = valore('max_page_count');
    final usate = valore('page_count') - valore('freelist_count');
    // Lascia spazio per la prossima citazione e per gli aggiornamenti degli indici.
    if (pagine - usate > 16) return;
    db.execute(
        'DELETE FROM fatti WHERE id IN (SELECT id FROM fatti ORDER BY uso,corretto,id LIMIT 128)');
  }

  List<Row> cerca(String chat, Set<String> termini) {
    final db = _db;
    final trovati = <int, Row>{};
    final terminiUtili = termini.take(16).toList();
    if (terminiUtili.isNotEmpty) {
      final parametri = List.filled(terminiUtili.length, '?').join(',');
      final righe = db.select('''
        SELECT f.*,count(*) AS punti FROM parole p JOIN fatti f ON f.id=p.fatto
        WHERE p.chat=? AND p.parola IN ($parametri) GROUP BY f.id
        ORDER BY punti DESC,f.corretto DESC,f.uso DESC LIMIT 48
      ''', [chat, ...terminiUtili]);
      for (final r in righe) {
        trovati[r['id'] as int] = r;
      }
    }
    for (final r in db.select(
        'SELECT * FROM fatti WHERE chat=? ORDER BY uso DESC LIMIT 48',
        [chat])) {
      trovati.putIfAbsent(r['id'] as int, () => r);
    }
    return trovati.values.toList()
      ..sort((a, b) => (a['uso'] as int).compareTo(b['uso'] as int));
  }

  void segnaRichiamo(String chat, Iterable<String> chiavi) {
    final ora = DateTime.now().microsecondsSinceEpoch;
    for (final k in chiavi) {
      _db.execute('UPDATE fatti SET uso=? WHERE chat=? AND chiave=? AND uso<?',
          [ora, chat, k, ora - Duration.microsecondsPerMinute]);
    }
  }

  int? valutato(String chat) => _db.select(
      'SELECT valutato FROM chat WHERE id=?',
      [chat]).firstOrNull?['valutato'] as int?;

  void completaValutazione(
      String chat, int da, int fino, void Function() applica) {
    final db = _db;
    db.execute('BEGIN IMMEDIATE');
    try {
      if (valutato(chat) == da) {
        applica();
        db.execute('UPDATE chat SET valutato=? WHERE id=?', [fino, chat]);
      }
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// La chat riparte da un punto precedente (modifica o rigenera): le
  /// citazioni estratte dai messaggi tolti non valgono più. Il registro della
  /// chat le ricostruisce dai messaggi rimasti. Il documento allegato resta.
  void azzera(String chat) {
    final db = _db;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM fatti WHERE chat=?', [chat]);
      db.execute('UPDATE chat SET cursore=0, valutato=0 WHERE id=?', [chat]);
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Documento lungo allegato alla chat (vedi DocumentoLungo).
  void salvaDocumento(String chat, String nome, String testo, bool troncato) {
    final db = _db;
    db.execute('INSERT OR IGNORE INTO chat(id,cursore) VALUES (?,0)', [chat]);
    db.execute('INSERT OR REPLACE INTO documenti(chat,nome,testo,troncato) VALUES (?,?,?,?)',
        [chat, nome, testo, troncato ? 1 : 0]);
  }

  ({String nome, String testo, bool troncato})? documento(String chat) {
    if (_aperto == null && !file.existsSync()) return null;
    final r = _db.select('SELECT nome,testo,troncato FROM documenti WHERE chat=?', [chat]).firstOrNull;
    if (r == null) return null;
    return (nome: r['nome'] as String, testo: r['testo'] as String, troncato: r['troncato'] == 1);
  }

  void togliDocumento(String chat) {
    if (_aperto != null || file.existsSync()) {
      _db.execute('DELETE FROM documenti WHERE chat=?', [chat]);
    }
  }

  void elimina(String chat) {
    if (_aperto != null || file.existsSync()) {
      _db.execute('DELETE FROM chat WHERE id=?', [chat]);
    }
  }

  void chiudi() {
    _aperto?.dispose();
    _aperto = null;
  }
}
