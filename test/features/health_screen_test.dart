// Gesundheitsbereich: Widgets mit eigenem Bereich, Verlauf, Anpassen, Morning Report.
import 'dart:async';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/health/body_battery_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/tokens.dart';
import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/inter_font.dart';

void _expectWholeWords(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  var offset = 0;
  for (final word in text.split(' ')) {
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: offset, extentOffset: offset + word.length));
    expect({for (final box in boxes) box.top.round()}, hasLength(1), reason: '„$word“ bricht');
    offset += word.length + 1;
  }
}

Future<void> _pumpRow(WidgetTester tester, String title, {double width = 320, double scale = 1}) async {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          children: [
            for (final metric in MorningMetric.values.where((metric) => metric.title == title))
              MorningReportRow(
                item: MorningItem(metric: metric, value: '6 h 12 min', status: MorningStatus.normal, note: 'Üblich.'),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<ProviderContainer> _openWithDays(
  WidgetTester tester,
  Widget screen,
  DailyMetrics Function(CalendarDay day, int offset) build, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width * 3, 12000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  final today = CalendarDay.today();
  for (var offset = 0; offset < 12; offset++) {
    unawaited(container.read(metricsRepositoryProvider).merge(build(today.adding(-offset), offset)));
  }
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Gesundheit: Widgets, Verlauf, Anpassen, Morgenbericht', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final today = CalendarDay.today();
    final metrics = container.read(metricsRepositoryProvider);
    for (var offset = 0; offset < 12; offset++) {
      unawaited(
        metrics.merge(
          DailyMetrics(today.adding(-offset))
            ..restingHeartRate = 50 + (offset % 3).toDouble()
            ..hrvWeeklyAverage = 60
            ..hrvLastNightAverage = 58 + (offset % 4).toDouble()
            ..sleepSeconds = 7.5 * 3600
            ..steps = 8000 + offset * 100,
        ),
      );
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Verlauf')));
    await tester.pumpAndSettle();
    // Auswertungen (früher Reiter Training) liegen im Reiter Verlauf.
    await tester.tap(find.byTooltip('Auswertungen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gesundheit'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();

    expect(find.byType(HealthScreen), findsOneWidget);
    expect(find.byType(HealthWidgetCard), findsWidgets);
    expect(find.text('Ruhepuls'), findsOneWidget);
    final missing = find.textContaining('Ohne Daten in den letzten 30 Tagen');
    await tester.scrollUntilVisible(missing, 300, scrollable: find.byType(Scrollable).first);
    expect(missing, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Ruhepuls'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ruhepuls'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthMetricDetail), findsOneWidget);
    expect(find.text('12 von 30'), findsOneWidget);
    await tester.tap(find.text('90 Tage'));
    await tester.pumpAndSettle();
    expect(find.text('12 von 90'), findsOneWidget);
    Navigator.of(tester.element(find.byType(HealthMetricDetail))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Anpassen'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthDashboardEditor), findsOneWidget);
    final settings = container.read(coachSettingsProvider);
    await tester.tap(find.byTooltip('Ausblenden').first);
    await tester.pumpAndSettle();
    expect(settings.healthDashboard.entries.first.hidden, isTrue);
    await tester.scrollUntilVisible(
      find.text('Standard wiederherstellen'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Standard wiederherstellen'));
    await tester.pumpAndSettle();
    expect(settings.healthDashboard.entries.first.hidden, isFalse);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byType(MorningReportHeader), -300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MorningReportHeader));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(MorningReportScreen), findsOneWidget);
    expect(find.text('WERTE DER NACHT'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Morgenbericht: Wert steht rechtsbündig neben der Beschriftung', (tester) async {
    await _pumpRow(tester, 'HRV', width: 400);
    final wrap = find.ancestor(of: find.text('HRV'), matching: find.byType(Wrap));
    expect(tester.getTopRight(find.text('6 h 12 min')).dx, moreOrLessEquals(tester.getTopRight(wrap).dx, epsilon: 1));
    expect(
      tester.getCenter(find.text('6 h 12 min')).dy,
      moreOrLessEquals(tester.getCenter(find.text('HRV')).dy, epsilon: 2),
    );
  });

  testWidgets('Morgenbericht: große Schrift bei 320 pt stellt den Wert darunter, kein Wort bricht', (tester) async {
    for (final metric in MorningMetric.values) {
      await _pumpRow(tester, metric.title, scale: 2);
      _expectWholeWords(tester, metric.title);
      expect(tester.takeException(), isNull);
    }
    await _pumpRow(tester, 'Schlafdauer', scale: 2);
    expect(
      tester.getTopLeft(find.text('6 h 12 min')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Schlafdauer')).dy),
    );
  });

  testWidgets('Body Battery: Gitterlinien liegen auf den Achsenwerten', (tester) async {
    await _openWithDays(
      tester,
      const BodyBatteryScreen(),
      (day, offset) => DailyMetrics(day)
        ..bodyBatteryHigh = 85
        ..bodyBatteryLow = 20
        ..bodyBatteryAtWake = 70,
    );
    final chart = find.byType(BarChart);
    final data = tester.widget<BarChart>(chart).data;
    final interval = data.gridData.horizontalInterval;
    expect(interval, data.titlesData.leftTitles.sideTitles.interval);
    final rect = tester.getRect(chart);
    for (var value = 0.0; value <= 100; value += interval!) {
      final label = find.descendant(of: chart, matching: find.text('${value.toInt()}'));
      expect(tester.getCenter(label).dy, moreOrLessEquals(rect.bottom - value / 100 * rect.height, epsilon: 2));
    }
  });

  testWidgets('Gesundheit: „unter deinem Bereich“ in der Textrolle mit ausreichendem Kontrast', (tester) async {
    await _openWithDays(
      tester,
      const HealthScreen(),
      (day, offset) => DailyMetrics(day)..sleepSeconds = (offset == 0 ? 5 : 8 - offset % 2 * 0.2) * 3600,
    );
    final caption = find.textContaining('unter deinem Bereich');
    final color = tester.widget<Text>(caption).style!.color!;
    expect(color, AppColors.of(tester.element(caption)).cautionText);
    expect((1.05) / (color.computeLuminance() + 0.05), greaterThanOrEqualTo(4.5));
  });
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('Gesundheit bei 320 pt und Schrift $scale: Einordnung vollständig, Titel ohne Umbruch im Wort', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(loadInter);
      final container = await _openWithDays(
        tester,
        const HealthScreen(),
        (day, offset) => DailyMetrics(day)
          ..sleepSeconds = (offset == 0 ? 5 : 8 - offset % 2 * 0.2) * 3600
          ..trainingReadiness = 60
          ..acuteLoad = 300,
        width: 320,
      );
      container.read(coachSettingsProvider).healthDashboard = HealthDashboard(
        entries: [
          for (final kind in [HealthWidget.sleep, HealthWidget.trainingLoad, HealthWidget.readiness])
            HealthDashboardEntry(kind: kind),
        ],
      );
      await tester.pumpAndSettle();
      final caption = find.textContaining('unter deinem Bereich');
      expect(tester.widget<Text>(caption).maxLines, isNull);
      for (final title in [HealthWidget.trainingLoad.title, HealthWidget.readiness.title]) {
        _expectWholeWords(tester, title);
      }
    });
  }

  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3), (375.0, 1.0), (375.0, 1.3)]) {
    testWidgets('Gesundheit bei $width pt und Schrift $scale: zwei Spalten, Titel verkleinert statt umbrochen', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(loadInter);
      final container = await _openWithDays(
        tester,
        const HealthScreen(),
        (day, offset) => DailyMetrics(day)
          ..sleepSeconds = (offset == 0 ? 5 : 8 - offset % 2 * 0.2) * 3600
          ..trainingReadiness = 60,
        width: width,
      );
      container.read(coachSettingsProvider).healthDashboard = HealthDashboard(
        entries: [
          for (final kind in [HealthWidget.sleep, HealthWidget.readiness]) HealthDashboardEntry(kind: kind),
        ],
      );
      await tester.pumpAndSettle();
      final cards = find.byType(HealthWidgetCard);
      expect(tester.getTopLeft(cards.at(0)).dy, tester.getTopLeft(cards.at(1)).dy);
      final title = find.text(HealthWidget.readiness.title);
      _expectWholeWords(tester, HealthWidget.readiness.title);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.textScaler.scale(paragraph.text.style!.fontSize!), greaterThanOrEqualTo(12));
      expect(paragraph.didExceedMaxLines, isFalse);
    });
  }

  testWidgets('Gesundheit: Das graue Band liegt innerhalb der Verlaufslinie', (tester) async {
    await _openWithDays(
      tester,
      const HealthScreen(),
      (day, offset) => DailyMetrics(day)..sleepSeconds = (offset == 0 ? 8 : 6 + offset % 2) * 3600,
    );
    final chart = find.descendant(of: find.byType(HealthWidgetCard), matching: find.byType(LineChart)).first;
    final data = tester.widget<LineChart>(chart).data;
    final band = data.rangeAnnotations.horizontalRangeAnnotations.single;
    expect(data.minY, lessThanOrEqualTo(band.y1));
    expect(data.maxY, greaterThanOrEqualTo(band.y2));
  });
}
