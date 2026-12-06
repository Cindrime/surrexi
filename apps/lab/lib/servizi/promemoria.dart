import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:timezone/timezone.dart' as tz;

/// Promemoria di Mira come notifiche locali (6/12/2026): «ricordami alle 18 di…»
/// programma una notifica sul telefono, che arriva anche con l'app chiusa e
/// senza rete. Non passa dal server: il pod può essere spento.
///
/// iOS tiene al massimo 64 notifiche programmate per app.
class PromemoriaLocali {
  PromemoriaLocali._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<bool>? _pronto;

  static Future<bool> _inizializza() async {
    try {
      final ok = await _plugin.initialize(
        settings: const InitializationSettings(
          // Il permesso si chiede al primo promemoria, non all'avvio dell'app.
          iOS: DarwinInitializationSettings(
              requestAlertPermission: false, requestSoundPermission: false, requestBadgePermission: false),
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      return ok ?? true;
    } catch (e) {
      if (kDebugMode) debugPrint('Promemoria non disponibili: $e');
      return false;
    }
  }

  static Future<bool> _pronti() => _pronto ??= _inizializza();

  static Future<bool> _permesso() async {
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true, badge: true) ?? false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    return false;
  }

  /// Programma il promemoria. Restituisce un messaggio d'errore leggibile, o null se è andato.
  static Future<String?> programma(RichiestaPromemoria r) async {
    if (!await _pronti()) return 'Su questo telefono le notifiche dei promemoria non sono disponibili.';
    try {
      if (!await _permesso()) {
        return 'Le notifiche di Surrexi sono disattivate: attivale in Impostazioni › Notifiche › Surrexi e riprova.';
      }
      final attesi = await _plugin.pendingNotificationRequests();
      if (attesi.length >= 60) return 'Hai già troppi promemoria in attesa. Cancellane qualcuno dal menu ☰ › Promemoria.';
      final id = (DateTime.now().microsecondsSinceEpoch ~/ 1000) % 0x7fffffff;
      await _plugin.zonedSchedule(
        id: id,
        // L'istante esatto in UTC: vale qualunque sia il fuso del telefono.
        scheduledDate: tz.TZDateTime.from(r.quando.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentList: true, presentSound: true),
          android: AndroidNotificationDetails('promemoria', 'Promemoria',
              channelDescription: 'Promemoria chiesti a Mira in chat', importance: Importance.high, priority: Priority.high),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: 'Promemoria di Mira',
        body: r.testo,
        payload: r.quando.toIso8601String(),
      );
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('Promemoria non programmato: $e');
      return 'Non sono riuscita a programmare la notifica. Riprova tra poco.';
    }
  }

  /// Promemoria ancora da arrivare, in ordine di orario.
  static Future<List<PromemoriaInAttesa>> inAttesa() async {
    if (!await _pronti()) return const [];
    try {
      final adesso = DateTime.now();
      final lista = [
        for (final p in await _plugin.pendingNotificationRequests())
          PromemoriaInAttesa(p.id, p.body ?? '', DateTime.tryParse(p.payload ?? '')),
      ]..removeWhere((p) => p.quando != null && p.quando!.isBefore(adesso.subtract(const Duration(minutes: 1))));
      lista.sort((a, b) => (a.quando ?? adesso).compareTo(b.quando ?? adesso));
      return lista;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> annulla(int id) async {
    if (await _pronti()) await _plugin.cancel(id: id);
  }
}

class PromemoriaInAttesa {
  final int id;
  final String testo;
  final DateTime? quando;
  const PromemoriaInAttesa(this.id, this.testo, this.quando);
}
