import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Ripasso e interprete di Mira (6/12/2026).
///
/// - Ripasso: Mira interroga sul testo di un documento, una domanda alla volta,
///   e corregge le risposte. Il testo viaggia a ogni messaggio nel campo
///   «ripasso», separato dalla chat (il pod lo mette nelle istruzioni).
/// - Interprete: Mira traduce tra italiano e un'altra lingua. A voce l'ascolto
///   si alterna: parla chi usa l'iPhone in italiano, poi l'altra persona nella sua lingua.
class LinguaInterprete {
  const LinguaInterprete(this.codice, this.nome, this.stt, this.tts, {this.voceMira = true});
  final String codice; // come lo vuole il pod (surrexi2_proxy_vision.py)
  final String nome;
  final String stt; // riconoscimento vocale dell'iPhone
  final String tts; // voce dell'iPhone, se la voce di Mira non c'è o non parla la lingua
  /// true se la voce di Mira (Qwen3-TTS sul pod) parla questa lingua.
  final bool voceMira;
}

const lingueInterprete = <LinguaInterprete>[
  LinguaInterprete('en', 'Inglese', 'en_US', 'en-US'),
  LinguaInterprete('fr', 'Francese', 'fr_FR', 'fr-FR'),
  LinguaInterprete('de', 'Tedesco', 'de_DE', 'de-DE'),
  LinguaInterprete('es', 'Spagnolo', 'es_ES', 'es-ES'),
  LinguaInterprete('pt', 'Portoghese', 'pt_PT', 'pt-PT'),
  LinguaInterprete('ro', 'Rumeno', 'ro_RO', 'ro-RO', voceMira: false),
  LinguaInterprete('pl', 'Polacco', 'pl_PL', 'pl-PL', voceMira: false),
  LinguaInterprete('nl', 'Olandese', 'nl_NL', 'nl-NL', voceMira: false),
  LinguaInterprete('ru', 'Russo', 'ru_RU', 'ru-RU'),
  LinguaInterprete('uk', 'Ucraino', 'uk_UA', 'uk-UA', voceMira: false),
  LinguaInterprete('el', 'Greco', 'el_GR', 'el-GR', voceMira: false),
  LinguaInterprete('tr', 'Turco', 'tr_TR', 'tr-TR', voceMira: false),
  LinguaInterprete('ar', 'Arabo', 'ar_SA', 'ar-SA', voceMira: false),
  LinguaInterprete('zh', 'Cinese', 'zh_CN', 'zh-CN'),
  LinguaInterprete('ja', 'Giapponese', 'ja_JP', 'ja-JP'),
  LinguaInterprete('ko', 'Coreano', 'ko_KR', 'ko-KR'),
];

class ModoMira {
  ({String nome, String testo})? ripasso;
  LinguaInterprete? interprete;

  /// Interprete a voce: true quando il prossimo a parlare è l'altra persona.
  bool parlaAltro = false;

  /// Direzione della frase da mandare: true se va tradotta verso la lingua straniera.
  bool versoStraniero = true;

  /// true se la direzione è certa (frase dettata nel turno di qualcuno); scrivendo la sceglie il pod.
  bool versoNoto = false;

  bool get attivo => ripasso != null || interprete != null;

  /// Campi da aggiungere alla richiesta a Mira.
  Map<String, dynamic>? get corpo => interprete != null
      ? {'interprete': {'lingua': interprete!.codice, if (versoNoto) 'verso': versoStraniero ? 'straniero' : 'italiano'}}
      : ripasso != null
          ? {'ripasso': {'nome': ripasso!.nome, 'testo': ripasso!.testo}}
          : null;

  String get localeAscolto => interprete != null && parlaAltro ? interprete!.stt : 'it_IT';

  void chiudi() {
    ripasso = null;
    interprete = null;
    parlaAltro = false;
    versoStraniero = true;
    versoNoto = false;
  }
}

/// Elenco delle lingue per l'interprete; null se si chiude senza scegliere.
Future<LinguaInterprete?> scegliLinguaInterprete(BuildContext context) => showModalBottomSheet<LinguaInterprete>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(
            title: Text('Interprete'),
            subtitle: Text('Mira traduce tra l\'italiano e la lingua che scegli. A voce, dopo ogni traduzione '
                'tocca all\'altra persona: il microfono passa da una lingua all\'altra da solo.'),
          ),
          for (final l in lingueInterprete)
            ListTile(
              title: Text(l.nome),
              subtitle: l.voceMira ? null : const Text('letto con la voce dell\'iPhone'),
              onTap: () => Navigator.pop(c, l),
            ),
        ]),
      ),
    );

/// Barra sopra il campo di testo mentre ripasso o interprete sono attivi.
class BarraModoMira extends StatelessWidget {
  const BarraModoMira({super.key, required this.modo, required this.onTermina, required this.onScambia, required this.colore});
  final ModoMira modo;
  final VoidCallback onTermina;
  final VoidCallback onScambia;
  final Color colore;

  @override
  Widget build(BuildContext context) {
    final l = modo.interprete;
    final r = modo.ripasso;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        Icon(l != null ? Icons.translate : Icons.school_outlined, size: 18, color: colore),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            l != null ? 'Interprete italiano ⇄ ${l.nome.toLowerCase()}' : 'Ripasso: ${r?.nome ?? ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: colore),
          ),
        ),
        if (l != null)
          TextButton(
            onPressed: onScambia,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text('Parla: ${modo.parlaAltro ? l.nome : 'Italiano'}', style: const TextStyle(fontSize: 12)),
          ),
        TextButton(
          onPressed: onTermina,
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          child: const Text('Termina', style: TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }
}

/// Per la voce dell'iPhone quando la frase era scritta: la traduzione è in italiano?
bool sembraItaliano(String t) =>
    RegExp(r"\b(?:il|lo|la|gli|che|di|è|sono|per|non|una|della|questo|grazie|dove|quanto)\b", caseSensitive: false)
        .allMatches(t)
        .isNotEmpty;

/// Legge [testo] con la voce dell'iPhone nella lingua [locale] e aspetta la fine.
Future<void> parlaConIPhone(FlutterTts tts, String testo, String locale) async {
  try {
    await tts.stop();
    await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playAndRecord, [
      IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
      IosTextToSpeechAudioCategoryOptions.allowBluetooth,
      IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
    ]);
    await tts.setLanguage(locale);
    await tts.awaitSpeakCompletion(true);
    await tts.speak(testo.replaceAll(RegExp(r'[*_#`>]'), ''));
  } catch (_) {}
}
