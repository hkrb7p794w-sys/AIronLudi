import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Erlaubnis für Mitteilungen.
enum NotificationPermission { unknown, allowed, denied }

/// Eine aktionsfähige Kategorie (wie `UNNotificationCategory`).
abstract final class NotificationCategories {
  static const adjustable = 'coach.training.adjustable';
  static const plain = 'coach.training';
  static const planning = 'coach.weekPlanning';
  static const doneAction = 'coach.done';
  static const moveAction = 'coach.move';
  static const skipAction = 'coach.skip';
}

/// Geplante lokale Mitteilung zu einer Uhrzeit des Geräts (wie ein `UNCalendarNotificationTrigger`).
final class LocalNotification {
  const LocalNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.day,
    required this.hour,
    required this.minute,
    this.second = 0,
    this.category,
    this.info = const {},
    this.exact = false,
    this.silent = false,
    this.soundFile,
    this.repeatsDaily = false,
  });

  final String id;
  final String title;
  final String body;
  final CalendarDay day;
  final int hour;
  final int minute;
  final int second;
  final String? category;
  final Map<String, String> info;

  /// Sekundengenau (Pause vorbei); sonst darf das System bündeln.
  final bool exact;

  /// Ohne Ton.
  final bool silent;

  /// Eigener Ton (Dateiname, iOS aus `Library/Sounds`); `null` = Standardton.
  final String? soundFile;

  /// Jeden Tag zur selben Uhrzeit (wie `UNCalendarNotificationTrigger` mit Stunde und Minute, `repeats: true`).
  final bool repeatsDaily;
}

/// Antwort auf eine Mitteilung (Antippen oder Aktion).
final class NotificationAnswer {
  const NotificationAnswer({required this.action, required this.info});

  /// Kennung der Aktion; Antippen ohne Aktion: leer.
  final String action;
  final Map<String, String> info;
}

/// Mitteilungszentrale des Geräts; in Tests durch [FakeNotificationCenter] ersetzt.
abstract interface class NotificationCenterBridge {
  /// Aktueller Stand; `requestIfNeeded`: beim ersten Mal nach der Erlaubnis fragen.
  Future<NotificationPermission> permission({required bool requestIfNeeded});

  Future<List<String>> pendingIdentifiers();

  Future<void> removePending(List<String> identifiers);

  Future<void> removeDelivered(List<String> identifiers);

  Future<void> add(LocalNotification notification);

  /// Sofort zeigen (mit Ton und Vibration), z. B. „Abseits der Route“ bei gesperrtem Bildschirm.
  Future<void> showNow({required String id, required String title, required String body});

  Future<void> updateLanguage();
}

/// Umsetzung mit `flutter_local_notifications`. Die Kennungen der Swift-App (Text) stehen in der Nutzlast; das Plugin
/// braucht Zahlen, dafür dient ein stabiler 31-Bit-Hash der Kennung.
final class DeviceNotificationCenter implements NotificationCenterBridge {
  DeviceNotificationCenter._(this._plugin, this._onAnswer);

  final FlutterLocalNotificationsPlugin _plugin;
  final void Function(NotificationAnswer answer) _onAnswer;

  static AndroidNotificationDetails get _channel => AndroidNotificationDetails(
    'coach.reminders',
    tr('Erinnerungen'),
    channelDescription: tr('Training, Mahlzeiten, Wochenplanung und Morgenbericht'),
    importance: Importance.high,
    priority: Priority.high,
  );

  /// Unterwegs (Route folgen): wichtig, mit Vibration, auch bei gesperrtem Bildschirm.
  static AndroidNotificationDetails get _routeChannel => AndroidNotificationDetails(
    'coach.route',
    tr('Route folgen'),
    channelDescription: tr('Warnung, wenn du die Route verlässt, und Ankunft am Ziel'),
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.navigation,
    enableVibration: true,
    vibrationPattern: Int64List.fromList([0, 400, 200, 400, 200, 400]),
  );

  @override
  Future<void> showNow({required String id, required String title, required String body}) => _plugin.show(
    id: numericID(id),
    title: title,
    body: body,
    payload: jsonEncode({'id': id}),
    notificationDetails: NotificationDetails(
      android: _routeChannel,
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.active,
      ),
    ),
  );

  static Future<DeviceNotificationCenter> create({required void Function(NotificationAnswer answer) onAnswer}) async {
    tz_data.initializeTimeZones();
    await _readTimeZone();
    final plugin = FlutterLocalNotificationsPlugin();
    await _initialize(
      plugin,
      onAnswer,
      const DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      if (launch!.notificationResponse case final response?) onAnswer(_answer(response));
    }
    return DeviceNotificationCenter._(plugin, onAnswer);
  }

  static NotificationAnswer _answer(NotificationResponse response) =>
      NotificationAnswer(action: response.actionId ?? '', info: _info(response.payload));

  static DarwinInitializationSettings _darwinWithActions() {
    return DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          NotificationCategories.adjustable,
          actions: [
            DarwinNotificationAction.plain(NotificationCategories.doneAction, tr('Erledigt')),
            DarwinNotificationAction.plain(
              NotificationCategories.moveAction,
              tr('Verschieben …'),
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              NotificationCategories.skipAction,
              tr('Diese Woche auslassen'),
              // Ohne `foreground` startet iOS dafür nur eine Hintergrund-Engine, in der die App nicht läuft.
              options: {DarwinNotificationActionOption.destructive, DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
        DarwinNotificationCategory(
          NotificationCategories.plain,
          actions: [DarwinNotificationAction.plain(NotificationCategories.doneAction, tr('Erledigt'))],
        ),
        const DarwinNotificationCategory(NotificationCategories.planning),
      ],
    );
  }

  static Future<void> _initialize(
    FlutterLocalNotificationsPlugin plugin,
    void Function(NotificationAnswer answer) onAnswer,
    DarwinInitializationSettings darwin,
  ) => plugin.initialize(
    settings: InitializationSettings(
      android: const AndroidInitializationSettings('@drawable/ic_notification'),
      iOS: darwin,
    ),
    onDidReceiveNotificationResponse: (response) => onAnswer(_answer(response)),
  );

  @override
  Future<void> updateLanguage() => _initialize(_plugin, _onAnswer, _darwinWithActions());

  /// Zeitzone des Geräts übernehmen; auf Reisen ändert sie sich, während die App weiterläuft.
  static Future<void> _readTimeZone() async {
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Object {
      // Unbekannte Zone: Die bisherige bleibt (Erinnerungen dann evtl. verschoben, aber vorhanden).
    }
  }

  static Map<String, String> _info(String? payload) {
    if (payload == null) return const {};
    try {
      final json = jsonDecode(payload);
      return json is Map ? {for (final MapEntry(:key, :value) in json.entries) '$key': '$value'} : const {};
    } on FormatException {
      return const {};
    }
  }

  /// Stabile Zahl zur Kennung (FNV-1a, 31 Bit).
  static int numericID(String identifier) => (fnv1a64Text(identifier) & BigInt.from(0x7fffffff)).toInt();

  @override
  Future<NotificationPermission> permission({required bool requestIfNeeded}) async {
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    var enabled = (await ios?.checkPermissions())?.isEnabled ?? await android?.areNotificationsEnabled() ?? false;
    if (enabled) return NotificationPermission.allowed;
    if (!requestIfNeeded) return NotificationPermission.unknown;
    enabled =
        await ios?.requestPermissions(alert: true, sound: true, badge: true) ??
        await android?.requestNotificationsPermission() ??
        false;
    return enabled ? NotificationPermission.allowed : NotificationPermission.denied;
  }

  @override
  Future<List<String>> pendingIdentifiers() async => [
    for (final request in await _plugin.pendingNotificationRequests()) _info(request.payload)['id'] ?? '${request.id}',
  ];

  @override
  Future<void> removePending(List<String> identifiers) async {
    for (final identifier in identifiers) {
      await _plugin.cancel(id: numericID(identifier));
    }
  }

  @override
  Future<void> removeDelivered(List<String> identifiers) => removePending(identifiers);

  Future<bool> _exactAllowed() async =>
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.canScheduleExactNotifications() ??
      false;

  @override
  Future<void> add(LocalNotification notification) async {
    await _readTimeZone();
    final day = notification.day;
    var date = tz.TZDateTime(
      tz.local,
      day.year,
      day.month,
      day.day,
      notification.hour,
      notification.minute,
      notification.second,
    );
    final now = tz.TZDateTime.now(tz.local);
    if (date.isBefore(now)) {
      // Tägliche Wiederholung: nächstes Vorkommen dieser Uhrzeit (das Plugin verlangt einen Zeitpunkt in der Zukunft).
      if (!notification.repeatsDaily) return;
      // Kalendertag weiter statt 24 Stunden: Am Tag der Zeitumstellung bleibt die Uhrzeit gleich.
      date = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day +
            (now.hour * 3600 + now.minute * 60 + now.second >=
                    notification.hour * 3600 + notification.minute * 60 + notification.second
                ? 1
                : 0),
        notification.hour,
        notification.minute,
        notification.second,
      );
    }
    await _plugin.zonedSchedule(
      id: numericID(notification.id),
      scheduledDate: date,
      title: notification.title,
      body: notification.body,
      payload: jsonEncode({'id': notification.id, ...notification.info}),
      notificationDetails: NotificationDetails(
        android: _channel,
        iOS: DarwinNotificationDetails(
          categoryIdentifier: notification.category,
          presentSound: !notification.silent,
          sound: notification.silent ? null : notification.soundFile,
        ),
      ),
      matchDateTimeComponents: notification.repeatsDaily ? DateTimeComponents.time : null,
      // Ohne die Erlaubnis für genaue Wecker (Store-Ausgabe, abschaltbar) lieber etwas ungenau als gar nicht.
      androidScheduleMode: notification.exact && await _exactAllowed()
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}

/// Mitteilungszentrale im Arbeitsspeicher (Tests).
final class FakeNotificationCenter implements NotificationCenterBridge {
  FakeNotificationCenter({this.granted = true});

  bool granted;
  bool asked = false;
  final Map<String, LocalNotification> pending = {};
  final List<String> removedDelivered = [];

  @override
  Future<NotificationPermission> permission({required bool requestIfNeeded}) async {
    if (granted) return NotificationPermission.allowed;
    if (!requestIfNeeded) return NotificationPermission.unknown;
    asked = true;
    return NotificationPermission.denied;
  }

  @override
  Future<List<String>> pendingIdentifiers() async => pending.keys.toList();

  @override
  Future<void> removePending(List<String> identifiers) async => identifiers.forEach(pending.remove);

  @override
  Future<void> removeDelivered(List<String> identifiers) async => removedDelivered.addAll(identifiers);

  @override
  Future<void> add(LocalNotification notification) async => pending[notification.id] = notification;

  /// Sofort gezeigte Mitteilungen (Kennung, Titel, Text).
  final List<(String, String, String)> shown = [];

  @override
  Future<void> showNow({required String id, required String title, required String body}) async =>
      shown.add((id, title, body));

  final List<AppLanguage> languages = [];

  @override
  Future<void> updateLanguage() async => languages.add(L10n.language);
}
