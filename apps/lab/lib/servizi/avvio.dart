import 'dart:io';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Archivio sul telefono (SharedPreferences), con le stesse chiavi di prima.
class ArchivioTelefono implements Archivio {
  final SharedPreferences _p;
  ArchivioTelefono(this._p);

  @override
  String? leggi(String chiave) => _p.getString(chiave);

  @override
  int? leggiInt(String chiave) => _p.getInt(chiave);

  @override
  Future<void> scrivi(String chiave, String valore) => _p.setString(chiave, valore);

  @override
  Future<void> scriviInt(String chiave, int valore) => _p.setInt(chiave, valore);
}

/// Collega Surrexi al telefono: archivio e cartella dei contenuti scaricati.
Future<Surrexi> avviaSurrexi() async {
  final p = await SharedPreferences.getInstance();
  final base = await getApplicationSupportDirectory();
  return Surrexi.avvia(
    archivio: ArchivioTelefono(p),
    cartella: Directory('${base.path}/contenuti'),
  );
}
