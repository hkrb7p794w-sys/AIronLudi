import 'dart:async';
import 'dart:ui';

import 'package:coach_core/coach_core.dart' show AppLanguage, L10n;
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/bootstrap.dart';
import 'app/user_scope.dart';
import 'app/user_session.dart';
import 'data/users/user_storage.dart';
import 'features/settings/legal_screen.dart';
import 'platform/notifications.dart';
import 'services/background/background_refresh.dart';
import 'services/gym/rest_alarm.dart';
import 'services/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerThirdPartyLicenses();
  // Datums- und Zahlenformate auf Deutsch (wie die iPhone-App).
  await initializeDateFormatting('de_DE');
  await initializeDateFormatting(AppLanguage.english.locale);
  await initializeDateFormatting(L10n.americanLocale);
  // Mitteilungen: Antworten (Antippen, Aktionen) gehen an die Erinnerungen; was vor dem Start eintrifft (App über
  // eine Mitteilung geöffnet), wird nachgereicht.
  UserSession? session;
  final early = <NotificationAnswer>[];
  void answer(NotificationAnswer value) {
    // Immer an den Container des aktiven Benutzers (nach einem Wechsel ist es der neue).
    final current = session;
    current == null || current.isSwitching
        ? early.add(value)
        : current.container.read(reminderServiceProvider).handle(value);
  }

  // Fehler, die sonst spurlos verschwänden (Widgets, nicht abgefangene `unawaited`-Aufrufe): ins Fehlerprotokoll des
  // aktiven Benutzers (Ich › Technik › Diagnose). Die Standardbehandlung (Konsole) bleibt.
  void logError(Object error, StackTrace? stack, String context) {
    final current = session;
    if (current == null || current.isSwitching) return;
    try {
      current.container.read(errorLogProvider).record(error, stack, context: context);
    } on Object {
      // Vor dem ersten Container oder beim Benutzerwechsel: nicht protokollieren.
    }
  }

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    // Stille Fehler (z. B. ein Bild, das nicht lädt) gehören nicht ins Protokoll.
    if (details.silent) return;
    logError(details.exception, details.stack, [details.library, details.context?.toDescription()].nonNulls.join(': '));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    logError(error, stack, 'Nicht abgefangen');
    return false;
  };
  final center = await DeviceNotificationCenter.create(onAnswer: answer)
      .then<NotificationCenterBridge?>((center) => center, onError: (Object _) => null);
  unawaited(AssetRestSoundPlayer.installNotificationSounds());
  // Benutzer des Geräts: Verzeichnis laden, Container des aktiven Benutzers öffnen.
  final folders = await deviceFolders();
  final store = UserDirectoryStore(folders.support);
  session = UserSession(
    directory: await store.load(),
    store: store,
    folders: folders,
    notificationCenter: center,
    open: (user, session) => createAppContainer(notificationCenter: center, user: user, session: session),
  );
  await session.start();
  // Hintergrundabruf (BGAppRefreshTask bzw. WorkManager): neue Nacht- und Tageswerte, auch für die Widgets.
  await BackgroundRefresh.initialize();
  early.forEach(answer);
  runApp(UserScope(session: session));
}
