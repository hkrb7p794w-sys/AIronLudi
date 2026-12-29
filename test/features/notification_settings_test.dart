// Ich › Mitteilungen: jede Mitteilung einzeln schaltbar, Änderungen wirken sofort auf schon Geplantes.
import 'dart:async';

import 'package:aironludi/app/language.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/notification_settings_screen.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/gym/rest_alarm.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/reminders/bedtime_reminder.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester,
    FakeNotificationCenter center, {
    bool offersEnglish = false,
  }) async {
    tester.view.physicalSize = const Size(1170, 9000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          notificationCenterProvider.overrideWithValue(center),
          offersEnglishProvider.overrideWithValue(offersEnglish),
        ],
      ),
    ) as UncontrolledProviderScope;
    // Der Saisonplan zeigt alle Mitteilungen, auch die Schwimm-Ausrüstung.
    root.container.read(coachSettingsProvider).profile = UserProfile(mode: ProfileMode.season, onboardingDone: true);
    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const NotificationSettingsScreen())),
    );
    await tester.pumpAndSettle();
    return root.container;
  }

  Future<void> settle(WidgetTester tester) async {
    // Mehrmals: Datenbank (echte Zeit) und Oberfläche (Testzeit) wechseln sich ab.
    for (var step = 0; step < 6; step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('jeder Schalter ändert genau seine Mitteilung', (tester) async {
    final container = await open(tester, FakeNotificationCenter());
    final settings = container.read(coachSettingsProvider);
    const switches = {
      'An Trainingstagen erinnern': 'enabled',
      'Sonntags „Nächste Woche planen“': 'weekPlanning',
      'Ausrüstung am Vorabend (18 Uhr)': 'equipment',
      'An den FTP-Test erinnern': 'ftpRetest',
      'Pause vorbei': 'restOver',
      'Event in AIronQuads': 'squadEvent',
      'Abseits der Route': 'offRoute',
      'Ziel der Route erreicht': 'routeArrival',
      'Morgens um 8 Uhr Morgenbericht': 'morningReport',
      'Abends um 20 Uhr „Tag auswerten“': 'nutritionReview',
      'Mahlzeit nachgetragen': 'loggedMeal',
      'Neue Wochenanalyse': 'weeklyAnalysis',
    };
    for (final MapEntry(key: title, value: key) in switches.entries) {
      final before = settings.reminders.toJson();
      await tester.tap(find.widgetWithText(SwitchListTile, title));
      await tester.pumpAndSettle();
      final after = settings.reminders.toJson();
      expect(
        [
          for (final name in before.keys)
            if ('${before[name]}' != '${after[name]}') name,
        ],
        [key],
        reason: title,
      );
      expect(after[key], !(before[key]! as bool), reason: title);
    }
    for (final category in MealReminderSettings.categories) {
      await tester.tap(find.widgetWithText(SwitchListTile, category.label));
      await tester.pumpAndSettle();
      expect(settings.reminders.meals[category]?.enabled, isTrue);
    }
    await tester.tap(find.byKey(const ValueKey('mitteilung:schlafenszeit')));
    await tester.pumpAndSettle();
    expect(settings.sleep.reminder, isTrue);
    // Live-Aktivitäten stehen auf derselben Seite.
    expect(find.widgetWithText(SwitchListTile, 'Gym-Einheit'), findsOneWidget);
    expect(find.byKey(const ValueKey('sperrbildschirm:fahrt')), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Ernährung'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('Abschalten entfernt schon Geplantes sofort', (tester) async {
    final center = FakeNotificationCenter();
    final container = await open(tester, center);
    unawaited(container.read(appModelProvider).refreshReminders());
    await settle(tester);
    bool planning() =>
        center.pending.values.any((note) => note.info['kind'] == ScheduledNoteKind.weekPlanning.rawValue);
    expect(planning(), isTrue);
    LocalNotification note(String id) =>
        LocalNotification(id: id, title: '', body: '', day: CalendarDay.today(), hour: 23, minute: 59);
    const event = '${SquadEvent.reminderPrefix}ABC234';
    await center.add(note(event));
    await center.add(note(NotificationRestAlarm.identifier));

    await tester.tap(find.widgetWithText(SwitchListTile, 'Sonntags „Nächste Woche planen“'));
    await settle(tester);
    expect(planning(), isFalse);
    expect(center.pending, contains(event));

    await tester.tap(find.widgetWithText(SwitchListTile, 'Event in AIronQuads'));
    await tester.tap(find.widgetWithText(SwitchListTile, 'Pause vorbei'));
    await settle(tester);
    expect(center.pending, isNot(contains(event)));
    expect(center.pending, isNot(contains(NotificationRestAlarm.identifier)));
  });

  testWidgets('Schlafenszeit: ohne geöffneten Schlaf-Coach geplant und wieder entfernt', (tester) async {
    final center = FakeNotificationCenter();
    final container = await open(tester, center);
    final today = CalendarDay.today();
    for (var night = 0; night < 5; night++) {
      unawaited(
        container.read(metricsRepositoryProvider).replace(DailyMetrics(today.adding(-night))..sleepSeconds = 7 * 3600),
      );
    }
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('mitteilung:schlafenszeit')));
    await settle(tester);
    expect(center.pending[BedtimeReminder.identifier]?.repeatsDaily, isTrue);
    await tester.tap(find.byKey(const ValueKey('mitteilung:schlafenszeit')));
    await settle(tester);
    expect(center.pending, isNot(contains(BedtimeReminder.identifier)));
  });

  testWidgets('im System ausgeschaltet: Hinweis mit Weg zur Erlaubnis', (tester) async {
    final center = FakeNotificationCenter(granted: false);
    await open(tester, center);
    final hint = find.byKey(const ValueKey('mitteilungen:erlauben'));
    expect(hint, findsOneWidget);
    center.granted = true;
    await tester.tap(hint);
    await settle(tester);
    expect(hint, findsNothing);
  });

  testWidgets('Sprache gewechselt: Knöpfe und geplante Mitteilungen in der neuen Sprache', (tester) async {
    final center = FakeNotificationCenter();
    final container = await open(tester, center, offersEnglish: true);
    addTearDown(() => L10n.language = AppLanguage.german);
    List<(String, String)> planning() => [
      for (final note in center.pending.values)
        if (note.info['kind'] == ScheduledNoteKind.weekPlanning.rawValue) (note.title, note.body),
    ];
    expect(center.languages, isEmpty);
    unawaited(container.read(languageProvider.notifier).select(AppLanguage.german));
    await settle(tester);
    expect(center.languages, [AppLanguage.german]);
    final german = planning();
    expect(german, isNotEmpty);
    unawaited(container.read(languageProvider.notifier).select(AppLanguage.english));
    await settle(tester);
    expect(center.languages, [AppLanguage.german, AppLanguage.english]);
    expect(planning(), [for (final (title, body) in german) (englishCatalog[title], englishCatalog[body])]);
  });

  test('„Pause vorbei“ aus: nichts geplant', () async {
    final center = FakeNotificationCenter();
    var enabled = false;
    final alarm = NotificationRestAlarm(center, enabled: () => enabled);
    final end = DateTime.now().add(const Duration(minutes: 2));
    await alarm.schedule(end);
    expect(center.pending, isEmpty);
    enabled = true;
    await alarm.schedule(end);
    expect(center.pending, contains(NotificationRestAlarm.identifier));
  });
}
