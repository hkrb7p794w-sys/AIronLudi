// Gemeinsame Diagramm-Achsen (Roast B-30): deutsches Zahlenformat, keine krummen Randwerte.
import 'dart:io';

import 'package:aironludi/features/training/training_pages.dart' show formatChange;

import 'package:aironludi/ui/chart_axes.dart';
import 'package:aironludi/ui/dates.dart';
import 'package:aironludi/ui/week_minutes_chart.dart';
import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/inter_font.dart';

const _widths = [320.0, 360.0, 375.0, 393.0, 430.0];
const _scales = [1.0, 1.3, 2.0];

bool _thinsOut(String axis) {
  final start = axis.trimLeft();
  if (start.startsWith('dayAxis(') || start.startsWith('const AxisTitles()') || start.startsWith('AxisTitles(),')) {
    return true;
  }
  final title = axis.indexOf('getTitlesWidget:');
  if (title < 0) return false;
  final body = axis.substring(title, (title + 700).clamp(0, axis.length));
  return body.contains('AxisTick(') || body.contains('AxisBarTick(') || body.contains('mondays.length > 5');
}

Future<void> _pumpChart(WidgetTester tester, Widget chart, {required double width, required double scale}) async {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 32, 8),
            child: chart is WeekMinutesChart
                ? SingleChildScrollView(child: chart)
                : SizedBox(height: 200, child: chart),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<Rect> _bottomLabels(WidgetTester tester) {
  final titles = find.byWidgetPredicate(
    (widget) => widget is SideTitleWidget && widget.meta.axisSide == AxisSide.bottom,
  );
  final labels = find.descendant(of: titles, matching: find.byType(Text));
  return [for (var i = 0; i < labels.evaluate().length; i++) tester.getRect(labels.at(i))]
    ..sort((a, b) => a.left.compareTo(b.left));
}

FlTitlesData _bottom(Widget Function(double value, TitleMeta meta) title, {double? interval}) => FlTitlesData(
  topTitles: const AxisTitles(),
  rightTitles: const AxisTitles(),
  leftTitles: valueAxis(reservedSize: 40),
  bottomTitles: AxisTitles(
    sideTitles: SideTitles(showTitles: true, reservedSize: 32, interval: interval, getTitlesWidget: title),
  ),
);

Widget _line({required double min, required double max, required FlTitlesData titles}) => LineChart(
  LineChartData(
    minX: min,
    maxX: max,
    minY: 0,
    maxY: 10,
    titlesData: titles,
    lineBarsData: [
      LineChartBarData(spots: [FlSpot(min, 1), FlSpot(max, 9)]),
    ],
  ),
);

Widget _bars(int count, String Function(int index) label) => BarChart(
  BarChartData(
    maxY: 10,
    barGroups: [
      for (var index = 0; index < count; index++)
        BarChartGroupData(x: index, barRods: [BarChartRodData(toY: 5, width: 8)]),
    ],
    titlesData: _bottom((value, meta) => AxisBarTick(meta: meta, index: value.toInt(), count: count, label: label)),
  ),
);

String _date(int days, String pattern) =>
    dateFormat(pattern).format(DateTime(2026, 12, 28).subtract(Duration(days: days)));

Map<String, Widget> _charts() {
  final day = DateTime.utc(2026, 11, 2).millisecondsSinceEpoch / Duration.millisecondsPerDay;
  return {
    for (final days in [7.0, 14.0, 28.0, 42.0, 90.0, 180.0, 365.0])
      'Zeitachse $days Tage': _line(
        min: day,
        max: day + days,
        titles: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: valueAxis(reservedSize: 40),
          bottomTitles: dayAxis(days: days, reservedSize: 32),
        ),
      ),
    'Gewicht': _line(
      min: 0,
      max: 27,
      titles: _bottom(
        (value, meta) => AxisTick(meta: meta, value: value, label: (value) => _date(27 - value.round(), 'd. MMM')),
        interval: 7,
      ),
    ),
    'Erholung': _line(
      min: day,
      max: day + 29,
      titles: _bottom(
        (value, meta) => AxisTick(meta: meta, value: value, label: (value) => '30.11.', edges: true),
        interval: 7,
      ),
    ),
    'Kilometer': _line(
      min: 0,
      max: 182.4,
      titles: _bottom(
        (value, meta) => AxisTick(meta: meta, value: value, label: (value) => '${value.round()} km'),
        interval: 20,
      ),
    ),
    'Leistungskurve': _line(
      min: 0,
      max: PowerCurve.durations.length - 1,
      titles: _bottom(
        (value, meta) =>
            AxisTick(meta: meta, value: value, label: (value) => PowerCurve.label(PowerCurve.durations[value.round()])),
        interval: 1,
      ),
    ),
    for (final count in [7, 8, 12, 14, 26, 30]) ...{
      'Wochen $count': _bars(count, (index) => _date((count - 1 - index) * 7, 'd.M.')),
      'Nächte $count': _bars(count, (index) => '${20 + index % 10}'),
    },
    'Trainingszeit': WeekMinutesChart(
      minutes: [SportMinutes(monday: CalendarDay(2026, 12, 28), sport: TrainingSport.run, minutes: 90)],
      today: CalendarDay(2026, 12, 28),
    ),
  };
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Jede Beschriftung wird je Diagramm nur einmal gemessen, neu erst bei anderer Schrift oder Sprache', (
    tester,
  ) async {
    AxisLabel.forgetWidths();
    addTearDown(() => L10n.language = AppLanguage.german);
    String german(int index) => 'Woche $index';
    String english(int index) => 'Week $index';
    await _pumpChart(tester, _bars(26, german), width: 393, scale: 1);
    expect(AxisLabel.measurements, 26);
    await _pumpChart(tester, _bars(26, german), width: 360, scale: 1);
    expect(AxisLabel.measurements, 26);
    await _pumpChart(tester, _bars(26, german), width: 360, scale: 1.2);
    await tester.pumpAndSettle();
    expect(AxisLabel.measurements, 52);
    await _pumpChart(tester, _bars(26, english), width: 360, scale: 1.2);
    expect(AxisLabel.measurements, 78);
  });

  testWidgets('Untere Achsen: Beschriftungen überlappen bei keiner Breite und Schriftgröße', (tester) async {
    await tester.runAsync(loadInter);
    addTearDown(tester.view.reset);
    for (final MapEntry(key: name, value: chart) in _charts().entries) {
      for (final width in _widths) {
        for (final scale in _scales) {
          await _pumpChart(tester, chart, width: width, scale: scale);
          final labels = _bottomLabels(tester);
          final reason = '$name, $width pt, Schrift $scale: $labels';
          if (name != 'Trainingszeit') expect(labels.length, greaterThanOrEqualTo(2), reason: reason);
          for (var i = 0; i + 1 < labels.length; i++) {
            expect(labels[i + 1].left - labels[i].right, greaterThanOrEqualTo(2), reason: reason);
          }
          for (final label in labels) {
            expect(label.left, greaterThanOrEqualTo(0), reason: reason);
            expect(label.right, lessThanOrEqualTo(width), reason: reason);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });

  testWidgets('Erste, eingerückte Beschriftung fällt weg, statt den Schritt zu vergrößern', (tester) async {
    await tester.runAsync(loadInter);
    addTearDown(tester.view.reset);
    await _pumpChart(tester, _charts()['Gewicht']!, width: 360, scale: 1);
    expect(_bottomLabels(tester), hasLength(3));
  });

  testWidgets('Untere Achsen: Beschriftungen stehen in festem Schritt', (tester) async {
    await tester.runAsync(loadInter);
    addTearDown(tester.view.reset);
    final charts = {
      ..._charts()..remove('Erholung'),
      'Minuten': _line(
        min: 0,
        max: 62,
        titles: _bottom(
          (value, meta) => AxisTick(meta: meta, value: value, label: (value) => '${value.round()} min'),
          interval: 5,
        ),
      ),
    };
    for (final MapEntry(key: name, value: chart) in charts.entries) {
      for (final width in _widths) {
        for (final scale in _scales) {
          await _pumpChart(tester, chart, width: width, scale: scale);
          final values = [
            for (final element in find.byType(AxisTick).evaluate())
              if (find.descendant(of: find.byWidget(element.widget), matching: find.byType(Text)).evaluate().isNotEmpty)
                (element.widget as AxisTick).value,
          ]..sort();
          final steps = {for (var i = 0; i + 1 < values.length; i++) (values[i + 1] - values[i]).toStringAsFixed(3)};
          expect(steps.length, lessThanOrEqualTo(1), reason: '$name, $width pt, Schrift $scale: $values');
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });

  test('Jede untere Achse lässt Beschriftungen nach Platz aus', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final (index, part) in file.readAsStringSync().split('bottomTitles:').indexed)
            if (index > 0 && !_thinsOut(part)) '${file.path} ($index)',
    ];
    expect(offenders, isEmpty);
  });

  test('Zeitachse: Randwert direkt neben einer Rasterlinie fällt weg, einer mit Abstand bleibt', () {
    bool crowded(double value) => isCrowdedEdge(value, min: 6, max: 33, interval: 7);
    expect(crowded(6), isTrue); // 7 steht direkt daneben
    expect(crowded(33), isFalse); // 28 ist weit genug weg
    expect(crowded(14), isFalse);
    expect(isCrowdedEdge(33, min: 6, max: 33, interval: 7, minGap: 0.8), isTrue); // lange Beschriftung
  });

  test('Veränderung: gerundete Null ohne Vorzeichen', () {
    expect(formatChange(-0.3, unit: 'ms'), '0 ms');
    expect(formatChange(0.2, unit: 'ms'), '0 ms');
    expect(formatChange(1.6, unit: 'bpm'), '+2 bpm');
    expect(formatChange(-0.4, unit: 'h', digits: 1), '-0,4 h');
  });

  test('Zahlen mit Komma, ganze Zahlen ab Rasterweite 1', () {
    expect(axisNumber(1.35, interval: 0.01), '1,35');
    expect(axisNumber(1.4, interval: 0.1), '1,4');
    expect(axisNumber(300, interval: 100), '300');
    expect(axisNumber(299.6, interval: 50), '300');
  });

  test('Randwerte außerhalb des Rasters entfallen, Rasterwerte bleiben', () {
    // Maximum 467 bei Raster 100 („467“ über „400“): weg.
    expect(isOffGridEdge(467, min: 0, max: 467, interval: 100), isTrue);
    expect(isOffGridEdge(400, min: 0, max: 467, interval: 100), isFalse);
    expect(isOffGridEdge(0, min: 0, max: 467, interval: 100), isFalse);
    // Minimum 1,37 bei Raster 0,02 liegt nicht auf dem Raster … 1,36 schon.
    expect(isOffGridEdge(1.37, min: 1.37, max: 1.5, interval: 0.02), isTrue);
    expect(isOffGridEdge(1.36, min: 1.36, max: 1.5, interval: 0.02), isFalse);
  });

  test('Zeitachse: etwa vier Beschriftungen, nie enger als ein Tag, ohne Randwerte', () {
    expect(dayStep(28), 7);
    expect(dayStep(2), 1);
    final titles = dayAxis(days: 28).sideTitles;
    expect(titles.interval, 7);
    expect(titles.minIncluded || titles.maxIncluded, isFalse);
  });
}
