// Meilen und Pfund: Umschalten in den Einstellungen, Eingaben landen metrisch im Speicher.
import 'dart:async';

import 'package:aironludi/app/language.dart';
import 'package:aironludi/features/gear/gear_screen.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/nutrition/weight_views.dart';
import 'package:aironludi/features/settings/settings_sections.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/dates.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  late ProviderContainer container;

  setUpAll(() async {
    for (final locale in ['de_DE', 'en_GB', L10n.americanLocale]) {
      await initializeDateFormatting(locale);
    }
  });
  tearDown(() {
    Units.system = UnitSystem.metric;
    L10n.language = AppLanguage.german;
    L10n.american = false;
    L10n.country = null;
  });

  Future<void> launch(WidgetTester tester, {String? country}) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(onboarded: true, overrides: [deviceCountryProvider.overrideWithValue(country)]),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  testWidgets('Einstellung: wie das Gerät, dann von Hand', (tester) async {
    await launch(tester, country: 'US');
    expect(Units.isImperial, isTrue);
    await push(
      tester,
      Scaffold(
        body: ListView(
          children: [
            const AppearanceSettingsSection(),
            Builder(builder: (_) => Text(Units.text('Lauf 10 km'))),
          ],
        ),
      ),
    );
    expect(find.text('Lauf 6,2 mi'), findsOneWidget);
    await tester.tap(find.text('Kilometer und Kilogramm'));
    await tester.pumpAndSettle();
    expect(find.text('Lauf 10 km'), findsOneWidget);
    expect(container.read(unitsProvider), UnitSystem.metric);
    await tester.tap(find.text('Meilen und Pfund'));
    await tester.pumpAndSettle();
    expect(find.text('Lauf 6,2 mi'), findsOneWidget);
  });

  testWidgets('Wägung in Pfund', (tester) async {
    await launch(tester, country: 'US');
    await push(tester, const WeightTrendScreen());
    await tester.enterText(find.widgetWithText(TextField, 'Gewicht'), '160');
    await tester.pump();
    await tester.tap(find.widgetWithText(ListTile, 'Eintragen'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).weights.single.kilograms, closeTo(72.57, 0.01));
    expect(find.textContaining('160 lb'), findsWidgets);
    expect(find.textContaining(' kg'), findsNothing);
  });

  testWidgets('Schuhe in Meilen', (tester) async {
    await launch(tester, country: 'US');
    await push(tester, const GearScreen());
    await tester.tap(find.byKey(const ValueKey('material:schuh')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('material:name')), 'Pegasus');
    await tester.enterText(find.byKey(const ValueKey('material:vorher')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('material:sichern')));
    await tester.pumpAndSettle();
    expect(find.textContaining('100 mi von 435 mi'), findsOneWidget);
    expect(container.read(coachSettingsProvider).gear.items.single.startKilometers, closeTo(160.9, 0.1));
  });

  testWidgets('Gym: Ziffernblock in Pfund, gespeichert in Kilogramm', (tester) async {
    await launch(tester, country: 'US');
    final gym = container.read(gymControllerProvider)
      ..startEmpty()
      ..addExercise(ExerciseLibrary.byID['bankdruecken']!);
    await push(tester, const ActiveWorkoutScreen());
    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Gewicht:')).first);
    await tester.pumpAndSettle();
    for (final digit in ['1', '8', '5']) {
      await tester.tap(find.text(digit).last);
    }
    await tester.pump();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(gym.active!.exercises.first.sets.first.weightKg, closeTo(83.9, 0.1));
    expect(find.textContaining('185'), findsWidgets);
    gym.cancelActive();
    await tester.pump();
  });

  test('Datum und Uhrzeit: deutsch, britisch, amerikanisch', () {
    final time = DateTime(2026, 12, 25, 18, 5);
    String format(String pattern) => dateFormat(pattern).format(time).replaceAll('\u202f', ' ');
    expect(format('EEE, d. MMM y, HH:mm'), 'Fr., 25. Dez. 2026, 18:05');
    L10n.language = AppLanguage.english;
    expect(format('EEE, d. MMM y, HH:mm'), 'Fri, 25 Dec 2026, 18:05');
    expect(format('dd.MM.yy'), '25/12/26');
    L10n.american = true;
    expect(format('EEE, d. MMM y, HH:mm'), 'Fri, Dec 25, 2026, 6:05 PM');
    expect(format('d. MMM'), 'Dec 25');
    expect(format('EEEE, d. MMMM'), 'Friday, December 25');
    expect(format('dd.MM.yy'), '12/25/26');
    expect(GermanFormat.clock(0, 5), '12:05 AM');
    expect(GermanFormat.clock(12, 0), '12:00 PM');
  });
}
