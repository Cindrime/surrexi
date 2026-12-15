import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:timezone/data/latest_10y.dart' as tzdati;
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

  /// Chat da riaprire dopo il tocco su un promemoria legato a una chat (15/12/2026).
  static final chatDaAprire = ValueNotifier<String?>(null);

  /// Tocco sulla notifica del Buongiorno: la chat fa partire il riepilogo del giorno.
  static final buongiornoToccato = ValueNotifier<bool>(false);

  /// Tocco su un compito programmato («ogni mattina alle 7 dimmi le notizie»): Mira lo fa in chat.
  static final compitoDaFare = ValueNotifier<String?>(null);
  static const _idBuongiorno = 0x4D490000;
  static bool _diBuongiorno(int id) =>
      (id >= _idBuongiorno && id < _idBuongiorno + Buongiorno.giorni) || (id >= 0x4D520000 && id < 0x4D530000);

  /// Tocco su un ripasso a intervalli (15/12/2026): id del materiale da ripassare.
  static final ripassoDaFare = ValueNotifier<String?>(null);

  /// Programma il prossimo ripasso a intervalli (sostituisce quello dello stesso materiale).
  static Future<void> programmaRipasso(Ripassabile r) async {
    if (!await _pronti()) return;
    try {
      final id = RipassoIntervalli.idNotifica(r.id);
      await _plugin.cancel(id: id);
      if (!await _permesso()) return;
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(r.prossima.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentList: true, presentSound: true),
          android: AndroidNotificationDetails('ripasso', 'Ripasso a intervalli',
              channelDescription: 'Quando è ora di ripassare', importance: Importance.defaultImportance),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: RipassoIntervalli.titolo(r),
        body: RipassoIntervalli.corpo(r),
        payload: '${RipassoIntervalli.prefissoPayload}${r.id}',
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Ripasso non programmato: $e');
    }
  }

  static void _toccata(NotificationResponse r) {
    if (r.payload == Buongiorno.payload) {
      buongiornoToccato.value = true;
      return;
    }
    if ((r.payload ?? '').startsWith(RipassoIntervalli.prefissoPayload)) {
      ripassoDaFare.value = r.payload!.substring(RipassoIntervalli.prefissoPayload.length);
      return;
    }
    final parti = (r.payload ?? '').split('|');
    if (parti.length > 4 && parti[3] == 'c') {
      compitoDaFare.value = parti.sublist(4).join('|');
      return;
    }
    if (parti.length > 2 && parti[2].isNotEmpty) chatDaAprire.value = parti[2];
  }

  /// All'avvio dell'app: prepara il tocco sulle notifiche (senza chiedere permessi) e, se l'app
  /// è stata aperta da un promemoria legato a una chat, la segnala.
  static Future<void> avvia() async {
    if (!await _pronti()) return;
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      final r = d?.notificationResponse;
      if (d?.didNotificationLaunchApp == true && r != null) _toccata(r);
    } catch (_) {}
  }

  static Future<bool> _inizializza() async {
    try {
      final ok = await _plugin.initialize(
        onDidReceiveNotificationResponse: _toccata,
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

  static tz.Location? _fuso;

  /// Fuso del telefono per i promemoria che si ripetono (15/12/2026): così «ogni giorno alle 8»
  /// resta alle 8 anche col cambio dell'ora. Si sceglie il fuso con gli stessi scarti dall'ora
  /// universale del telefono in inverno e in estate (prima Roma), senza pacchetti in più.
  static tz.Location fusoLocale() {
    if (_fuso != null) return _fuso!;
    try {
      tzdati.initializeTimeZones();
      final anno = DateTime.now().year;
      final inverno = DateTime(anno, 1, 15, 12).timeZoneOffset, estate = DateTime(anno, 7, 15, 12).timeZoneOffset;
      bool va(tz.Location l) =>
          tz.TZDateTime(l, anno, 1, 15, 12).timeZoneOffset == inverno && tz.TZDateTime(l, anno, 7, 15, 12).timeZoneOffset == estate;
      for (final nome in const ['Europe/Rome', 'Europe/Bucharest', 'Europe/London', 'America/New_York']) {
        final l = tz.getLocation(nome);
        if (va(l)) return _fuso = l;
      }
      for (final l in tz.timeZoneDatabase.locations.values) {
        if (va(l)) return _fuso = l;
      }
    } catch (_) {}
    return _fuso = tz.UTC;
  }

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
        // Una volta sola: l'istante esatto in UTC, vale qualunque sia il fuso del telefono.
        // Ripetuto: l'ora sull'orologio nel fuso del telefono, così il cambio dell'ora non la sposta.
        scheduledDate: r.ripeti == null
            ? tz.TZDateTime.from(r.quando.toUtc(), tz.UTC)
            : tz.TZDateTime(fusoLocale(), r.quando.year, r.quando.month, r.quando.day, r.quando.hour, r.quando.minute),
        matchDateTimeComponents: switch (r.ripeti) {
          'giorno' => DateTimeComponents.time,
          'settimana' => DateTimeComponents.dayOfWeekAndTime,
          'mese' => DateTimeComponents.dayOfMonthAndTime,
          _ => null,
        },
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentList: true, presentSound: true),
          android: AndroidNotificationDetails('promemoria', 'Promemoria',
              channelDescription: 'Promemoria chiesti a Mira in chat', importance: Importance.high, priority: Priority.high),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.compito ? 'Un compito per Mira' : 'Promemoria di Mira',
        body: r.compito ? 'Tocca e lo faccio: ${r.testo}' : r.testo,
        payload: r.payload,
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
          if (!_diBuongiorno(p.id))
          if ((p.payload ?? '').split('|') case final parti)
            if (parti.length > 1 && parti[1].isNotEmpty ? parti[1] : null case final ripeti)
              PromemoriaInAttesa(
                  p.id,
                  p.body ?? '',
                  // Per quelli che si ripetono si mostra la prossima volta, non la prima.
                  DateTime.tryParse(parti.first) == null || ripeti == null
                      ? DateTime.tryParse(parti.first)
                      : RichiestaPromemoria.prossimaDopo(DateTime.parse(parti.first), ripeti, adesso.subtract(const Duration(minutes: 1))),
                  ripeti: ripeti),
      ]..removeWhere((p) => p.ripeti == null && p.quando != null && p.quando!.isBefore(adesso.subtract(const Duration(minutes: 1))));
      lista.sort((a, b) => (a.quando ?? adesso).compareTo(b.quando ?? adesso));
      return lista;
    } catch (_) {
      return const [];
    }
  }

  /// Prepara il Buongiorno delle prossime 7 mattine (15/12/2026), con impegni, promemoria del giorno e
  /// un lavoro a metà. Si rifà a ogni apertura dell'app, così il testo è sempre aggiornato.
  /// [impegni]: righe del calendario per giorno. Il permesso delle notifiche si chiede solo se acceso.
  static Future<void> programmaBuongiorno(Archivio a,
      {List<LavoroInCorso> lavori = const [], Map<DateTime, List<String>> impegni = const {}}) async {
    if (!await _pronti()) return;
    try {
      for (var i = 0; i < Buongiorno.giorni; i++) {
        await _plugin.cancel(id: _idBuongiorno + i);
      }
      if (a.leggi(Buongiorno.chiave) == '0' || !await _permesso()) return;
      final adesso = DateTime.now();
      final attesi = await inAttesa();
      final lavoro = ([...lavori]..sort((x, y) => y.aggiornata.compareTo(x.aggiornata))).firstOrNull?.argomento;
      final mattine = Buongiorno.mattine(adesso, Buongiorno.ora(a.leggi(Buongiorno.chiaveOra)));
      for (var i = 0; i < mattine.length; i++) {
        final m = mattine[i];
        final giorno = DateTime(m.year, m.month, m.day);
        String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
        final promemoria = [
          for (final p in attesi)
            if (p.quando != null && DateTime(p.quando!.year, p.quando!.month, p.quando!.day) == giorno) '${hm(p.quando!)} ${p.testo}',
        ];
        await _plugin.zonedSchedule(
          id: _idBuongiorno + i,
          scheduledDate: tz.TZDateTime.from(m.toUtc(), tz.UTC),
          notificationDetails: const NotificationDetails(
            iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentList: true, presentSound: false),
            android: AndroidNotificationDetails('buongiorno', 'Buongiorno di Mira',
                channelDescription: 'Il riepilogo del mattino', importance: Importance.defaultImportance),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: 'Buongiorno da Mira ☀️',
          body: Buongiorno.testo(impegni: impegni[giorno] ?? const [], promemoria: promemoria, lavoro: lavoro),
          payload: Buongiorno.payload,
        );
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Buongiorno non programmato: $e');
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
  final String? ripeti;
  const PromemoriaInAttesa(this.id, this.testo, this.quando, {this.ripeti});
}
