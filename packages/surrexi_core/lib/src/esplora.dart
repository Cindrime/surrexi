import 'dart:async';

import 'naviga.dart';

/// Il prossimo passo lo sceglie Mira (rotta /api/surrexi/naviga-qwen4 del server):
/// riceve il diario della ricerca e risponde {"azione":"apri","id":[…]},
/// {"azione":"cerca","query":"…"} oppure {"azione":"basta"}.
typedef PassoNavigazione = Future<Map<String, dynamic>> Function(List<Map<String, dynamic>> diario, int giriRimasti);

/// Esito di una navigazione autonoma: pagine lette (prima) ed estratti, ricerche fatte.
class EsitoEsplorazione {
  final List<PaginaWeb> pagine;
  final List<String> ricerche;
  final int giri;
  const EsitoEsplorazione(this.pagine, this.ricerche, this.giri);
}

/// Mira naviga in autonomia (14/12/2026), come una persona: cerca, guarda i
/// risultati, sceglie quali pagine aprire, segue i link dentro le pagine,
/// riformula la ricerca se non trova, e si ferma quando ha abbastanza.
/// Le pagine le apre il telefono ([NavigatoreWeb], niente cookie né accessi);
/// a ogni giro Mira vede solo il diario e sceglie il passo successivo.
/// Se Mira non risponde, si fa come prima: si aprono i primi risultati.
class EsploraWeb {
  EsploraWeb(this.nav, this.passo,
      {this.maxGiri = 6, this.maxPagine = 8, this.maxRicerche = 4, this.tempo = const Duration(seconds: 60)});

  final NavigatoreWeb nav;
  final PassoNavigazione passo;
  final int maxGiri, maxPagine, maxRicerche;
  final Duration tempo;

  /// Caratteri di testo di ogni pagina letta che vanno nel diario.
  static const testoNelDiario = 5000;
  static const linkNelDiario = 15;

  Future<EsitoEsplorazione> esplora(String query, {void Function(String stato)? stato, bool Function()? fermata}) async {
    final orologio = Stopwatch()..start();
    bool finito() => orologio.elapsed >= tempo || (fermata?.call() ?? false);
    final catalogo = <String, PaginaWeb>{};  // R1, L3… → risultato o link
    final diario = <Map<String, dynamic>>[];
    final lette = <PaginaWeb>[];
    final tentati = <String>{};
    final ricerche = <String>[];
    var ultimiRisultati = <String>[];
    var nr = 0, nl = 0;

    Future<void> cerca(String q, {bool ancora = false}) async {
      ricerche.add(q);
      stato?.call(ancora ? 'Mira cerca ancora: «$q»…' : 'Mira cerca sul web: «$q»…');
      final risultati = await nav.cerca(q).timeout(const Duration(seconds: 12), onTimeout: () => const []);
      final voci = <Map<String, dynamic>>[];
      ultimiRisultati = [];
      for (final r in risultati) {
        if (catalogo.values.any((c) => c.url == r.url)) continue;
        final id = 'R${++nr}';
        catalogo[id] = r;
        ultimiRisultati.add(id);
        voci.add({'id': id, 'titolo': r.titolo, 'url': r.url, 'estratto': r.testo});
      }
      diario.add({'tipo': 'ricerca', 'query': q, 'risultati': voci});
    }

    Future<void> apri(List<String> ids) async {
      final scelti = [
        for (final id in ids)
          if (catalogo[id] != null && !tentati.contains(catalogo[id]!.url)) id
      ].take(3).toList();
      if (scelti.isEmpty) return;
      for (final id in scelti) {
        tentati.add(catalogo[id]!.url);
      }
      final siti = scelti.map((id) => Uri.tryParse(catalogo[id]!.url)?.host.replaceFirst(RegExp(r'^www\.'), '') ?? '').toSet().join(', ');
      stato?.call('Mira legge: $siti…');
      final esiti = await Future.wait(scelti.map((id) async {
        try {
          final p = await nav.apri(catalogo[id]!.url).timeout(const Duration(seconds: 12));
          return (id: id, pagina: p, errore: null as String?);
        } catch (e) {
          return (id: id, pagina: null as PaginaWeb?, errore: e is String ? e : 'non si apre');
        }
      }));
      for (final e in esiti) {
        final p = e.pagina;
        if (p == null) {
          diario.add({'tipo': 'non_aperta', 'id': e.id, 'url': catalogo[e.id]!.url, 'motivo': e.errore});
          continue;
        }
        final origine = catalogo[e.id]!;
        final letta = PaginaWeb(p.titolo.isNotEmpty ? p.titolo : origine.titolo, origine.url, p.testo, aperta: true, link: p.link);
        lette.add(letta);
        final link = <Map<String, dynamic>>[];
        for (final l in p.link) {
          if (link.length >= linkNelDiario) break;
          if (catalogo.values.any((c) => c.url == l.url) || tentati.contains(l.url)) continue;
          final id = 'L${++nl}';
          catalogo[id] = PaginaWeb(l.testo, l.url, '');
          link.add({'id': id, 'testo': l.testo, 'url': l.url});
        }
        diario.add({
          'tipo': 'letta', 'id': e.id, 'titolo': letta.titolo, 'url': letta.url,
          'testo': letta.testo.length > testoNelDiario ? letta.testo.substring(0, testoNelDiario) : letta.testo,
          'link': link,
        });
      }
    }

    /// Come prima della navigazione autonoma: si aprono i primi risultati non ancora tentati.
    Future<void> ripiego() async {
      if (lette.isNotEmpty || finito()) return;
      await apri(ultimiRisultati.where((id) => !tentati.contains(catalogo[id]!.url)).take(3).toList());
    }

    await cerca(query);
    if (catalogo.isEmpty) return EsitoEsplorazione(const [], ricerche, 0);
    var giri = 0;
    while (giri < maxGiri && lette.length < maxPagine && !finito()) {
      giri++;
      if (lette.isNotEmpty) stato?.call('Mira ha letto ${lette.length} ${lette.length == 1 ? 'pagina' : 'pagine'}: decide se basta…');
      Map<String, dynamic> scelta;
      try {
        final resto = tempo - orologio.elapsed;
        scelta = await passo(diario, maxGiri - giri).timeout(resto < const Duration(seconds: 15) ? resto : const Duration(seconds: 15));
      } catch (_) {
        await ripiego();
        break;
      }
      if (fermata?.call() ?? false) break;
      final azione = scelta['azione'];
      if (azione == 'basta') {
        if (lette.isEmpty) await ripiego();
        break;
      } else if (azione == 'cerca' && scelta['query'] is String && (scelta['query'] as String).trim().length >= 2 &&
          ricerche.length < maxRicerche && !ricerche.contains((scelta['query'] as String).trim())) {
        await cerca((scelta['query'] as String).trim(), ancora: true);
      } else if (azione == 'apri' && scelta['id'] is List) {
        final ids = [for (final x in scelta['id'] as List) if (x is String) x];
        final prima = tentati.length;
        await apri(ids.take(maxPagine - lette.length).toList());
        if (tentati.length == prima) {
          await ripiego();
          if (tentati.length == prima) break;
        }
      } else {
        await ripiego();
        break;
      }
    }
    final usati = {for (final p in lette) p.url};
    final estratti = [
      for (final id in catalogo.keys)
        if (id.startsWith('R') && !usati.contains(catalogo[id]!.url) && catalogo[id]!.testo.length >= 20) catalogo[id]!
    ];
    return EsitoEsplorazione([...lette, ...estratti].take(maxPagine).toList(), ricerche, giri);
  }
}
