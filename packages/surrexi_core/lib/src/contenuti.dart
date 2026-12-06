import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'archivio.dart';
import 'server.dart';

/// Tiene aggiornati i file di Surrexi (rete, modelli, dati) scaricandoli dal server
/// e sostituendo quelli vecchi. Se la rete manca o un file è rovinato, resta il precedente.
class Contenuti {
  /// Cartella dove stanno i file (l'app la sceglie, di solito ".../contenuti").
  final Directory cartella;
  final Archivio _archivio;
  final Server _server;

  Contenuti(this.cartella, this._archivio, this._server);

  /// Controlla il server e scarica i file nuovi. Restituisce quanti ne ha sostituiti.
  Future<int> aggiorna() async {
    try {
      await cartella.create(recursive: true);
      final r = await _server.get('/contenuti/manifest.json', attesa: const Duration(seconds: 20));
      if (r.statusCode != 200) return 0;
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      var sostituiti = 0;
      for (final f in (m['file'] as List).cast<Map<String, dynamic>>()) {
        final nome = f['nome'] as String;
        final hash = f['sha256'] as String;
        if (nome.contains('/') || nome.contains('..')) continue;
        final dest = File('${cartella.path}/$nome');
        if (_archivio.leggi('h:$nome') == hash && await dest.exists()) continue;
        final x = await _server.get('/contenuti/$nome', attesa: const Duration(seconds: 120));
        if (x.statusCode != 200) continue;
        if (sha256.convert(x.bodyBytes).toString() != hash) continue;
        final tmp = File('${dest.path}.tmp');
        await tmp.writeAsBytes(x.bodyBytes, flush: true);
        await tmp.rename(dest.path);
        await _archivio.scrivi('h:$nome', hash);
        sostituiti++;
      }
      return sostituiti;
    } catch (_) {
      return 0;
    }
  }

  /// Restituisce un file scaricato, se c'è.
  Future<File?> file(String nome) async {
    final f = File('${cartella.path}/$nome');
    return await f.exists() ? f : null;
  }
}
