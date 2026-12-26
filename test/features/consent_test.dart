// Einwilligungen der Store-Ausgabe: erster Bildschirm, Frage vor der ersten KI-Anfrage, Widerruf. Die private App fragt
// nie.
import 'package:aironludi/app/edition.dart';
import 'package:aironludi/features/onboarding/consent_views.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/reminders/bedtime_reminder.dart';
import 'package:aironludi/services/reminders/reminder_service.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/services/store/usage_statistics_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  late FakeNotificationCenter center;
  setUp(() => center = FakeNotificationCenter());

  Future<ProviderContainer> start(
    WidgetTester tester, {
    AppEdition edition = AppEdition.store,
    bool onboarded = false,
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(
        onboarded: onboarded,
        overrides: [
          editionProvider.overrideWithValue(edition),
          appStoreProvider.overrideWith((ref) => FakeStore()),
          notificationCenterProvider.overrideWithValue(center),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    return (scope as UncontrolledProviderScope).container;
  }

  bool canGoOn(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Weiter')).onPressed != null;

  testWidgets('Store: erst Einwilligung und Alter, beides leer, dann die Einrichtung', (tester) async {
    final container = await start(tester);
    expect(find.byType(ConsentScreen), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.text('Los geht’s'));
    await tester.pumpAndSettle();
    expect(canGoOn(tester), isFalse);
    final boxes = find.byType(CheckboxListTile);
    await tester.tap(boxes.first);
    await tester.pump();
    expect(canGoOn(tester), isFalse);
    await tester.tap(boxes.at(1));
    await tester.pump();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(find.text('Was trainierst du?'), findsOneWidget);
    expect(container.read(coachSettingsProvider).allowsAI, isFalse);
    expect(container.read(coachSettingsProvider).consents.has(ConsentKind.statistics), isFalse, reason: 'freiwillig');
  });

  testWidgets('Statistik: freiwilliges Häkchen am Anfang, später Schalter unter Ich', (tester) async {
    final container = await start(tester);
    await tester.tap(find.text('Los geht’s'));
    await tester.pumpAndSettle();
    final boxes = find.byType(CheckboxListTile);
    await tester.tap(boxes.at(0));
    await tester.tap(boxes.at(1));
    final optional = find.byKey(const ValueKey('einwilligung:statistik'));
    await tester.ensureVisible(optional);
    await tester.pumpAndSettle();
    await tester.tap(optional);
    await tester.pump();
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    final settings = container.read(coachSettingsProvider);
    expect(settings.statisticsSince, isNotNull);
    Navigator.of(tester.element(find.byType(Scaffold).first)).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: ListView(children: const [ConsentSettingsSection()])),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('einwilligungen:statistik')));
    await tester.pumpAndSettle();
    expect(settings.statisticsSince, isNull);
  });

  testWidgets('private App: keine Frage, KI ohne Rückfrage', (tester) async {
    final container = await start(tester, edition: AppEdition.private);
    expect(find.byType(ConsentScreen), findsNothing);
    expect(find.text('Was trainierst du?'), findsOneWidget);
    expect(container.read(aiClientProvider).hasConsent(), isTrue);
  });

  testWidgets('Widerruf der Gesundheitsdaten führt zurück und hält den Hintergrund an', (tester) async {
    final container = await start(tester, onboarded: true);
    final settings = container.read(coachSettingsProvider);
    expect(find.byType(ConsentScreen), findsNothing);
    expect(settings.isReady, isTrue);
    settings.revoke(ConsentKind.health);
    await tester.pumpAndSettle();
    expect(find.byType(ConsentScreen), findsOneWidget);
    expect(find.text('Los geht’s'), findsNothing);
    expect(settings.isReady, isFalse);
  });

  testWidgets('Ich › Allgemein: Schalter für die KI, Widerruf der Gesundheitsdaten nach Rückfrage', (tester) async {
    final container = await start(tester, onboarded: true);
    final settings = container.read(coachSettingsProvider)..grant(ConsentKind.ai);
    Navigator.of(tester.element(find.byType(Scaffold).first)).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(body: ListView(children: const [ConsentSettingsSection()])),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(settings.allowsAI, isFalse);
    const planned = ['${ReminderService.identifierPrefix}test', BedtimeReminder.identifier];
    for (final id in [...planned, 'fremd']) {
      await center.add(LocalNotification(id: id, title: '', body: '', day: CalendarDay.today(), hour: 8, minute: 0));
    }
    await tester.tap(find.text('Einwilligung widerrufen'));
    await tester.pumpAndSettle();
    expect(settings.allowsHealthData, isTrue);
    expect(center.pending.keys, containsAll(planned));
    await tester.tap(find.text('Widerrufen'));
    await tester.pumpAndSettle();
    // Auch der Morgenbericht (von Haus aus an) wird nicht neu geplant.
    expect(center.pending.keys, ['fremd']);
    expect(find.byType(ConsentScreen), findsOneWidget);
  });

  testWidgets('erste KI-Anfrage fragt einmal: Nein schickt nichts, Ja bleibt gemerkt', (tester) async {
    final container = await start(tester, onboarded: true);
    final ai = container.read(aiClientProvider);
    final errors = <Object>[];
    void ask([AITrigger trigger = AITrigger.user]) =>
        ai.run('meal_analyze', trigger: trigger).then((_) {}, onError: errors.add);

    ask(AITrigger.automatic);
    await tester.pumpAndSettle();
    expect(find.text('KI nutzen?'), findsNothing);
    expect(errors, [AIClientError.consentRequired]);

    ask();
    ask();
    await tester.pumpAndSettle();
    expect(find.text('KI nutzen?'), findsOneWidget);
    await tester.tap(find.text('Nicht jetzt'));
    await tester.pumpAndSettle();
    expect(errors, List.filled(3, AIClientError.consentRequired));

    ask();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einwilligen'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).allowsAI, isTrue);
    // Ohne eingerichteten Worker scheitert sie danach, aber nicht mehr an der Einwilligung.
    expect(errors.last, AIClientError.notConfigured);
    ask();
    await tester.pumpAndSettle();
    expect(find.text('KI nutzen?'), findsNothing);
  });
}
