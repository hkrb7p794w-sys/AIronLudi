import 'package:aironludi/app/app.dart';
import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/me/me_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<Widget> app({required bool onboarded, bool noticesRead = true, List<Override> overrides = const []}) async {
  // Deep Links: im Test ohne Plattform-Plugin, sonst meldet der Kanal eine MissingPluginException.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('com.llfbandit.app_links/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final preferences = await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions());
  final storage = await AppStorage.open(executor: NativeDatabase.memory(), secrets: InMemorySecretStore());
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(preferences),
      appStorageProvider.overrideWithValue(storage),
      midnightTimerProvider.overrideWithValue(false),
      ...overrides,
    ],
  );
  // Hinweise und Bedingungen prüft `consent_test.dart`. Vor dem ersten Lesen gespeichert, damit nichts in der Testzeit
  // stehen bleibt und die Datenbank aufhält.
  final now = DateTime.now();
  var consents = const Consents();
  if (noticesRead) consents = consents.granting(ConsentKind.notices, now);
  if (onboarded) consents = consents.granting(ConsentKind.health, now).granting(ConsentKind.terms, now);
  await container.read(settingsStoreProvider).setJson(SettingsKeys.consents, consents.toJson());
  if (onboarded) {
    container.read(coachSettingsProvider).profile = UserProfile(mode: ProfileMode.personal, onboardingDone: true);
  }
  return UncontrolledProviderScope(container: container, child: const AIronLudiApp());
}

void main() {
  testWidgets('fünf Reiter, Wechsel per Tippen', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();

    Finder tabLabel(String label) => find.descendant(of: find.byType(LiquidTabBar), matching: find.text(label));
    for (final label in ['Heute', 'Training', 'Verlauf', 'Ernährung', 'Ich']) {
      expect(tabLabel(label), findsOneWidget);
    }
    await tester.tap(tabLabel('Ernährung'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Ernährung')), findsOneWidget);
  });

  testWidgets('erster Start: Einrichtungsassistent, Weiter erst mit Sportart', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: false)) as Widget);
    await tester.pumpAndSettle();
    expect(find.text('Was trainierst du?'), findsOneWidget);
    expect(find.text('Sicherung einspielen'), findsOneWidget);
    final next = find.widgetWithText(FilledButton, 'Weiter');
    // Wie in Swift sind Laufen und Krafttraining vorausgewählt; ohne Sportart geht es nicht weiter.
    await tester.tap(find.text('Laufen'));
    await tester.tap(find.text('Krafttraining'));
    await tester.pump();
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.tap(find.text('Laufen'));
    await tester.pump();
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Was ist dein Ziel?'), findsOneWidget);
  });

  testWidgets('Einstellungen über das Zahnrad, Bereich Allgemein', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    // Einstellungen liegen im Reiter „Ich“ (vorher Zahnrad auf „Heute“).
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    expect(find.byType(MeScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Ziele & Prioritäten'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Ziele & Prioritäten'), findsOneWidget);
    // Über den Bereichen steht der Kontoabschnitt.
    await tester.scrollUntilVisible(find.text('Allgemein'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Allgemein'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allgemein'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Nur Einordnungen (empfohlen)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Nur Einordnungen (empfohlen)'), findsOneWidget);
  });

  testWidgets('Ich › Ernährung: Erinnerung ans Frühstück einschalten', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    // Einstellungen liegen im Reiter „Ich“ (vorher Zahnrad auf „Heute“).
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    final nutritionRow = find.widgetWithText(ListTile, 'Ernährung');
    await tester.scrollUntilVisible(
      nutritionRow,
      200,
      scrollable: find.descendant(of: find.byType(MeScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(nutritionRow);
    await tester.pumpAndSettle();
    await tester.tap(nutritionRow);
    await tester.pumpAndSettle();
    final breakfast = find.widgetWithText(SwitchListTile, 'Frühstück');
    await tester.dragUntilVisible(breakfast, find.byType(ListView).last, const Offset(0, -200));
    await tester.ensureVisible(breakfast);
    await tester.pumpAndSettle();
    await tester.tap(breakfast);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).last));
    expect(container.read(coachSettingsProvider).reminders.meals.breakfast.enabled, isTrue);
    expect(find.text('Uhrzeit'), findsOneWidget);
  });
}
