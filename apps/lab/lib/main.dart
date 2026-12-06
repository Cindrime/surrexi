import 'dart:async';
import 'dart:ui';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'schermate/chat.dart';
import 'servizi/notifiche.dart';
import 'tema.dart';
import 'servizi/senza_chiavi.dart';

/// Impostata da ChatPage appena Surrexi è pronta (vedi avviaSurrexi()): finché
/// resta null, un errore capitato prima dell'avvio va semplicemente perso,
/// che va bene perché sono rari e questo è solo un elenco per farsi un'idea,
/// non un log completo.
Surrexi? surrexiGlobale;

/// Manda un errore non gestito dell'app come feedback (idea pannello admin
/// "elenco crash/errori dell'app"): mai critico, se anche questo fallisce
/// l'app continua comunque.
void _segnalaErroreApp(Object errore, StackTrace? stack) {
  final a = surrexiGlobale;
  if (a == null) return;
  try {
    a.feedback.aggiungi({
      'tipo': 'errore_app',
      'messaggio': senzaChiavi(errore).length > 500 ? senzaChiavi(errore).substring(0, 500) : senzaChiavi(errore),
      if (stack != null) 'stack': stack.toString().split('\n').take(6).join('\n'),
    });
  } catch (_) {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  final precedente = FlutterError.onError;
  FlutterError.onError = (details) {
    precedente?.call(details);
    _segnalaErroreApp(details.exceptionAsString(), details.stack);
  };
  PlatformDispatcher.instance.onError = (errore, stack) {
    _segnalaErroreApp(errore, stack);
    return true;
  };
  // In background: non blocca l'avvio della chat se Firebase non è pronto.
  unawaited(avviaNotifiche());
  runApp(const SurrexiApp());
}

class SurrexiApp extends StatelessWidget {
  const SurrexiApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Surrexi',
        debugShowCheckedModeBanner: false,
        theme: temaSurrexi,
        home: const ChatPage(),
      );
}
