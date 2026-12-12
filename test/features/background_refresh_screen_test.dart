// „Im Hintergrund“ unter Datenquellen: letzter Hintergrundlauf und die Anleitung „Morgens aktualisieren“ für iOS
// (Kurzbefehl als Automation zur Aufstehzeit plus eine halbe Stunde) und Android (Morgenabruf, Akku).
import 'dart:async';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/background_refresh_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> start(WidgetTester tester, {Future<void> Function(ProviderContainer)? prepare}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final widget = await tester.runAsync(() async {
      final widget = await app(onboarded: true) as UncontrolledProviderScope;
      await prepare?.call(widget.container);
      return widget;
    });
    await tester.pumpWidget(widget!);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return widget.container;
  }

  /// Abschnitte in einer Liste, ganze Seiten ([page]) direkt.
  Future<void> open(WidgetTester tester, Widget child, {bool page = false}) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(
        MaterialPageRoute<void>(
          builder: (_) => page ? child : Scaffold(body: ListView(children: [child])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ohne Hintergrundlauf „noch nie“, iOS öffnet die Anleitung mit der Uhrzeit', (tester) async {
    final container = await start(tester);
    container.read(coachSettingsProvider).sleep = container.read(coachSettingsProvider).sleep
      ..wakeHour = 6
      ..wakeMinute = 45;
    await open(tester, const BackgroundRefreshSection(ios: true));
    expect(find.text('noch nie'), findsOneWidget);
    expect(find.textContaining('Kurzbefehl „Daten aktualisieren“'), findsOneWidget);
    await tester.tap(find.text('Morgens automatisch aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.text('Morgens aktualisieren'), findsOneWidget);
    // Aufstehzeit 6:45 plus eine halbe Stunde.
    expect(find.textContaining('7:15 Uhr, täglich'), findsOneWidget);
    expect(find.textContaining('„Daten aktualisieren“ wählen'), findsOneWidget);
    expect(find.text('Kurzbefehle öffnen'), findsOneWidget);
    expect(find.textContaining('zweite Automation um'), findsNothing);
  });

  testWidgets('freie Tage: zweite Automation mit eigener Uhrzeit', (tester) async {
    final container = await start(tester);
    container.read(coachSettingsProvider).sleep = container.read(coachSettingsProvider).sleep
      ..usesFreeDayTime = true
      ..freeWakeHour = 8
      ..freeWakeMinute = 30;
    await open(tester, const BackgroundRefreshGuideScreen(ios: true), page: true);
    expect(find.textContaining('zweite Automation um 9:00 Uhr'), findsOneWidget);
  });

  testWidgets('letzter Hintergrundlauf und Android-Anleitung', (tester) async {
    await start(
      tester,
      prepare: (container) => container
          .read(settingsStoreProvider)
          .setDate(SettingsKeys.backgroundRun, DateTime.now().subtract(const Duration(hours: 3))),
    );
    await open(tester, const BackgroundRefreshSection(ios: false));
    expect(find.text('vor 3 Stunden'), findsOneWidget);
    expect(find.text('Kurz nach der Aufstehzeit'), findsOneWidget);
    await tester.tap(find.text('Morgens automatisch aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kurz nach deiner Aufstehzeit'), findsOneWidget);
    expect(find.text('Akku nicht einschränken'), findsOneWidget);
    expect(find.text('Kurzbefehle öffnen'), findsNothing);
  });
}
