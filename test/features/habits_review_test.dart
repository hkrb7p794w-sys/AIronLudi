// Gewohnheiten (auswählen, beantworten, Vergleich, Zeile auf „Heute“) und Monats-/Jahresrückblick.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/health/breathing_screen.dart';
import 'package:aironludi/features/health/habits_screen.dart';
import 'package:aironludi/features/training/period_review_screen.dart';
import 'package:aironludi/features/training/training_pages.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  final today = CalendarDay.today();

  Future<void> start(WidgetTester tester, {double textScale = 1, double height = 2532}) async {
    tester.view.physicalSize = Size(1170, height);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  }

  Future<void> push(WidgetTester tester, Widget screen) async {
    final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)), rootNavigator: true);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await _settle(tester);
  }

  testWidgets('Gewohnheiten auswählen und beantworten; „Heute“ erinnert, solange etwas offen ist', (tester) async {
    await start(tester, height: 9000);
    await _settle(tester);
    final row = find.byKey(const ValueKey('heute:gewohnheiten'));
    expect(row, findsNothing);
    await push(tester, const HabitsScreen());
    await tester.tap(find.byKey(const ValueKey('gewohnheiten:waehlen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alkohol getrunken'));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('gewohnheiten:eigene')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('gewohnheiten:eigene')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Sauna');
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    final settings = container.read(coachSettingsProvider);
    expect([for (final habit in settings.habits.habits) habit.name], ['Alkohol getrunken', 'Sauna']);

    Navigator.of(tester.element(find.byType(HabitChoiceScreen))).pop();
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    Navigator.of(tester.element(find.byType(HabitsScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('2 Fragen offen')), findsOneWidget);

    await push(tester, const HabitsScreen());
    final alcohol = find.byKey(const ValueKey('gewohnheit:alcohol'));
    await tester.tap(find.descendant(of: alcohol, matching: find.text('Ja')));
    await tester.pumpAndSettle();
    final yesterday = today.adding(-1);
    expect(settings.habits.answer('alcohol', yesterday), isTrue);
    await tester.tap(find.descendant(of: alcohol, matching: find.text('Nein')));
    await tester.pumpAndSettle();
    expect(settings.habits.answer('alcohol', yesterday), isFalse);
    await tester.tap(find.byTooltip('Tag davor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle mit Nein'));
    await tester.pumpAndSettle();
    expect(settings.habits.open(today.adding(-2)), isEmpty);
    settings.habits = settings.habits.restNo(yesterday);
    settings.reload();
    expect(settings.habits.open(yesterday), isEmpty);
    Navigator.of(tester.element(find.byType(HabitsScreen))).pop();
    await tester.pumpAndSettle();
    expect(row, findsNothing);
  });

  testWidgets('Wochenbericht: große Schrift ohne Überlauf', (tester) async {
    await start(tester, textScale: 2);
    final week = WeeklyTotals()
      ..sessions = 7
      ..minutes = 754
      ..load = 1180
      ..averageSleepHours = 7.4
      ..averageHRV = 61.5
      ..averageRestingHeartRate = 47.3
      ..kilometers = {ActivitySport.bike: 182.4};
    final report = WeeklyReport(
      monday: today.adding(-7),
      week: week,
      previous: week,
      fitnessChange: 1.2,
      highlights: const [],
    );
    await push(tester, WeeklyReportScreen(report: report));
    expect(tester.takeException(), isNull);
    expect(find.text('Trainingszeit'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Gewohnheiten: Vergleich der Nächte (Schrift ×$scale)', (tester) async {
      await start(tester, textScale: scale);
      final settings = container.read(coachSettingsProvider);
      var log = const HabitLog(
        habits: [Habit(id: 'alcohol', name: 'Alkohol getrunken')],
      );
      final metrics = container.read(metricsRepositoryProvider);
      for (var index = 0; index < 16; index++) {
        final day = today.adding(-1 - index);
        log = log.answering('alcohol', day, index.isEven);
        unawaited(
          metrics.merge(
            DailyMetrics(day.adding(1))
              ..hrvLastNightAverage = (index.isEven ? 40 : 55) + index % 3
              ..restingHeartRate = 50 + (index % 5).toDouble(),
          ),
        );
      }
      settings.habits = log;
      await _settle(tester);
      await push(tester, const HabitsScreen());
      await tester.scrollUntilVisible(find.text('HRV'), 150, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(RegExp(r'^−1\d ms$')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Ruhepuls'), 150, scrollable: find.byType(Scrollable).first);
      expect(find.text('kein klarer\nUnterschied'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });

    testWidgets('Rückblick: Monat, Jahr, leerer Zeitraum (Schrift ×$scale)', (tester) async {
      await start(tester, textScale: scale);
      unawaited(
        container
            .read(activityRepositoryProvider)
            .upsert(
              GarminActivity(-31)
                ..name = 'Langer Lauf'
                ..typeKey = 'running'
                ..startLocal = '${today.iso} 00:10:00'
                ..durationSeconds = 5400
                ..distanceMeters = 18000,
            ),
      );
      await push(tester, const PeriodReviewScreen());
      expect(find.text(ReviewPeriod.month(today.year, today.month).title), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Trainingszeit: .*1 h 30 min')), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.scrollUntilVisible(find.text('Laufen: 18 km'), 200, scrollable: find.byType(Scrollable).first);
      await tester.drag(find.byType(ListView).last, const Offset(0, 4000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jahr'));
      await tester.pumpAndSettle();
      expect(find.text('${today.year}'), findsOneWidget);
      await tester.tap(find.byTooltip('Jahr davor'));
      await tester.pumpAndSettle();
      expect(find.text('In diesem Zeitraum ist nichts aufgezeichnet.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> background(WidgetTester tester, {required bool hidden}) async {
    for (final state
        in hidden
            ? const [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]
            : const [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  for (final covered in [false, true]) {
    final where = covered ? 'hinter einer anderen Seite' : 'im Hintergrund';
    testWidgets('Atemübung hält $where an und zählt erst nach vollem Ablauf', (tester) async {
      await start(tester);
      final settings = container.read(coachSettingsProvider);
      settings.habits = HabitLog(
        habits: [
          for (final habit in Habit.suggestions)
            if (habit.id == 'relaxation') habit,
        ],
      );
      bool? answered() => settings.habits.answer('relaxation', CalendarDay.today());
      await push(tester, const BreathingScreen());
      await tester.tap(find.text('1 min'));
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('atem:starten')), 200);
      await tester.tap(find.byKey(const ValueKey('atem:starten')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      final navigator = Navigator.of(tester.element(find.byType(BreathingScreen)));
      if (covered) {
        unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      } else {
        await background(tester, hidden: true);
      }
      await tester.pump(const Duration(minutes: 3));
      if (covered) {
        navigator.pop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      } else {
        await background(tester, hidden: false);
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Geschafft'), findsNothing);
      expect(find.byKey(const ValueKey('atem:beenden')), findsOneWidget);
      expect(answered(), isNot(true));
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('Geschafft'), findsOneWidget);
      expect(answered(), isTrue);
    });
  }
}
