import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/services.dart';

/// Versione dell'app mostrata nella schermata «Novità».
const kVersioneApp = '0.18.45';

/// Le novità di questa versione (schermata «Novità», una volta sola per versione).
/// REGOLA (Andrei, 2/12/2026): in [kNovita] solo novità del chatbot, cioè cose che
/// vede chi usa Surrexi. Le modifiche di sistema (pannello admin, pod, costi,
/// addestramento) vanno in [kNovitaAdmin]: le vede solo l'admin. Ogni versione
/// riparte da liste nuove. Se non c'è niente da mostrare la schermata non compare.
const kNovita = <String>[
  'Mira sa che giorno e che ora è da te: «che giorno è dopodomani?» ha la risposta giusta.',
  'Istruzioni personali (menu ☰): scrivi una volta come vuoi che Mira ti risponda e vale in ogni chat.',
  'Promemoria veri: scrivi «ricordami alle 18 di chiamare Marco» e alle 18 arriva una notifica, anche con l’app chiusa.',
];

// Novità di sistema (pannello admin, pod, addestramento, costi): le vede solo l'admin,
// nello stesso pannello, sotto quelle della chat (2/12/2026, richiesta di Andrei).
const kNovitaAdmin = <String>[
  'Pod e Thunder: compri scegliendo cosa caricare (Surrexi, Mira o entrambe); i file si ripristinano dall’ultimo backup su Hugging Face.',
  'Backup automatico su Hugging Face ogni 30 minuti (modificabile) e riga «Ultimo backup eseguito» nel pannello.',
  'Eliminazione: un’istanza in preparazione si chiude subito; i pod senza backup si eliminano con una seconda conferma.',
];

/// Le novità da mostrare: per l'admin anche quelle di sistema.
List<String> novitaPer(bool admin) => [...kNovita, if (admin) ...kNovitaAdmin];

/// Impostazioni dell'app (non del cervello): tema, testo, vibrazione, tutorial.
/// Restano salvate sul telefono.
class Impostazioni {
  final Archivio a;
  Impostazioni(this.a);

  /// 'auto' (chiaro di giorno, scuro la sera), 'chiaro' o 'scuro'.
  String get tema => a.leggi('app-tema') ?? 'auto';
  Future<void> impostaTema(String v) => a.scrivi('app-tema', v);

  /// Fattore della dimensione del testo della chat (0.85–1.4).
  double get testo => double.tryParse(a.leggi('app-testo') ?? '') ?? 1.0;
  Future<void> impostaTesto(double v) => a.scrivi('app-testo', v.toStringAsFixed(2));

  /// Modalità silenziosa: niente vibrazioni né suoni all'arrivo della risposta.
  bool get silenziosa => a.leggi('app-silenziosa') == '1';
  Future<void> impostaSilenziosa(bool v) => a.scrivi('app-silenziosa', v ? '1' : '0');

  bool get tutorialVisto => a.leggi('app-tutorial') == '1';
  Future<void> segnaTutorial() => a.scrivi('app-tutorial', '1');

  bool get novitaViste => a.leggi('app-versione-vista') == kVersioneApp;
  Future<void> segnaNovita() => a.scrivi('app-versione-vista', kVersioneApp);

  /// Voce che legge le risposte: '' voce del pod, 'telefono' o 'nome|locale' una
  /// voce dell'iPhone (vedi VociTelefono in voce.dart).
  String get voce => a.leggi('app-voce') ?? '';
  Future<void> impostaVoce(String v) => a.scrivi('app-voce', v);

  /// Velocità di lettura delle risposte (0.75–1.5).
  double get velocitaVoce => (double.tryParse(a.leggi('app-voce-velocita') ?? '') ?? 1.0).clamp(0.75, 1.5).toDouble();
  Future<void> impostaVelocitaVoce(double v) => a.scrivi('app-voce-velocita', v.toStringAsFixed(2));

  String get bozza => a.leggi('app-bozza') ?? '';
  Future<void> salvaBozza(String t) => a.scrivi('app-bozza', t);

  String get conversazioneAperta => a.leggi('app-conv-aperta') ?? '';
  Future<void> impostaConversazioneAperta(String id) => a.scrivi('app-conv-aperta', id);

  /// Vibrazioni leggere, solo se la modalità silenziosa è spenta.
  void vibra([String tipo = 'leggera']) {
    if (silenziosa) return;
    switch (tipo) {
      case 'media':
        HapticFeedback.mediumImpact();
      case 'click':
        HapticFeedback.selectionClick();
      default:
        HapticFeedback.lightImpact();
    }
  }
}
