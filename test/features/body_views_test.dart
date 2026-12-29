// Körpermaße, Supplemente (samt Zeile auf „Heute“) und Atemübung.
import 'dart:async';

import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/features/health/breathing_screen.dart';
import 'package:aironludi/features/nutrition/body_measures_screen.dart';
import 'package:aironludi/features/nutrition/supplements_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

final class _SetDay extends CurrentDay {
  _SetDay(this.day);

  final CalendarDay day;

  @override
  CalendarDay build() => day;

  void show(CalendarDay day) => state = day;
}

void main() {
  late ProviderContainer container;
  final today = CalendarDay.today();

  Future<void> open(WidgetTester tester, Widget screen, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('Supplement hinzufügen, auf „Heute“ abhaken', (tester) async {
    await open(tester, const SupplementsScreen());
    await tester.tap(find.text('Kreatin'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kreatin bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('supplement:menge')), '5 g');
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    expect(find.text('5 g · 0 von 7 Tagen'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

    final tile = find.descendant(
      of: find.byKey(const ValueKey('supplement:creatine')),
      matching: find.byType(ListTile),
    );
    expect(find.byType(Checkbox), findsNothing);
    expect(tester.getSemantics(tile).value, 'nicht abgehakt');
    await tester.tapAt(tester.getRect(tile).centerRight - const Offset(8, 0));
    await tester.pumpAndSettle();
    expect(find.descendant(of: tile, matching: find.byIcon(Icons.check_circle)), findsOneWidget);
    expect(tester.getSemantics(tile).value, 'abgehakt');
    expect(container.read(coachSettingsProvider).supplements.isTaken('creatine', today), isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).supplements.isTaken('creatine', today), isFalse);

    tester.view.physicalSize = const Size(1170, 9000);
    Navigator.of(tester.element(find.byType(SupplementsScreen))).pop();
    for (var round = 0; round < 3; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
    }
    final row = find.byKey(const ValueKey('heute:supplement:creatine'));
    await tester.ensureVisible(row);
    expect(find.descendant(of: row, matching: find.byIcon(Icons.radio_button_unchecked)), findsOneWidget);
    expect(tester.getSemantics(row).value, 'nicht abgehakt');
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(container.read(coachSettingsProvider).supplements.isTaken('creatine', today), isTrue);
  });

  testWidgets('Körpermaß eintragen, Unmögliches wird abgelehnt, Löschen lässt sich zurücknehmen', (tester) async {
    await open(tester, const BodyMeasuresScreen());
    await tester.tap(find.byKey(const ValueKey('mass:waist')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('mass:eingabe'));
    await tester.enterText(field, '845');
    await tester.pumpAndSettle();
    expect(find.textContaining('Bitte 10'), findsOneWidget);
    await tester.enterText(field, '84,5');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mass:eintragen')));
    await tester.pumpAndSettle();
    double? waist() => container.read(coachSettingsProvider).bodyMeasures.latest(BodyMeasure.waist)?.centimeters;
    expect(waist(), 84.5);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(waist(), isNull);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(waist(), 84.5);
  });

  testWidgets('Atemübung führt durch die Phasen, endet von selbst und beantwortet die Gewohnheit', (tester) async {
    await open(tester, const BreathingScreen(), textScale: 2);
    final settings = container.read(coachSettingsProvider);
    settings.habits = settings.habits.choosing(
      Habit.suggestions.firstWhere((habit) => habit.id == 'relaxation'),
      chosen: true,
    );
    await tester.scrollUntilVisible(find.text('1 min'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('1 min'));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('atem:starten')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('atem:starten')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Einatmen'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Ausatmen'), findsOneWidget);
    expect(settings.habits.answer('relaxation', today), isNull);
    await tester.pump(const Duration(seconds: 55));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('atem:beenden')), findsNothing);
    expect(settings.habits.answer('relaxation', today), isTrue);
  });

  testWidgets('Supplemente über Mitternacht: „Heute“ rückt mit, ein früherer Tag bleibt', (tester) async {
    final evening = CalendarDay(2026, 10, 23);
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(onboarded: true, overrides: [currentDayProvider.overrideWith(() => _SetDay(evening))]),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final settings = container.read(coachSettingsProvider);
    settings.supplements = settings.supplements.saving(Supplement.suggestions.first);
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SupplementsScreen())));
    await tester.pumpAndSettle();
    void midnight(CalendarDay day) => (container.read(currentDayProvider.notifier) as _SetDay).show(day);
    final tile = find.descendant(
      of: find.byType(SupplementsScreen),
      matching: find.text(Supplement.suggestions.first.name),
    );
    final id = Supplement.suggestions.first.id;

    midnight(evening.adding(1));
    await tester.pumpAndSettle();
    expect(find.text('Heute'), findsWidgets);
    await tester.tap(tile.first);
    await tester.pumpAndSettle();
    expect(settings.supplements.isTaken(id, evening.adding(1)), isTrue);
    expect(settings.supplements.isTaken(id, evening), isFalse);

    await tester.tap(find.byTooltip('Tag davor'));
    await tester.pumpAndSettle();
    midnight(evening.adding(2));
    await tester.pumpAndSettle();
    expect(find.text(GermanFormat.date(evening)), findsOneWidget);
    await tester.tap(tile.first);
    await tester.pumpAndSettle();
    expect(settings.supplements.isTaken(id, evening), isTrue);
  });
}
