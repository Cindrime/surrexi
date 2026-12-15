import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';

/// Contenuto arrivato da «Condividi con Mira» (estensione iOS in
/// ios_extra/CondividiConMira, 6/12/2026).
class Condivisione {
  final String testo;
  final List<Uint8List> foto;
  final ({String nome, Uint8List dati})? file;

  /// Comando da Siri o dal widget della Home (surrexi://mira/...):
  /// 'nuova', 'voce', 'foto' oppure 'chiedi' (domanda in [testo], da inviare subito).
  final String? azione;
  const Condivisione(this.testo, {this.foto = const [], this.file, this.azione});
  bool get vuota => azione == null && testo.trim().isEmpty && foto.isEmpty && file == null;
}

/// Siri e widget della Home (15/12/2026): l'estensione MiraWidget e i Comandi
/// rapidi aprono surrexi://mira/<azione>. Interruttore nel pannello Strumenti.
class ComandiMira {
  static const chiave = 'mira-siri-widget';
  static const azioni = {'nuova', 'voce', 'foto', 'chiedi'};

  static Condivisione? leggi(Uri u) {
    if (u.scheme != 'surrexi' || u.host != 'mira') return null;
    final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
    final azione = seg.isEmpty ? 'nuova' : seg.first;
    if (!azioni.contains(azione)) return null;
    final d = (u.queryParameters['d'] ?? '').trim();
    if (azione == 'chiedi' && d.isEmpty) return const Condivisione('', azione: 'nuova');
    return Condivisione(d.length > 2000 ? d.substring(0, 2000) : d, azione: azione);
  }
}

/// Riceve gli indirizzi surrexi://condividi aperti dall'estensione.
/// Testo e link sono nell'indirizzo; foto e file arrivano dagli Appunti come
/// JSON con la chiave «surrexi-condividi», che dopo la lettura si svuotano.
class RicevitoreCondivisioni {
  StreamSubscription<Uri>? _sub;

  void avvia(void Function(Condivisione c) onCondivisione) {
    if (!Platform.isIOS && !Platform.isAndroid) return; // nei test e sul computer non c'è il plugin
    try {
      _sub = AppLinks().uriLinkStream.listen((u) async {
        final c = await leggi(u);
        if (c != null && !c.vuota) onCondivisione(c);
      }, onError: (_) {});
    } catch (_) {/* piattaforma senza plugin (test): nessuna condivisione */}
  }

  void chiudi() => _sub?.cancel();

  static Future<Condivisione?> leggi(Uri u) async {
    final comando = ComandiMira.leggi(u);
    if (comando != null) return comando;
    if (u.scheme != 'surrexi' || u.host != 'condividi') return null;
    final testo = u.queryParameters['testo'] ?? '';
    if (u.queryParameters['appunti'] != '1') return Condivisione(testo);
    final appunti = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    final pacco = daAppunti(appunti);
    if (pacco == null) return Condivisione(testo);
    await Clipboard.setData(const ClipboardData(text: '')); // le foto non restano negli Appunti
    return pacco;
  }

  static Condivisione? daAppunti(String? s) {
    if (s == null || !s.contains('surrexi-condividi')) return null;
    try {
      final j = jsonDecode(s);
      if (j is! Map || j['surrexi-condividi'] != 1) return null;
      final foto = [
        for (final f in (j['foto'] as List? ?? const []).take(10))
          if (f is String) base64Decode(f)
      ];
      final f = j['file'];
      final file = f is Map && f['nome'] is String && f['dati'] is String
          ? (nome: f['nome'] as String, dati: base64Decode(f['dati'] as String))
          : null;
      return Condivisione((j['testo'] as String?) ?? '', foto: foto, file: file);
    } catch (_) {
      return null;
    }
  }
}
