import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:surrexi_core/surrexi_core.dart';

/// Video e immagini chiesti a Mira che il server ha messo in coda (7/12/2026).
/// Il numero del lavoro si salva sul telefono appena arriva: se l'app si chiude o perde la
/// rete, alla riapertura si riprende lo stesso lavoro e il risultato finisce nella sua chat.
class LavoroInAttesa {
  const LavoroInAttesa(this.tipo, this.lavoro, this.domanda, this.conversazione, this.creato);
  final String tipo; // 'video' o 'immagine'
  final String lavoro;
  final String domanda;
  final String conversazione;
  final int creato;

  Map<String, dynamic> toJson() =>
      {'tipo': tipo, 'lavoro': lavoro, 'domanda': domanda, 'conversazione': conversazione, 'creato': creato};

  static LavoroInAttesa? daJson(Object? j) {
    if (j is! Map) return null;
    final tipo = j['tipo'], lavoro = j['lavoro'], domanda = j['domanda'], conv = j['conversazione'], creato = j['creato'];
    if (tipo is! String || lavoro is! String || domanda is! String || conv is! String || creato is! int) return null;
    if (!RegExp(r'^[0-9a-f]{12}$').hasMatch(lavoro)) return null;
    return LavoroInAttesa(tipo, lavoro, domanda, conv, creato);
  }
}

abstract final class LavoriInAttesa {
  static const _chiave = 'lavori-in-attesa';

  /// Oltre questo tempo il server non tiene più il lavoro: si lascia perdere.
  static const scadenza = Duration(hours: 6);

  static List<LavoroInAttesa> elenco(Archivio archivio) {
    try {
      final grezzo = jsonDecode(archivio.leggi(_chiave) ?? '[]');
      if (grezzo is! List) return [];
      final limite = DateTime.now().subtract(scadenza).millisecondsSinceEpoch;
      return [
        for (final j in grezzo)
          if (LavoroInAttesa.daJson(j) case final l? when l.creato > limite) l,
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> aggiungi(Archivio archivio, LavoroInAttesa l) async {
    final lista = elenco(archivio)..removeWhere((x) => x.lavoro == l.lavoro);
    lista.add(l);
    await archivio.scrivi(_chiave, jsonEncode([for (final x in lista.reversed.take(20)) x.toJson()].reversed.toList()));
  }

  static Future<void> togli(Archivio archivio, String lavoro) async {
    final lista = elenco(archivio)..removeWhere((x) => x.lavoro == lavoro);
    await archivio.scrivi(_chiave, jsonEncode([for (final x in lista) x.toJson()]));
  }
}

/// Avviso a fine lavoro (15/12/2026): quando l'app va in secondo piano con immagini o video
/// in coda, il server li segue e manda una notifica appena sono pronti. Quando l'app torna
/// aperta li riprende lei (vedi chat.dart) e il server smette di seguirli.
class AvvisoFineLavoro with WidgetsBindingObserver {
  AvvisoFineLavoro._(this._a);
  final Surrexi _a;
  final _affidati = <String, String>{}; // lavoro -> tipo
  static AvvisoFineLavoro? _attivo;

  /// Chiamata quando l'app torna aperta dopo essere stata in secondo piano (filo e buongiorno).
  static void Function()? alRitorno;

  static void installa(Surrexi a) {
    if (_attivo != null) WidgetsBinding.instance.removeObserver(_attivo!);
    _attivo = AvvisoFineLavoro._(a);
    WidgetsBinding.instance.addObserver(_attivo!);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (stato == AppLifecycleState.paused) {
      affida();
    } else if (stato == AppLifecycleState.resumed) {
      riprendi();
      alRitorno?.call();
    }
  }

  Future<void> affida() async {
    if (_a.prova || !_a.modello.avvisoFineLavoro) return;
    for (final l in LavoriInAttesa.elenco(_a.archivio)) {
      if (_affidati.containsKey(l.lavoro)) continue;
      if (await _a.modello.seguiLavoro(l.tipo, l.lavoro, testo: l.domanda)) _affidati[l.lavoro] = l.tipo;
    }
  }

  Future<void> riprendi() async {
    final lista = Map.of(_affidati);
    _affidati.clear();
    for (final e in lista.entries) {
      await _a.modello.seguiLavoro(e.value, e.key, smetti: true);
    }
  }
}
