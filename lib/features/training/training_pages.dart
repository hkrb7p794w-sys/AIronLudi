import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../ui/chart_axes.dart';
import '../../ui/compared_row.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/sport_style.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../../ui/zoomable_chart.dart';
import '../health/value_sources.dart';
import '../record/record_screen.dart';
import 'training_controller.dart';

part 'training_trend_pages.dart';

/// „62 ms“, „7,5 h“ oder „–“ (wie `Formatters.number`).
String formatNumber(double? value, {String unit = '', int digits = 0}) {
  if (value == null) return '–';
  final text = NumberFormat.decimalPatternDigits(
    locale: L10n.locale,
    decimalDigits: digits,
  ).format(Units.number(value, unit));
  return unit.isEmpty ? text : '$text ${Units.unit(unit)}';
}

/// Veränderung mit Vorzeichen; was auf 0 rundet, steht als „0“ da, nicht als „-0“ oder „+0“.
String formatChange(double value, {String unit = '', int digits = 0}) {
  final rounded = double.parse(value.toStringAsFixed(digits));
  if (rounded == 0) return formatNumber(0, unit: unit, digits: digits);
  return '${rounded > 0 ? '+' : ''}${formatNumber(value, unit: unit, digits: digits)}';
}

String formatDuration(double seconds) {
  final minutes = (seconds / 60).round();
  return minutes >= 60 ? tr('{0} h {1} min', [minutes ~/ 60, minutes % 60]) : tr('{0} min', [minutes]);
}

double _x(CalendarDay day) => day.referenceDate.millisecondsSinceEpoch / Duration.millisecondsPerDay;

String _dayLabel(double value) =>
    dateFormat('d.M.').format(DateTime.fromMillisecondsSinceEpoch((value * Duration.millisecondsPerDay).round()));

FlTitlesData _titles(BuildContext context, {double? interval}) => FlTitlesData(
  topTitles: const AxisTitles(),
  rightTitles: const AxisTitles(),
  leftTitles: valueAxis(reservedSize: 40),
  bottomTitles: AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      reservedSize: AxisLabel.reservedSize(context),
      interval: interval,
      getTitlesWidget: (value, meta) => AxisTick(meta: meta, value: value, label: _dayLabel, edges: true),
    ),
  ),
);

// Erholung

/// Erholungsverläufe, Werte von heute und Schlafphasen (Port von `RecoverySections`).
class RecoveryScreen extends StatelessWidget {
  const RecoveryScreen({super.key, required this.controller, required this.onRefresh});

  final TrainingController controller;

  /// „Nach unten ziehen“: Datenquellen abrufen und neu laden.
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Erholung'))),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (controller.recovery.isEmpty && controller.tiles.isEmpty)
                FormSection(
                  children: [
                    MissingValuesNotice(
                      loaded: controller.hasLoaded,
                      unconnected: healthSourcesText,
                      connected: noValuesText(days: TrainingController.recoveryDays),
                      onFetch: onRefresh,
                    ),
                    const ReportedTodayNote(),
                  ],
                ),
              for (final card in controller.recovery) FormSection(children: [TrendCardView(card: card)]),
              if (controller.tiles.isNotEmpty)
                FormSection(
                  header: tr('Werte von heute'),
                  footer: controller.hasReadinessValues
                      ? AppTerms.pick(
                          tr(
                            'Trainingsbereitschaft, Trainingsstatus und Endurance Score liefern nur Uhren mit diesen Werten '
                            '(Garmin-Konto in den Einstellungen).',
                          ),
                          null,
                        )
                      : null,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = math.max(1, (constraints.maxWidth / 108).floor());
                          final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final tile in controller.tiles)
                                Container(
                                  width: width,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    spacing: 2,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          tile.value,
                                          style: AppText.headline(context).copyWith(fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Text(
                                        tile.title,
                                        style: AppText.caption(context)
                                            .copyWith(color: theme.colorScheme.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              if (controller.sleepStages case final night?)
                FormSection(
                  header: tr('Schlafphasen ({0})', [dateFormat('EEE, d. MMM').format(night.day.referenceDate)]),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: SleepStages(metrics: night),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Verlauf einer Kennzahl über 28 Tage mit Schnitt und Veränderung zum Vormonat.
class TrendCardView extends StatelessWidget {
  const TrendCardView({super.key, required this.card});

  final TrendCard card;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trend = card.trend;
    final change = trend.change;
    final higher = card.higherIsBetter;
    final changeColor = change == null || higher == null || change.abs() < 0.05
        ? theme.colorScheme.onSurfaceVariant
        : ((change > 0) == higher ? AppColors.of(context).good : AppColors.of(context).caution);
    final values = [for (final point in trend.points) Units.number(point.value, card.unit)];
    final low = values.isEmpty ? 0.0 : values.reduce(math.min);
    final high = values.isEmpty ? 1.0 : values.reduce(math.max);
    final padding = math.max((high - low) * 0.15, 1.0);
    final secondary = AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(card.title, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              Text(
                formatNumber(trend.latest?.value, unit: card.unit, digits: card.digits),
                style: AppText.headline(context).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Semantics(
            label: tr('Verlauf {0}', [card.title]),
            child: SizedBox(
              height: 110,
              child: LineChart(
                LineChartData(
                  minY: low - padding,
                  maxY: high + padding,
                  lineBarsData: [
                    LineChartBarData(
                      spots: [for (final (index, point) in trend.points.indexed) FlSpot(_x(point.day), values[index])],
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: theme.colorScheme.primary,
                      barWidth: 2,
                      dotData: const FlDotData(show: false),
                    ),
                  ],
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      if (trend.average case final average?)
                        HorizontalLine(
                          y: Units.number(average, card.unit),
                          color: theme.colorScheme.onSurfaceVariant,
                          strokeWidth: 1,
                          dashArray: const [4, 4],
                        ),
                    ],
                  ),
                  titlesData: _titles(context, interval: 7),
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                ),
              ),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(
                tr('Ø 28 Tage {0}', [formatNumber(trend.average, unit: card.unit, digits: card.digits)]),
                style: secondary,
              ),
              if (change != null)
                Text(
                  tr('{0} zum Vormonat', [formatChange(change, unit: card.unit, digits: card.digits)]),
                  style: secondary.copyWith(color: changeColor),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Schlafphasen als Balken mit Dauer je Phase.
class SleepStages extends StatelessWidget {
  const SleepStages({super.key, required this.metrics});

  final DailyMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final stages = [
      (tr('Tief'), metrics.deepSleepSeconds ?? 0, AppPalette.indigo),
      (tr('Leicht'), metrics.lightSleepSeconds ?? 0, AppColors.of(context).info),
      ('REM', metrics.remSleepSeconds ?? 0, AppPalette.cyan),
      (tr('Wach'), metrics.awakeSleepSeconds ?? 0, AppColors.of(context).caution),
    ];
    final total = math.max(stages.fold<double>(0, (sum, stage) => sum + stage.$2), 1.0);
    return Column(
      spacing: 8,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                for (final (_, seconds, color) in stages)
                  if (seconds > 0)
                    Expanded(
                      flex: math.max(1, (seconds / total * 1000).round()),
                      child: ColoredBox(color: color),
                    ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            for (final (name, seconds, color) in stages)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppText.caption(context).copyWith(color: color)),
                    Text(formatDuration(seconds), style: AppText.caption(context)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// Herzfrequenz

const _zoneColors = [AppPalette.grey, AppPalette.blue, AppPalette.green, AppPalette.orange, AppPalette.red];

/// Pulszonen: HFmax, Coach-Zonen je Sportart, Intensität, Uhr-Zonen und Hinweise (Port von `HeartRateSections`).
class HeartRateScreen extends StatelessWidget {
  const HeartRateScreen({super.key, required this.report});

  final HeartRateZoneReport? report;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Herzfrequenz'))),
      body: report == null
          ? Center(child: Text(tr('Noch keine Werte.')))
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                FormSection(
                  header: tr('Herzfrequenz-Zonen'),
                  footer: tr(
                    'Coach-Zonen nach Friel in % der Schwellen-HF – sie hängen an der Schwelle, nicht an der HFmax.',
                  ),
                  children: [
                    LabeledRow(
                      label: tr('HFmax'),
                      value: report.maxHeartRate == null ? '–' : tr('{0} bpm', [report.maxHeartRate]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Text(report.maxHeartRateSource?.label ?? tr('unbekannt'), style: secondary),
                    ),
                  ],
                ),
                _CoachZoneSection(title: tr('Laufen'), zones: report.run),
                _CoachZoneSection(title: tr('Rad'), zones: report.bike),
                if (report.distribution.run != null || report.distribution.bike != null)
                  _IntensitySection(distribution: report.distribution),
                for (final watch in report.watch)
                  FormSection(
                    header: tr('Uhr-Zonen {0}{1} ({2})', [
                      watch.sport[0].toUpperCase(),
                      watch.sport.substring(1).toLowerCase(),
                      watch.methodText,
                    ]),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: _ZoneBand(zones: watch.zones),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          tr(
                            'Danach zählt die Uhr „Zeit in Zone“. Ändern: Garmin Connect › Benutzereinstellungen › '
                            'Herzfrequenzzonen.',
                          ),
                          style: secondary,
                        ),
                      ),
                    ],
                  ),
                FormSection(
                  header: tr('Hinweise'),
                  children: [for (final hint in report.hints) ListTile(dense: true, title: Text(hint))],
                ),
              ],
            ),
    );
  }
}

class _CoachZoneSection extends StatelessWidget {
  const _CoachZoneSection({required this.title, required this.zones});

  final String title;
  final CoachZones zones;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Coach-Zonen {0}', [title]),
      children: [
        if (zones.zones.isEmpty)
          ListTile(
            title: Text(
              tr('Noch keine Schwelle bekannt – HFmax oder Schwelle unter Einstellungen eintragen.'),
              style: TextStyle(color: secondary),
            ),
          )
        else ...[
          StackingTile(
            title: Text(
              zones.source.replaceAll(' %', '\u00A0%'),
              style: AppText.caption(context)
                  .copyWith(color: zones.isApproximate ? AppColors.of(context).caution : secondary),
            ),
            trailing: Text(
              tr('{0} bpm Schwelle', [zones.lactateThreshold ?? 0]),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _ZoneBand(zones: zones.fiveZones),
          ),
          if (zones.easyLimit case final easy?)
            ListTile(dense: true, title: Text(tr('Locker (Z1–2): bis {0} bpm', [easy]))),
          ExpansionTile(
            title: Text(tr('Alle Zonen')),
            children: [
              for (final zone in zones.zones) LabeledRow(label: '${zone.name} · ${zone.use}', value: zone.rangeText),
            ],
          ),
        ],
      ],
    );
  }
}

class _ZoneBand extends StatelessWidget {
  const _ZoneBand({required this.zones});

  final List<HeartRateZone> zones;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 4,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: SizedBox(
          height: 10,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 2,
            children: [
              for (var index = 0; index < zones.length; index++)
                Expanded(child: ColoredBox(color: _zoneColors[math.min(index, _zoneColors.length - 1)])),
            ],
          ),
        ),
      ),
      if (hasLargeText(context))
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final (index, zone) in zones.indexed)
                _Legend(
                  color: _zoneColors[math.min(index, _zoneColors.length - 1)],
                  label: '${zone.name} ${zone.rangeText}',
                ),
            ],
          ),
        )
      else
        Row(
          spacing: 4,
          children: [
            for (final zone in zones)
              Expanded(
                child: Column(
                  children: [
                    Text(zone.name, style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold)),
                    FittedBox(
                      child: Text(
                        zone.rangeText,
                        style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
    ],
  );
}

class _IntensitySection extends StatelessWidget {
  const _IntensitySection({required this.distribution});

  final ZoneDistribution distribution;

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Intensität (letzte {0} Wochen)', [distribution.weeks]),
    footer: tr('Zeit in den Zonen der Uhr. Richtwert: ca. 80 % locker (Z1–2).'),
    children: [
      if (distribution.run case final share?) _ShareRow(title: tr('Laufen'), share: share),
      if (distribution.bike case final share?) _ShareRow(title: tr('Rad'), share: share),
      if (distribution.perWeek.isNotEmpty)
        ExpansionTile(
          title: Text(tr('Je Woche')),
          children: [
            for (final week in distribution.perWeek) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr('Woche ab {0}', [GermanFormat.date(week.monday)]),
                    style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              if (week.run case final share?) _ShareRow(title: tr('Laufen'), share: share),
              if (week.bike case final share?) _ShareRow(title: tr('Rad'), share: share),
            ],
          ],
        ),
    ],
  );
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.title, required this.share});

  final String title;
  final IntensityShare share;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(
              formatDuration(share.minutes * 60.0),
              style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                for (final (index, percent) in share.zonePercent.indexed)
                  if (percent > 0)
                    Expanded(
                      flex: percent,
                      child: ColoredBox(color: _zoneColors[math.min(index, _zoneColors.length - 1)]),
                    ),
              ],
            ),
          ),
        ),
        Text(
          tr('locker {0} % · mittel {1} % · hart {2} %', [share.easyPercent, share.moderatePercent, share.hardPercent]),
          style: AppText.caption(context)
              .copyWith(color: share.easyPercent >= 75 ? AppColors.of(context).good : AppColors.of(context).caution),
        ),
      ],
    ),
  );
}

// Trends
