import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'archivio.dart';
import 'server.dart';

/// Coda dei feedback: si salvano in un file sul telefono e partono verso il server
/// quando c'è rete. Surrexi li ritira quando viene accesa sul pod.
class CodaFeedback {
  static const _kDisp = 'surrexi-dispositivo';
  final File file;
  final Archivio _archivio;
  final Server _server;
  bool _invio = false;
  bool _ripeti = false;

  CodaFeedback(Directory cartella, this._archivio, this._server) : file = File('${cartella.path}/feedback_coda.jsonl');

  String get dispositivo {
    var d = _archivio.leggi(_kDisp);
    if (d == null) {
      final r = Random.secure();
      d = 'tel-${List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join()}';
      _archivio.scrivi(_kDisp, d);
    }
    return d;
  }

  /// Aggiunge un evento alla coda (es. {'tipo': 'correzione', 'domanda': …}).
  /// Se chi scrive si è registrato (vedi schermate/account.dart), l'evento
  /// porta anche il suo nome: serve alla "scheda del singolo utente" nel
  /// pannello admin. Resta anonimo come prima se non si è registrati.
  Future<void> aggiungi(Map<String, dynamic> evento) async {
    try {
      await file.parent.create(recursive: true);
      final utente = _archivio.leggi('surrexi-nome-utente') ?? '';
      final e = {
        ...evento,
        'dispositivo': dispositivo,
        'quando': DateTime.now().toIso8601String(),
        if (utente.isNotEmpty) 'utente': utente,
      };
      await file.writeAsString('${jsonEncode(e)}\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  /// Quanti eventi aspettano di partire.
  Future<int> inAttesa() async {
    try {
      if (!await file.exists()) return 0;
      return (await file.readAsLines()).where((l) => l.trim().isNotEmpty).length;
    } catch (_) {
      return 0;
    }
  }

  /// Manda al server gli eventi in coda. Restituisce quanti ne sono partiti.
  /// Se arriva una nuova richiesta mentre un invio è in corso, alla fine del
  /// giro ne parte un altro: gli eventi aggiunti nel frattempo non si perdono.
  Future<int> invia() async {
    if (_invio) {
      _ripeti = true;
      return 0;
    }
    _invio = true;
    var totale = 0;
    try {
      do {
        _ripeti = false;
        totale += await _giro();
      } while (_ripeti);
      return totale;
    } catch (_) {
      return totale;
    } finally {
      _invio = false;
    }
  }

  Future<int> _giro() async {
    if (!await file.exists()) return 0;
    final righe = (await file.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
    var inviati = 0;
    while (inviati < righe.length) {
      final lotto = righe.skip(inviati).take(200).map((l) => jsonDecode(l)).toList();
      final r = await _server.post('/api/fb/eventi', lotto);
      if (r.statusCode != 200) break;
      inviati += lotto.length;
    }
    if (inviati > 0) {
      // si rilegge il file: toglie solo gli eventi partiti, tiene quelli arrivati nel frattempo
      final ora = (await file.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
      final resto = ora.skip(inviati).join('\n');
      await file.writeAsString(resto.isEmpty ? '' : '$resto\n', flush: true);
    }
    return inviati;
  }
}
