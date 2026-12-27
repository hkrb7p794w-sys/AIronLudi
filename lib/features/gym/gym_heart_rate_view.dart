import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../activities/activity_parts.dart' show ZoneShareBar;

/// Puls einer Gym-Einheit vom Pulssender (Verbesserung 20): Durchschnitt, Maximum, Zonen und Verlauf je Minute.
class GymHeartRateView extends StatelessWidget {
  const GymHeartRateView({super.key, required this.summary});

  final HeartRateSummary summary;

  @override
  Widget build(BuildContext context) {
    final secondary = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final shares = summary.zoneShares;
    final below = (summary.belowZoneSeconds / 60).round();
    final max = summary.maxHeartRate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: LiquidSpacing.m,
      children: [
        Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            LiquidMetric(value: '${summary.averageBpm}', unit: 'bpm', label: tr('Durchschnitt')),
            LiquidMetric(value: '${summary.maximumBpm}', unit: 'bpm', label: tr('Maximum')),
            LiquidMetric(value: '${(summary.seconds / 60).round()}', unit: 'min', label: tr('Gemessen')),
          ],
        ),
        if (shares != null) ZoneShareBar(shares: shares),
        if (_HeartRateChart.hasEnough(summary)) _HeartRateChart(summary: summary),
        Text(switch (max) {
          final max? when below > 0 => tr('Zonen aus maximaler Herzfrequenz {0} bpm. Unter Zone 1: {1} min (Pausen).', [
            max,
            below,
          ]),
          final max? => tr('Zonen aus maximaler Herzfrequenz {0} bpm.', [max]),
          null => tr(
            'Ohne maximale Herzfrequenz keine Zonen: Trag sie unter Ich › Training und Fitness › Laufen › Herzfrequenz '
            'ein oder dein Alter unter Ich › Ernährung › Körperwerte.',
          ),
        }, style: secondary),
      ],
    );
  }
}

/// Durchschnitt je Minute als Linie; Minuten ohne Messung bleiben Lücken.
class _HeartRateChart extends StatelessWidget {
  const _HeartRateChart({required this.summary});

  final HeartRateSummary summary;

  /// Unter drei Minutenwerten sagt eine Linie nichts.
  static bool hasEnough(HeartRateSummary summary) => summary.minutes.nonNulls.length >= 3;

  @override
  Widget build(BuildContext context) {
    final values = summary.minutes.nonNulls;
    final low = (values.reduce(math.min) / 10).floor() * 10.0 - 10;
    final high = (values.reduce(math.max) / 10).ceil() * 10.0 + 10;
    final length = summary.minutes.length;
    // Lücken: fl_chart trennt die Linie an `FlSpot.nullSpot`.
    final spots = [
      for (final (minute, bpm) in summary.minutes.indexed)
        bpm == null ? FlSpot.nullSpot : FlSpot(minute.toDouble(), bpm.toDouble()),
    ];
    final color = AppPalette.red;
    return Semantics(
      label: tr(
        'Pulsverlauf über {0} Minuten: zwischen {1} und {2} '
        'Schlägen pro Minute',
        [length, values.reduce(math.min), values.reduce(math.max)],
      ),
      excludeSemantics: true,
      child: SizedBox(
        height: 140,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: math.max(length - 1, 1).toDouble(),
            minY: math.max(low, 0),
            maxY: high,
            clipData: const FlClipData.all(),
            lineTouchData: const LineTouchData(enabled: false),
            gridData: const FlGridData(drawVerticalLine: false),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                color: color,
                barWidth: 2,
                isCurved: true,
                preventCurveOverShooting: true,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.12)),
              ),
            ],
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: valueAxis(reservedSize: 36),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: AxisLabel.reservedSize(context),
                  interval: _interval(length),
                  getTitlesWidget: (value, meta) {
                    if (isOffGridEdge(value, min: meta.min, max: meta.max, interval: meta.appliedInterval)) {
                      return const SizedBox.shrink();
                    }
                    return SideTitleWidget(meta: meta, child: AxisLabel(tr('{0} min', [value.round()])));
                  },
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
          ),
        ),
      ),
    );
  }

  /// Beschriftung alle 5, 10, 15 oder 30 Minuten, je nach Länge.
  static double _interval(int minutes) => switch (minutes) {
    <= 20 => 5,
    <= 45 => 10,
    <= 90 => 15,
    _ => 30,
  };
}

/// Abschnitt „Puls“ in der Detailansicht einer gespeicherten Einheit.
class GymHeartRateSection extends StatelessWidget {
  const GymHeartRateSection({super.key, required this.summary});

  final HeartRateSummary summary;

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Puls'),
    footer: tr('Vom gekoppelten Pulssender während der Einheit aufgezeichnet.'),
    children: [
      Padding(
        padding: const EdgeInsets.all(LiquidSpacing.l),
        child: GymHeartRateView(summary: summary),
      ),
    ],
  );
}
