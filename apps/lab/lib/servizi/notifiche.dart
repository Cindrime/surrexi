import 'package:surrexi_core/surrexi_core.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Registra questo telefono per le notifiche push di Surrexi (accensione e
/// spegnimento del pod). Se qualcosa va storto (niente Firebase, permesso
/// negato, rete assente) l'app continua comunque a funzionare: la chat non
/// dipende da questo.
Future<void> avviaNotifiche() async {
  try {
    await Firebase.initializeApp();
    final messaggistica = FirebaseMessaging.instance;
    await messaggistica.requestPermission(alert: true, badge: true, sound: true);

    final server = Server();
    Future<void> registra(String? token) async {
      if (token == null || token.isEmpty) return;
      try {
        await server.post('/api/surrexi/notifiche-token', {'token': token});
      } catch (_) {
        // Proveremo di nuovo al prossimo avvio o al prossimo refresh del token.
      }
    }

    await registra(await messaggistica.getToken());
    messaggistica.onTokenRefresh.listen(registra);
  } catch (e) {
    if (kDebugMode) {
      // ignore: avoid_print
      print('Notifiche non attive: $e');
    }
  }
}
