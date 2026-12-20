// Scarica i pezzi del modello da Hugging Face, riprendendo da dove si era fermato.
import 'dart:async';
import 'dart:io';

import 'package:mira_locale/mira_locale.dart';
import 'package:path_provider/path_provider.dart';

import 'versioni.dart';

Future<Directory> cartellaVersione(VersioneMira v) async {
  final doc = await getApplicationDocumentsDirectory();
  final d = Directory('${doc.path}/Mira/${v.id}');
  await d.create(recursive: true);
  return d;
}

/// I file copiati dal PC (app Dispositivi Apple) arrivano nella cartella principale dell'app:
/// quelli completi si spostano da soli nella cartella giusta (stesso disco, è istantaneo).
Future<void> sistemaFileCopiati() async {
  final doc = await getApplicationDocumentsDirectory();
  // cerca in tutti i Documenti (anche sottocartelle), per nome e dimensione esatta
  final perNome = <String, (VersioneMira, FileModello)>{};
  for (final v in versioni) {
    for (final f in v.file) {
      perNome[f.nome.toLowerCase()] = (v, f);
    }
  }
  await for (final e in Directory(doc.path).list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final nome = e.uri.pathSegments.last.toLowerCase();
    final trovato = perNome[nome];
    if (trovato == null) continue;
    final (v, f) = trovato;
    final d = await cartellaVersione(v);
    final dentro = File('${d.path}/${f.nome}');
    if (e.path == dentro.path) continue;
    if (await e.length() != f.byte) continue;
    if (await dentro.exists()) await dentro.delete();
    await e.rename(dentro.path);
    MiraLocale.escludiDalBackup(dentro.path);
  }
}

/// Byte già presenti per ogni versione (i file copiati dal PC contano come scaricati).
Future<int> byteScaricati(VersioneMira v) async {
  final d = await cartellaVersione(v);
  var tot = 0;
  for (final f in v.file) {
    final file = File('${d.path}/${f.nome}');
    if (await file.exists()) tot += (await file.length()).clamp(0, f.byte);
  }
  return tot;
}

Future<bool> completa(VersioneMira v) async => await byteScaricati(v) == v.byteTotali;

Future<String> primoPezzo(VersioneMira v) async => '${(await cartellaVersione(v)).path}/${v.file.first.nome}';

class Scaricamento {
  Scaricamento(this.versione);
  final VersioneMira versione;

  final _avanzamento = StreamController<int>.broadcast();
  Stream<int> get avanzamento => _avanzamento.stream;
  bool _fermato = false;
  HttpClient? _client;

  void ferma() {
    _fermato = true;
    _client?.close(force: true);
  }

  /// Scarica tutto. Riprova da solo se la rete cade. Lancia un errore solo dopo molti tentativi.
  Future<void> avvia() async {
    _fermato = false;
    MiraLocale.schermoAcceso(true);
    try {
      final d = await cartellaVersione(versione);
      var giaFatti = 0;
      for (final f in versione.file) {
        final file = File('${d.path}/${f.nome}');
        var tentativi = 0;
        while (true) {
          if (_fermato) return;
          final ora = await file.exists() ? await file.length() : 0;
          if (ora > f.byte) await file.delete();
          if (ora == f.byte) break;
          try {
            await _scaricaPezzo(f, file, ora, giaFatti);
            tentativi = 0;
          } catch (e) {
            if (_fermato) return;
            tentativi++;
            if (tentativi > 40) rethrow;
            await Future<void>.delayed(Duration(seconds: tentativi < 6 ? 2 * tentativi : 15));
          }
        }
        MiraLocale.escludiDalBackup(file.path);
        giaFatti += f.byte;
        _avanzamento.add(giaFatti);
      }
    } finally {
      MiraLocale.schermoAcceso(false);
    }
  }

  Future<void> _scaricaPezzo(FileModello f, File file, int da, int prima) async {
    final client = _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = const Duration(seconds: 30);
    try {
      // Hugging Face rimanda a un altro indirizzo: lo si segue a mano per non perdere l'intestazione Range
      var uri = Uri.parse(f.indirizzo);
      HttpClientResponse r;
      var salti = 0;
      while (true) {
        final req = await client.getUrl(uri);
        req.followRedirects = false;
        if (da > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$da-');
        r = await req.close();
        if (r.isRedirect || (r.statusCode >= 300 && r.statusCode < 400)) {
          final loc = r.headers.value(HttpHeaders.locationHeader);
          await r.drain<void>();
          if (loc == null || ++salti > 6) throw HttpException('Rimando senza indirizzo');
          uri = uri.resolve(loc);
          continue;
        }
        break;
      }
      if (da > 0 && r.statusCode == 200) {
        // il server ha ignorato la ripresa: si riparte da zero per non rovinare il file
        await r.drain<void>();
        await file.writeAsBytes(const [], flush: true);
        throw HttpException('Ripresa non accettata, ricomincio il pezzo');
      }
      if (r.statusCode != 200 && r.statusCode != 206) {
        await r.drain<void>();
        throw HttpException('Risposta ${r.statusCode}');
      }
      final out = await file.open(mode: FileMode.append);
      var scritti = da;
      var ultimo = DateTime.now();
      try {
        await for (final pezzo in r.timeout(const Duration(seconds: 60))) {
          if (_fermato) break;
          await out.writeFrom(pezzo);
          scritti += pezzo.length;
          final ora = DateTime.now();
          if (ora.difference(ultimo).inMilliseconds > 400) {
            ultimo = ora;
            _avanzamento.add(prima + scritti);
          }
        }
      } finally {
        await out.close();
      }
      if (_fermato) return;
      if (scritti != f.byte) throw HttpException('Pezzo incompleto ($scritti di ${f.byte})');
    } finally {
      client.close(force: true);
      _client = null;
    }
  }
}
