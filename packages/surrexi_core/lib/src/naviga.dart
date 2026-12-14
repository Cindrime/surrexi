import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// Una pagina trovata (e, se [aperta], letta per intero) durante una ricerca.
class PaginaWeb {
  final String titolo;
  final String url;
  final String testo;
  final bool aperta;
  /// Link trovati nel contenuto della pagina (solo per le pagine aperte): Mira li può seguire.
  final List<LinkWeb> link;
  const PaginaWeb(this.titolo, this.url, this.testo, {this.aperta = false, this.link = const []});

  Map<String, dynamic> toJson() => {'titolo': titolo, 'url': url, 'testo': testo, 'aperta': aperta};
}

/// Un link dentro una pagina letta: testo visibile e indirizzo assoluto.
class LinkWeb {
  final String testo;
  final String url;
  const LinkWeb(this.testo, this.url);
}

/// Mira naviga con la connessione del telefono (14/12/2026).
///
/// Dal pod e dal server i motori di ricerca rispondono con la verifica anti-robot
/// (misurato il 14/12: DuckDuckGo 202, Bing vuoto, Google pagina JavaScript), dal
/// telefono no. Qui il telefono cerca, apre le prime pagine e ne tiene solo il
/// testo: niente cookie, niente accessi, solo indirizzi pubblici http(s).
class NavigatoreWeb {
  NavigatoreWeb([http.Client? client]) : _http = client ?? http.Client();
  final http.Client _http;

  static const _ua = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1';
  static const maxByte = 1536 * 1024;

  /// Risolve i nomi: si può sostituire nelle prove.
  Future<List<InternetAddress>> Function(String host) risolvi = InternetAddress.lookup;

  /// Cerca, apre fino a [daAprire] pagine in parallelo e restituisce prima quelle
  /// lette e poi gli estratti delle altre (al massimo 6).
  Future<List<PaginaWeb>> naviga(String query, {int daAprire = 4, void Function(String stato)? stato}) async {
    final risultati = await cerca(query);
    if (risultati.isEmpty) return const [];
    final scelti = <PaginaWeb>[];
    final host = <String>{};
    for (final r in risultati) {
      final h = Uri.parse(r.url).host;
      if (host.add(h)) scelti.add(r);
      if (scelti.length >= daAprire) break;
    }
    stato?.call('Mira legge ${scelti.length} ${scelti.length == 1 ? 'pagina' : 'pagine'}…');
    final lette = await Future.wait(scelti.map((r) async {
      try {
        final p = await apri(r.url).timeout(const Duration(seconds: 10));
        return PaginaWeb(p.titolo.isNotEmpty ? p.titolo : r.titolo, r.url, p.testo, aperta: true);
      } catch (_) {
        return r;
      }
    }));
    final usati = {for (final p in lette) p.url};
    return [
      ...lette.where((p) => p.aperta),
      ...lette.where((p) => !p.aperta && p.testo.length >= 20),
      ...risultati.where((r) => !usati.contains(r.url) && r.testo.length >= 20),
    ].take(6).toList();
  }

  /// Risultati di un motore di ricerca: DuckDuckGo, se non risponde Bing. Vuoto se nessuno risponde.
  Future<List<PaginaWeb>> cerca(String query) async {
    try {
      final r = await cercaDuck(query);
      if (r.isNotEmpty) return r;
    } catch (_) {}
    try {
      return await cercaBing(query);
    } catch (_) {
      return const [];
    }
  }

  Future<List<PaginaWeb>> cercaDuck(String q) async {
    final r = await _http.post(Uri.parse('https://html.duckduckgo.com/html/'),
        headers: {'user-agent': _ua, 'content-type': 'application/x-www-form-urlencoded', 'accept-language': 'it-IT,it;q=0.9,en;q=0.8'},
        body: 'q=${Uri.encodeQueryComponent(q)}&kl=it-it').timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw 'DuckDuckGo ${r.statusCode}';
    return risultatiDuck(utf8.decode(r.bodyBytes, allowMalformed: true));
  }

  Future<List<PaginaWeb>> cercaBing(String q) async {
    final r = await _http.get(Uri.parse('https://www.bing.com/search?q=${Uri.encodeQueryComponent(q)}&setlang=it&cc=IT'),
        headers: {'user-agent': _ua, 'accept-language': 'it-IT,it;q=0.9,en;q=0.8'}).timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw 'Bing ${r.statusCode}';
    return risultatiBing(utf8.decode(r.bodyBytes, allowMalformed: true));
  }

  /// Scarica una pagina pubblica e ne estrae il testo. Controlla ogni redirect.
  Future<PaginaWeb> apri(String indirizzo) async {
    var u = Uri.parse(indirizzo);
    for (var salti = 0; salti < 5; salti++) {
      final vietato = motivoVietato(u);
      if (vietato != null) throw vietato;
      final ip = await risolvi(u.host).timeout(const Duration(seconds: 4));
      if (ip.isEmpty || ip.any(indirizzoPrivato)) throw 'indirizzo privato';
      final rq = http.Request('GET', u)
        ..followRedirects = false
        ..headers.addAll({
          'user-agent': _ua,
          'accept': 'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.1',
          'accept-language': 'it-IT,it;q=0.9,en;q=0.8',
        });
      final r = await _http.send(rq).timeout(const Duration(seconds: 8));
      final dove = r.headers['location'];
      if (r.statusCode >= 300 && r.statusCode < 400 && dove != null) {
        unawaited(r.stream.listen(null).cancel());
        u = u.resolve(dove);
        continue;
      }
      if (r.statusCode != 200) {
        unawaited(r.stream.listen(null).cancel());
        throw 'errore ${r.statusCode}';
      }
      final tipo = (r.headers['content-type'] ?? '').toLowerCase();
      if (!RegExp(r'text/html|application/xhtml|text/plain').hasMatch(tipo)) {
        unawaited(r.stream.listen(null).cancel());
        throw 'non è una pagina di testo';
      }
      final dati = BytesBuilder(copy: false);
      final fine = Completer<void>();
      late StreamSubscription<List<int>> sub;
      sub = r.stream.listen((pezzo) {
        dati.add(pezzo);
        if (dati.length >= maxByte && !fine.isCompleted) {
          sub.cancel();
          fine.complete();
        }
      }, onDone: () { if (!fine.isCompleted) fine.complete(); },
         onError: (Object e) { if (!fine.isCompleted) fine.completeError(e); }, cancelOnError: true);
      await fine.future.timeout(const Duration(seconds: 10));
      final byte = dati.takeBytes();
      final latin = RegExp(r'charset=["]?(iso-8859-1|latin1|windows-1252)', caseSensitive: false);
      final testoGrezzo = latin.hasMatch(tipo) ||
              (!tipo.contains('charset') && latin.hasMatch(latin1.decode(byte.sublist(0, byte.length.clamp(0, 4096)))))
          ? latin1.decode(byte)
          : utf8.decode(byte, allowMalformed: true);
      final html = !tipo.contains('text/plain');
      final p = html ? testoDaHtml(testoGrezzo) : (titolo: '', testo: testoGrezzo.trim());
      if (p.testo.length < 40) throw 'la pagina non ha testo leggibile';
      return PaginaWeb(p.titolo.isNotEmpty ? p.titolo : u.host, u.toString(), p.testo.length > 20000 ? p.testo.substring(0, 20000) : p.testo,
          aperta: true, link: html ? linkDaHtml(testoGrezzo, u) : const []);
    }
    throw 'troppi reindirizzamenti';
  }

  /// null se l'indirizzo si può aprire, altrimenti il motivo.
  static String? motivoVietato(Uri u) {
    if (u.scheme != 'http' && u.scheme != 'https') return 'solo link http o https';
    if (u.userInfo.isNotEmpty) return 'link con credenziali';
    if (u.hasPort && u.port != (u.scheme == 'https' ? 443 : 80)) return 'porta non consentita';
    final h = u.host.toLowerCase();
    if (h.isEmpty) return 'indirizzo non valido';
    final ip = InternetAddress.tryParse(h);
    if (ip != null) return indirizzoPrivato(ip) ? 'indirizzo privato' : null;
    if (!h.contains('.') || RegExp(r'^\d+$').hasMatch(h.replaceAll('.', '')) ||
        RegExp(r'(^|\.)(localhost|local|internal|intranet|lan|home|corp|home\.arpa|runpod\.net|runpod\.io|thundercompute\.net)\.?$').hasMatch(h)) {
      return 'indirizzo interno';
    }
    return null;
  }

  static bool indirizzoPrivato(InternetAddress a) {
    if (a.isLoopback || a.isLinkLocal || a.isMulticast) return true;
    final b = a.rawAddress;
    if (a.type == InternetAddressType.IPv4) {
      final x = b[0], y = b[1], z = b[2];
      return x == 0 || x == 10 || x == 127 || x >= 224 || (x == 100 && y >= 64 && y <= 127) || (x == 169 && y == 254) ||
          (x == 172 && y >= 16 && y <= 31) || (x == 192 && y == 168) || (x == 192 && y == 0 && (z == 0 || z == 2)) ||
          (x == 198 && (y == 18 || y == 19)) || (x == 198 && y == 51 && z == 100) || (x == 203 && y == 0 && z == 113);
    }
    // IPv6: ::, ::1, fc00::/7, fe80::/10, IPv4 mappati.
    if (b.every((v) => v == 0) || (b.sublist(0, 15).every((v) => v == 0) && b[15] == 1)) return true;
    if ((b[0] & 0xfe) == 0xfc || (b[0] == 0xfe && (b[1] & 0xc0) == 0x80)) return true;
    if (b.sublist(0, 10).every((v) => v == 0) && b[10] == 0xff && b[11] == 0xff) {
      return indirizzoPrivato(InternetAddress.fromRawAddress(Uint8List.fromList(b.sublist(12))));
    }
    return false;
  }

  static String _entita(String s) {
    const nomi = {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'egrave': 'è', 'eacute': 'é',
      'agrave': 'à', 'ograve': 'ò', 'ugrave': 'ù', 'igrave': 'ì', 'laquo': '«', 'raquo': '»', 'rsquo': '’', 'lsquo': '‘',
      'ldquo': '“', 'rdquo': '”', 'hellip': '…', 'ndash': '–', 'mdash': '—', 'euro': '€', 'copy': '©'};
    return s.replaceAllMapped(RegExp(r'&(?:#(\d+)|#x([0-9a-fA-F]+)|([a-zA-Z]+));'), (m) {
      final c = m[1] != null ? int.tryParse(m[1]!) : m[2] != null ? int.tryParse(m[2]!, radix: 16) : null;
      if (c != null) return c > 0 && c < 0x110000 ? String.fromCharCode(c) : '';
      return nomi[m[3]!.toLowerCase()] ?? m[0]!;
    });
  }

  static String _senzaTag(String s) => _entita(s.replaceAll(RegExp(r'<[^>]+>'), ' '))
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r' ([.,;:!?])'), (m) => m[1]!)
      .trim();

  /// Titolo e testo leggibile di una pagina HTML (come testoDaHtml del server).
  static ({String titolo, String testo}) testoDaHtml(String html) {
    String meta(String nome) {
      final m = RegExp('<meta[^>]+(?:property|name)=["\']$nome["\'][^>]*>', caseSensitive: false).firstMatch(html);
      final c = m == null ? null : RegExp('content=["\']([^"\']*)["\']', caseSensitive: false).firstMatch(m[0]!);
      return c == null ? '' : _entita(c[1]!).trim();
    }
    final t = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html);
    var titolo = meta('og:title');
    if (titolo.isEmpty && t != null) titolo = _senzaTag(t[1]!);
    final descrizione = meta('og:description').isNotEmpty ? meta('og:description') : meta('description');
    var corpo = html.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');
    for (final tag in ['script', 'style', 'noscript', 'svg', 'template', 'iframe', 'head', 'nav', 'footer', 'form', 'aside']) {
      corpo = corpo.replaceAll(RegExp('<$tag\\b[\\s\\S]*?</$tag\\s*>', caseSensitive: false), ' ');
    }
    final articoli = RegExp(r'<article\b[\s\S]*?</article>', caseSensitive: false).allMatches(corpo).toList();
    final principale = articoli.length == 1
        ? articoli.first[0]
        : RegExp(r'<main\b[\s\S]*</main>', caseSensitive: false).firstMatch(corpo)?[0];
    if (principale != null && principale.length > 600) corpo = principale;
    final blocchi = <String>[];
    for (final m in RegExp(r'<(p|h[1-3]|li|blockquote|pre|td)\b[^>]*>([\s\S]*?)</\1\s*>', caseSensitive: false).allMatches(corpo)) {
      final tag = m[1]!.toLowerCase();
      final testo = _senzaTag(m[2]!);
      final ok = (tag == 'p' || tag == 'pre' || tag == 'blockquote') ? testo.length >= 30 : tag.startsWith('h') ? testo.length >= 3 : testo.length >= 60;
      if (ok) blocchi.add(tag.startsWith('h') ? '## $testo' : testo);
    }
    final paragrafi = blocchi.join('\n');
    final lunghezza = paragrafi.replaceAll(RegExp(r'## [^\n]*\n?'), '').length;
    String conDescrizione(String testo) => descrizione.isNotEmpty && !testo.contains(descrizione) ? '$descrizione\n$testo' : testo;
    if (lunghezza >= 400) return (titolo: _tronca(titolo, 140), testo: conDescrizione(paragrafi));
    final testo = _entita(corpo
            .replaceAll(RegExp(r'<(?:br|/p|/div|/h[1-6]|/li|/tr|/section|/article)\b[^>]*>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]+>'), ' '))
        .replaceAll(RegExp(r'[ \t\f\v ]+'), ' ')
        .replaceAll(RegExp(r' *\n\s*'), '\n')
        .trim();
    return (titolo: _tronca(titolo, 140), testo: conDescrizione(testo));
  }

  /// Link del contenuto di una pagina (niente menu, piè di pagina, accessi, condivisioni,
  /// file da scaricare), assoluti, senza doppioni e senza la pagina stessa.
  static List<LinkWeb> linkDaHtml(String html, Uri base, {int max = 25}) {
    var corpo = html.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');
    for (final tag in ['script', 'style', 'noscript', 'svg', 'template', 'head', 'nav', 'header', 'footer', 'form', 'aside']) {
      corpo = corpo.replaceAll(RegExp('<$tag\\b[\\s\\S]*?</$tag\\s*>', caseSensitive: false), ' ');
    }
    final out = <LinkWeb>[];
    final visti = <String>{base.removeFragment().toString()};
    for (final m in RegExp(r'''<a\b[^>]*?\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a\s*>''', caseSensitive: false).allMatches(corpo)) {
      final testo = _senzaTag(m[2]!);
      if (testo.length < 4 || testo.length > 120) continue;
      final href = _entita(m[1]!).trim();
      if (href.startsWith('#') || RegExp(r'^(?:javascript|mailto|tel|data):', caseSensitive: false).hasMatch(href)) continue;
      Uri u;
      try {
        u = base.resolve(href).removeFragment();
      } catch (_) {
        continue;
      }
      if (motivoVietato(u) != null) continue;
      final s = u.toString();
      if (s.length > 400 || !visti.add(s)) continue;
      if (RegExp(r'\.(?:pdf|zip|jpe?g|png|gif|webp|mp[34]|docx?|xlsx?|pptx?)$', caseSensitive: false).hasMatch(u.path)) continue;
      final servizio = RegExp(r'(?:^|[/._-])(?:login|signin|sign-in|accedi|registrati|register|account|cart|carrello|checkout|share|condividi|privacy|cookie)(?:$|[/._-])',
          caseSensitive: false);
      if (servizio.hasMatch(u.path)) continue;
      if (RegExp(r'(?:^|\.)(?:facebook|twitter|x|instagram|linkedin|pinterest|whatsapp|t)\.(?:com|me)$').hasMatch(u.host)) continue;
      out.add(LinkWeb(testo, s));
      if (out.length >= max) break;
    }
    return out;
  }

  static String _tronca(String s, int n) => s.length > n ? s.substring(0, n) : s;

  /// Risultati dalla pagina HTML di DuckDuckGo, senza pubblicità.
  static List<PaginaWeb> risultatiDuck(String html, {int max = 8}) {
    final out = <PaginaWeb>[];
    final blocchi = html.split(RegExp(r'<div[^>]+class="[^"]*\bresult\b')).skip(1);
    for (final b in blocchi) {
      if (RegExp(r'result--ad\b').hasMatch(b.substring(0, b.length.clamp(0, 200)))) continue;
      final a = RegExp(r'<a[^>]+class="[^"]*result__a[^"]*"[^>]+href="([^"]+)"[^>]*>([\s\S]*?)</a>').firstMatch(b) ??
          RegExp(r'<a[^>]+href="([^"]+)"[^>]+class="[^"]*result__a[^"]*"[^>]*>([\s\S]*?)</a>').firstMatch(b);
      if (a == null) continue;
      var href = _entita(a[1]!);
      if (href.startsWith('//')) href = 'https:$href';
      final u = Uri.tryParse(href);
      if (u == null) continue;
      if (u.host.endsWith('duckduckgo.com')) {
        if (u.path == '/y.js') continue;
        href = u.queryParameters['uddg'] ?? '';
      }
      if (!href.startsWith('http://') && !href.startsWith('https://')) continue;
      final s = RegExp(r'class="[^"]*result__snippet[^"]*"[^>]*>([\s\S]*?)</(?:a|div|td)>').firstMatch(b);
      out.add(PaginaWeb(_senzaTag(a[2]!), href, s == null ? '' : _senzaTag(s[1]!)));
      if (out.length >= max) break;
    }
    return out;
  }

  /// Risultati dalla pagina HTML di Bing (link diretti o /ck/a con u=a1<base64>).
  static List<PaginaWeb> risultatiBing(String html, {int max = 8}) {
    final out = <PaginaWeb>[];
    for (final b in html.split(RegExp(r'<li class="b_algo')).skip(1)) {
      final a = RegExp(r'<h2[^>]*>\s*<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)</a>').firstMatch(b);
      if (a == null) continue;
      var href = _entita(a[1]!);
      final u = Uri.tryParse(href);
      if (u != null && u.host.endsWith('bing.com') && u.path.startsWith('/ck/')) {
        final cod = u.queryParameters['u'] ?? '';
        if (!cod.startsWith('a1')) continue;
        try {
          href = utf8.decode(base64Url.decode(base64Url.normalize(cod.substring(2))));
        } catch (_) {
          continue;
        }
      }
      if (!href.startsWith('http://') && !href.startsWith('https://')) continue;
      final p = RegExp(r'<p[^>]*>([\s\S]*?)</p>').firstMatch(b);
      out.add(PaginaWeb(_senzaTag(a[2]!), href, p == null ? '' : _senzaTag(p[1]!)));
      if (out.length >= max) break;
    }
    return out;
  }
}
