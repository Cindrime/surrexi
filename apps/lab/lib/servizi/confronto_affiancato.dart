import 'dart:typed_data';

import 'package:surrexi_core/surrexi_core.dart';

// ── Due cose aperte insieme per confronto (14/12/2026, richiesta 5 di Mira) ──
// Due file, due foto, due risposte o due fonti della chat si aprono una accanto
// all'altra (sopra e sotto in verticale, di fianco in orizzontale); da lì si
// chiede a Mira di confrontarle e la risposta arriva nella chat.

/// Una cosa della chat che si può mettere a confronto: testo oppure immagine.
class OggettoConfronto {
  final String titolo;
  final String? testo;
  final Uint8List? immagine;
  /// Indirizzo della pagina, per le fonti web.
  final String? link;
  const OggettoConfronto(this.titolo, {this.testo, this.immagine, this.link});

  bool get foto => immagine != null;
}

/// Quello che si chiede a Mira dalla schermata del confronto.
class RichiestaConfronto {
  final OggettoConfronto a;
  final OggettoConfronto b;
  final String domanda;
  const RichiestaConfronto(this.a, this.b, this.domanda);

  /// Le foto da mandare insieme alla domanda (A prima di B).
  List<Uint8List> get foto => [if (a.immagine != null) a.immagine!, if (b.immagine != null) b.immagine!];

  /// Il messaggio che si vede in chat.
  String get visibile => '🔀 ${a.titolo} ↔ ${b.titolo}\n$domanda';

  /// Il testo che parte verso Mira.
  String get perModello => ConfrontoAffiancato.perModello(domanda, a, b);
}

class ConfrontoAffiancato {
  static const kAttivo = 'mira-confronto-affiancato';
  /// Acceso di default: si spegne da Strumenti di Mira.
  static bool attivo(Archivio a) => a.leggi(kAttivo) != '0';

  /// Testo massimo di ciascuna delle due cose (il gateway accetta circa 12.000 byte in tutto).
  static const caratteriOgni = 4000;
  /// Al massimo tante cose nell'elenco da scegliere.
  static const massimo = 40;
  static const domandaPredefinita = 'Mettili a confronto: somiglianze, differenze e quando conviene l\'uno o l\'altro.';

  static String _corto(String s, int n) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= n ? t : '${t.substring(0, n).trimRight()}…';
  }

  static String _taglia(String s) {
    final t = s.trim();
    return t.length <= caratteriOgni ? t : '${t.substring(0, caratteriOgni).trimRight()}\n[… testo tagliato]';
  }

  /// Le cose della chat che si possono affiancare: prima quelle in attesa di
  /// invio e il documento aperto, poi messaggi, foto e fonti dal più recente.
  static List<OggettoConfronto> raccogli({
    required List<({bool io, String testo, List<Uint8List> foto, List<FonteWeb> fonti})> messaggi,
    List<Uint8List> fotoInAttesa = const [],
    List<({String nome, String testo})> fileInAttesa = const [],
    ({String nome, String testo})? documento,
    String nomeModo = 'Mira',
  }) {
    final r = <OggettoConfronto>[];
    for (final (i, f) in fotoInAttesa.indexed) {
      r.add(OggettoConfronto('Foto da inviare ${i + 1}', immagine: f));
    }
    for (final f in fileInAttesa) {
      if (f.testo.trim().isNotEmpty) r.add(OggettoConfronto('📎 ${f.nome}', testo: f.testo));
    }
    if (documento != null && documento.testo.trim().isNotEmpty && !fileInAttesa.any((f) => f.nome == documento.nome)) {
      r.add(OggettoConfronto('📎 ${documento.nome}', testo: documento.testo));
    }
    final link = <String>{};
    for (final m in messaggi.reversed) {
      for (final (i, f) in m.foto.indexed) {
        r.add(OggettoConfronto(m.foto.length == 1 ? 'Foto: ${_corto(m.testo, 30)}' : 'Foto ${i + 1}: ${_corto(m.testo, 26)}',
            immagine: f));
      }
      final t = m.testo.trim();
      if (!m.io && t.isNotEmpty) r.add(OggettoConfronto('Risposta di $nomeModo: ${_corto(t, 40)}', testo: t));
      for (final f in m.fonti) {
        final passo = f.passo?.trim() ?? '';
        if (passo.isEmpty || !link.add(f.url)) continue;
        r.add(OggettoConfronto('Fonte: ${_corto(f.titolo.isEmpty ? f.url : f.titolo, 40)}', testo: passo, link: f.url));
      }
      if (r.length >= massimo) break;
    }
    return r.take(massimo).toList();
  }

  /// Il testo per Mira: le due cose (A e B) e la richiesta. Le foto partono a parte,
  /// nell'ordine A poi B.
  static String perModello(String domanda, OggettoConfronto a, OggettoConfronto b) {
    var n = 0;
    String parte(String lettera, OggettoConfronto o) {
      final contenuto = o.foto
          ? '(è la foto allegata numero ${++n})'
          : '${DocumentoLungo.intestazione} «${o.titolo}»:\n${_taglia(o.testo ?? '')}';
      return '$lettera) ${o.titolo}${o.link == null ? '' : ' — ${o.link}'}\n$contenuto';
    }

    final q = domanda.trim().isEmpty ? domandaPredefinita : domanda.trim();
    return 'Ho aperto due cose una accanto all\'altra per confrontarle.\n\n'
        '${parte('A', a)}\n\n${parte('B', b)}\n\n'
        'Richiesta: $q\n'
        'Nella risposta chiamale A e B. Se aiuta, usa una tabella con le differenze principali. '
        'Usa solo quello che c\'è in A e in B; se manca qualcosa per confrontarle, dillo.';
  }
}
