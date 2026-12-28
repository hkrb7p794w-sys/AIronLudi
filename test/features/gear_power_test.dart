// Schuhe & Räder (anlegen, Hinweis, wechseln, Zuordnung) und die Rad-Leistungskurve.
import 'dart:async';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/activities/activity_detail_screen.dart';
import 'package:aironludi/features/gear/gear_screen.dart';
import 'package:aironludi/features/training/power_curve_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

/// Datenbank (echte Zeit) und Oberfläche wechseln sich ab.
Future<void> _settle(WidgetTester tester) async {
  for (var round = 0; round < 3; round++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late ProviderContainer container;

  Future<void> start(WidgetTester tester, {double textScale = 1, List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await _settle(tester);
  }

  final today = CalendarDay.today();
  GarminActivity activity(int id, String type, double kilometers, {double? power}) => GarminActivity(id)
    ..name = 'Einheit $id'
    ..typeKey = type
    ..startLocal = '${today.iso} 08:00:00'
    ..durationSeconds = 3600
    ..distanceMeters = kilometers * 1000
    ..averagePower = power;

  testWidgets('Schuh anlegen, Hinweis zum Wechsel, wechseln', (tester) async {
    await start(tester);
    unawaited(container.read(activityRepositoryProvider).upsert(activity(-11, 'running', 12)));
    await push(tester, const GearScreen());
    await tester.tap(find.byKey(const ValueKey('material:schuh')));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('material:sichern'));
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('material:name')), 'Pegasus');
    await tester.enterText(find.byKey(const ValueKey('material:vorher')), '690,5');
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('703 km von 700 km'), findsOneWidget);
    expect(find.text('Standard · Wechsel fällig'), findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.tap(find.text('Pegasus'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('material:gewechselt')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('material:gewechselt')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Gewechselt'));
    await tester.pumpAndSettle();
    final gear = container.read(coachSettingsProvider).gear;
    expect([for (final item in gear.items) item.isActive], [false, true]);
    expect(find.text('ABGELEGT'), findsOneWidget);
  });

  testWidgets('Aktivität: anderes Rad wählen; ohne Material keine Zeile', (tester) async {
    await start(tester);
    final ride = activity(-12, 'cycling', 50);
    await push(tester, ActivityDetailScreen(activity: ride));
    expect(find.byKey(const ValueKey('aktivitaet:material')), findsNothing);
    final settings = container.read(coachSettingsProvider);
    settings.gear = GearLibrary(
      items: [
        GearItem(id: 'a', kind: GearKind.bike, name: 'Rennrad', start: today, isDefault: true),
        GearItem(id: 'b', kind: GearKind.bike, name: 'Gravelbike', start: today),
      ],
    );
    await _settle(tester);
    final row = find.byKey(const ValueKey('aktivitaet:material'));
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Rennrad'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gravelbike'));
    await tester.pumpAndSettle();
    expect(settings.gear.kilometers([ride]), {'a': 0, 'b': 50});
    settings.reload();
    expect(settings.gear.assignments, {'-12': 'b'});
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Leistungskurve: leer, dann Bestwerte (Schrift ×$scale)', (tester) async {
      await start(tester, textScale: scale);
      await push(tester, const PowerCurveScreen());
      expect(find.text('Noch keine Fahrt mit Watt'), findsOneWidget);
      Navigator.of(tester.element(find.byType(PowerCurveScreen))).pop();
      await tester.pumpAndSettle();

      final ride = activity(77, 'cycling', 30, power: 200);
      final records = [
        for (var second = 0; second < 400; second++)
          FitRecord(timestamp: second.toDouble(), power: second < 20 ? 640 : 210),
      ];
      container.read(garminSyncServiceProvider).reportStore.save({
        77: ActivityReportBuilder.build(ride, FitActivity(records: records)),
      }, today: today);
      unawaited(container.read(activityRepositoryProvider).upsert(ride));
      await push(tester, const PowerCurveScreen());
      expect(find.text('5 s: 640 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('Leistungskurve: 5 s 640 Watt')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('5 min: 239 W'), 200, scrollable: find.byType(Scrollable).first);
    });
  }

  testWidgets('Schuhe & Räder: Ladefehler mit „Erneut versuchen“, Teile abgelegter Räder unter „Abgelegt“', (
    tester,
  ) async {
    final database = CoachDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await start(tester, overrides: [activityRepositoryProvider.overrideWithValue(ActivityRepository(database))]);
    container.read(coachSettingsProvider).gear = GearLibrary(
      items: [
        GearItem(id: 'rad', name: 'Altes Rad', kind: GearKind.bike, start: today, end: today),
        GearItem(
          id: 'kette',
          name: 'Kette vom alten Rad',
          kind: GearKind.chain,
          start: today,
          bikeID: 'rad',
          startKilometers: 5000,
          limitKilometers: 3000,
        ),
      ],
    );
    await tester.runAsync(() => database.customStatement('ALTER TABLE activity_records RENAME TO weg'));
    await push(tester, const GearScreen());
    expect(find.text('Kilometer nicht geladen'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.runAsync(() => database.customStatement('ALTER TABLE weg RENAME TO activity_records'));
    await tester.tap(find.text('Erneut versuchen'));
    await _settle(tester);
    expect(find.text('Kilometer nicht geladen'), findsNothing);
    final retired = find.ancestor(of: find.text('ABGELEGT'), matching: find.byType(FormSection));
    expect(find.descendant(of: retired, matching: find.text('Kette vom alten Rad')), findsOneWidget);
    expect(find.descendant(of: retired, matching: find.text('Altes Rad')), findsOneWidget);
    expect(find.descendant(of: retired, matching: find.text('Kette · Altes Rad')), findsOneWidget);
    expect(find.textContaining('Wechsel fällig'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(dueGear(container.read(coachSettingsProvider).gear, const []), isEmpty);
  });
}
