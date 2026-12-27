import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'chart_axes.dart';
import 'liquid.dart';
import 'tokens.dart';

/// Verlauf einer Messreihe über Strecke oder Zeit (Wunsch vom 21.12.2026: Diagramme übersichtlicher).
///
/// Geglättet und ausgedünnt (die Zahlen in der Kopfzeile rechnen mit den Rohwerten), Achsen auf glatten Rasterwerten
/// ohne krumme Randwerte, nur waagrechte Hilfslinien, Fläche unter der Linie und Werte beim Antippen.
class SeriesChart extends StatelessWidget {
  const SeriesChart({
    super.key,
    required this._title,
    required this._points,
    required this.color,
    required this._xUnit,
    this._unit = '',
    this.reversed = false,
    this.seconds = false,
    this.includesZero = false,
    this.showsAverage = true,
    this.height = 150,
  });

  /// Titel über dem Diagramm, z. B. „Leistung (W)“.
  String get title => _title.replaceFirst('(m)', '(${Units.unit('m')})');
  final String _title;
  final List<SeriesPoint> _points;
  final Color color;

  /// Einheit der x-Achse („km“ oder „min“).
  String get xUnit => Units.unit(_xUnit);
  final String _xUnit;

  /// Einheit des Werts im Tooltip und in der Kopfzeile („W“, „km/h“).
  String get unit => Units.unit(_unit);
  final String _unit;

  /// Metrisch übergeben, in den gewählten Einheiten gezeichnet.
  List<SeriesPoint> get points => Units.isImperial
      ? [for (final point in _points) (x: Units.number(point.x, _xUnit), y: Units.number(point.y, _unit))]
      : _points;

  /// Kleiner ist besser und steht oben (Pace).
  final bool reversed;

  /// Werte sind Sekunden und werden als m:ss beschriftet (Pace).
  final bool seconds;
  final bool includesZero;

  /// Mittel und Maximum (bzw. bei [reversed] Bestwert) in der Kopfzeile.
  final bool showsAverage;
  final double height;

  String _value(double value) =>
      seconds ? _clock(value) : '${GermanFormat.decimal(value)}${unit.isEmpty ? '' : ' $unit'}';

  static String _clock(double seconds) {
    final total = seconds.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final points = this.points;
    if (points.length < 2) return const SizedBox.shrink();
    final shown = SeriesSmoothing.forChart(points);
    final values = [for (final point in points) point.y];
    final low = shown.map((point) => point.y).reduce(math.min);
    final high = shown.map((point) => point.y).reduce(math.max);
    final scale = seconds ? ChartScale.seconds(low, high) : ChartScale.nice(low, high, includesZero: includesZero);
    final average = values.reduce((a, b) => a + b) / values.length;
    final best = reversed ? values.reduce(math.min) : values.reduce(math.max);
    final minX = points.first.x;
    final maxX = math.max(points.last.x, minX + 0.01);
    final xInterval = ChartScale.axisInterval(maxX - minX);
    final secondary = AppColors.muted(context);
    // Pace: kleiner ist schneller, daher umgekehrte Achse (negierte Werte).
    double y(double value) => reversed ? -value : value;
    final summary = tr(
      '{0}: Mittel {1}, '
      '{2} {3}',
      [title.split(' (').first, _value(average), reversed ? tr('bester Wert') : tr('höchster Wert'), _value(best)],
    );
    return Semantics(
      label: summary,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (showsAverage)
                  Text(
                    '${GermanFormat.average(_value(average))} · ${reversed ? 'best' : 'max'} ${_value(best)}',
                    style: AppText.caption(context).copyWith(color: secondary),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: height,
            child: LineChart(
              LineChartData(
                minX: minX,
                maxX: maxX,
                minY: reversed ? -scale.max : scale.min,
                maxY: reversed ? -scale.min : scale.max,
                clipData: const FlClipData.all(),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: scale.interval,
                  getDrawingHorizontalLine: (_) => FlLine(color: LiquidTheme.of(context).track, strokeWidth: 1),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: [for (final point in shown) FlSpot(point.x, y(point.y))],
                    color: color,
                    barWidth: 2,
                    isCurved: true,
                    curveSmoothness: 0.2,
                    preventCurveOverShooting: true,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: !reversed,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.02)],
                      ),
                    ),
                  ),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => color,
                    getTooltipItems: (spots) => [
                      for (final spot in spots)
                        LineTooltipItem(
                          '${GermanFormat.decimal(spot.x)} $xUnit · ${_value(reversed ? -spot.y : spot.y)}',
                          AppText.caption(context).copyWith(color: AppPalette.onColor, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: valueAxis(
                    reservedSize: 40,
                    interval: scale.interval,
                    format: (value) => seconds
                        ? _clock(reversed ? -value : value)
                        : axisNumber(reversed ? -value : value, interval: scale.interval),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: AxisLabel.reservedSize(context),
                      interval: xInterval,
                      getTitlesWidget: (value, meta) {
                        // Ende der Fahrt („32,5“) nicht neben „30“ schreiben – nur Rasterwerte.
                        if (isOffGridEdge(value, min: meta.min, max: meta.max, interval: xInterval)) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          child: AxisLabel(value == 0 ? '0' : '${axisNumber(value, interval: xInterval)} $xUnit'),
                        );
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
