import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../ui/chart_axes.dart';
import '../../ui/compared_row.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../activities/activity_detail_screen.dart';
import 'training_pages.dart';

typedef _Data = ({List<GarminActivity> activities, List<DailyMetrics> days, List<GymItem> gym});

/// Rückblick auf einen Monat oder ein Jahr im Vergleich zum Zeitraum davor.
class PeriodReviewScreen extends ConsumerStatefulWidget {
  const PeriodReviewScreen({super.key});

  @override
  ConsumerState<PeriodReviewScreen> createState() => _PeriodReviewScreenState();
}

class _PeriodReviewScreenState extends ConsumerState<PeriodReviewScreen> {
  final _today = CalendarDay.today();
  late ReviewPeriod _period = ReviewPeriod.month(_today.year, _today.month);
  _Data? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final (activities, days, sessions) = await (
        ref.read(activityRepositoryProvider).all(),
        ref.read(metricsRepositoryProvider).range(from: const CalendarDay(2000, 1, 1), to: _today),
        ref.read(gymRepositoryProvider).all(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _data = (
          activities: activities,
          days: days,
          gym: [
            for (final record in sessions)
              if (record.session.end != null) GymItem.fromSession(record.session),
          ],
        );
        _failed = false;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _open(GarminActivity activity) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))),
  );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Rückblick'))),
      body: _failed
          ? ListView(
              children: [
                FormSection(
                  children: [
                    ErrorNotice(
                      title: tr('Der Rückblick konnte nicht geladen werden'),
                      message: tr('Deine Daten auf diesem Gerät ließen sich nicht lesen.'),
                      onRetry: () => unawaited(_load()),
                    ),
                  ],
                ),
              ],
            )
          : data == null
          ? const Center(child: CircularProgressIndicator())
          : _content(context, data),
    );
  }

  Widget _content(BuildContext context, _Data data) {
    final review = PeriodReview.of(_period, activities: data.activities, days: data.days, gym: data.gym, today: _today);
    final now = review.now;
    final before = review.before;
    Widget row(String title, String value, String previous) =>
        ComparedRow(label: title, value: value, previous: previous);
    String unit(double? value, String unit) => value == null ? '–' : Units.text('${GermanFormat.number(value)} $unit');
    final other = _period.isYear ? tr('Vorjahr') : tr('Vormonat');
    final canGoOn = _period.next.start <= _today;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        FormSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: SegmentLabel(tr('Monat'))),
                  ButtonSegment(value: true, label: SegmentLabel(tr('Jahr'))),
                ],
                selected: {_period.isYear},
                onSelectionChanged: (chosen) => setState(
                  () => _period = chosen.first
                      ? ReviewPeriod.year(_period.year)
                      : ReviewPeriod.month(_period.year, _period.year == _today.year ? _today.month : 12),
                ),
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: _period.isYear ? tr('Jahr davor') : tr('Monat davor'),
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _period.year > 2000 ? () => setState(() => _period = _period.previous) : null,
                ),
                Expanded(
                  child: Text(_period.title, textAlign: TextAlign.center, style: AppText.headline(context)),
                ),
                IconButton(
                  tooltip: _period.isYear ? tr('Jahr danach') : tr('Monat danach'),
                  icon: const Icon(Icons.chevron_right),
                  onPressed: canGoOn ? () => setState(() => _period = _period.next) : null,
                ),
              ],
            ),
          ],
        ),
        if (review.isEmpty)
          FormSection(children: [ListTile(title: Text(tr('In diesem Zeitraum ist nichts aufgezeichnet.')))])
        else ...[
          if (review.highlights.isNotEmpty)
            FormSection(
              children: [
                for (final line in review.highlights)
                  ListTile(leading: const Icon(Icons.lightbulb_outline), title: Text(line)),
              ],
            ),
          if (now.minutes > 0)
            FormSection(
              header: tr('Trainingszeit'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                  child: _Bars(review: review),
                ),
              ],
            ),
          FormSection(
            header: tr('Zahlen ({0})', [other]),
            footer: review.isRunning ? tr('Verglichen mit dem gleichen Abschnitt davor.') : null,
            children: [
              row(tr('Einheiten'), '${now.sessions}', '${before.sessions}'),
              row(
                tr('Trainingszeit'),
                WeeklyReportScreen.minutes(now.minutes),
                WeeklyReportScreen.minutes(before.minutes),
              ),
              for (final sport in const [ActivitySport.run, ActivitySport.bike, ActivitySport.swim])
                if (now.kilometers[sport] case final kilometers?)
                  row(
                    WeeklyReportScreen.sportLabel(sport),
                    unit(kilometers, 'km'),
                    unit(before.kilometers[sport], 'km'),
                  ),
              if (review.gymVolumeKg > 0)
                row(tr('Bewegtes Gewicht'), Units.volume(review.gymVolumeKg), Units.volume(review.gymVolumeBefore)),
              LabeledRow(label: tr('Aktive Tage'), value: tr('{0} von {1}', [review.activeDays, review.days])),
              if (review.longestStreak > 1)
                LabeledRow(label: tr('Längste Serie'), value: tr('{0} Tage', [review.longestStreak])),
            ],
          ),
          if (review.longest.isNotEmpty)
            FormSection(
              header: tr('Am weitesten'),
              children: [
                for (final MapEntry(key: sport, value: activity) in review.longest.entries)
                  ListTile(
                    title: Text(
                      tr(
                        '{0}: '
                        '{1} km',
                        [
                          WeeklyReportScreen.sportLabel(sport),
                          GermanFormat.decimal((activity.distanceMeters ?? 0) / 1000),
                        ],
                      ),
                    ),
                    subtitle: Text([?activity.name, GermanFormat.date(activity.day!)].join(' · ')),
                    trailing: const DisclosureChevron(),
                    onTap: () => _open(activity),
                  ),
              ],
            ),
          if (now.averageSleepHours != null || now.averageHRV != null || now.averageRestingHeartRate != null)
            FormSection(
              header: tr('Erholung im Schnitt ({0})', [other]),
              children: [
                row(tr('Schlaf'), unit(now.averageSleepHours, 'h'), unit(before.averageSleepHours, 'h')),
                row('HRV', unit(now.averageHRV, 'ms'), unit(before.averageHRV, 'ms')),
                row(
                  tr('Ruhepuls'),
                  unit(now.averageRestingHeartRate, 'bpm'),
                  unit(before.averageRestingHeartRate, 'bpm'),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

/// Stunden je Monat (Jahr) bzw. je Woche (Monat).
class _Bars extends StatelessWidget {
  const _Bars({required this.review});

  final PeriodReview review;

  String _label(CalendarDay start) =>
      review.period.isYear ? ReviewPeriod.monthInitial(start.month) : dateFormat('d.M.').format(start.referenceDate);

  @override
  Widget build(BuildContext context) {
    final bars = review.bars;
    final top = bars.map((bar) => bar.minutes / 60).reduce(math.max);
    final step = switch (top) {
      > 40 => 20.0,
      > 16 => 8.0,
      > 8 => 4.0,
      > 3 => 2.0,
      _ => 1.0,
    };
    return Semantics(
      label: tr(
        'Trainingszeit: '
        '{0}',
        [
          [for (final bar in bars) '${_label(bar.start)} ${WeeklyReportScreen.minutes(bar.minutes)}'].join(', '),
        ],
      ),
      child: SizedBox(
        height: 180,
        child: BarChart(
          BarChartData(
            maxY: math.max(1, (top / step).ceil()) * step,
            barGroups: [
              for (final (index, bar) in bars.indexed)
                BarChartGroupData(
                  x: index,
                  barRods: [
                    BarChartRodData(
                      toY: bar.minutes / 60,
                      width: review.period.isYear ? 14 : 24,
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ],
                ),
            ],
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: valueAxis(interval: step, format: (value) => '${GermanFormat.number(value)} h'),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: AxisLabel.reservedSize(context),
                  getTitlesWidget: (value, meta) => AxisBarTick(
                    meta: meta,
                    index: value.round(),
                    count: bars.length,
                    label: (index) => _label(bars[index].start),
                  ),
                ),
              ),
            ),
            gridData: FlGridData(drawVerticalLine: false, horizontalInterval: step),
            borderData: FlBorderData(show: false),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipItem: (_, index, _, _) => BarTooltipItem(
                  WeeklyReportScreen.minutes(bars[index].minutes),
                  AppText.caption(context).copyWith(color: AppPalette.onColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
