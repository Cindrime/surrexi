import 'dart:convert';
import 'package:http/http.dart' as http;

/// Parla con il server di AFFINITY su Cloudflare (oggi solo i contenuti scaricabili).
class Server {
  // 1/12/2026: server proprio di Surrexi (Worker «surrexi»), che inoltra al gioco ciò che vive ancora là.
  static const baseDefault = 'https://surrexi.giveme1m.it';

  final String base;
  final http.Client _http;

  Server({this.base = baseDefault, http.Client? client}) : _http = client ?? http.Client();

  Uri uri(String percorso) => Uri.parse('$base$percorso');

  /// Scarica un indirizzo del server.
  Future<http.Response> get(String percorso,
          {Duration attesa = const Duration(seconds: 30), Map<String, String> intestazioni = const {}}) =>
      _http.get(uri(percorso), headers: intestazioni).timeout(attesa);

  /// Manda dati JSON al server.
  Future<http.Response> post(String percorso, Object dati,
          {Duration attesa = const Duration(seconds: 30), Map<String, String> intestazioni = const {}}) =>
      _http
          .post(uri(percorso), headers: {'content-type': 'application/json', ...intestazioni}, body: jsonEncode(dati))
          .timeout(attesa);
}
