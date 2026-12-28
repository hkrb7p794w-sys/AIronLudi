import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/training_data_reload.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../today/now_views.dart';
import '../training/sleep_coach_screen.dart';
import '../training/training_pages.dart';
import 'body_battery_screen.dart';
import 'breathing_screen.dart';
import 'mobility_screen.dart';
import 'morning_report_views.dart';
import 'value_sources.dart';

/// Daten für die Widgets: Tageswerte plus Ersatzquellen (Wägungen, Belastung aus den eigenen Aktivitäten).
final class HealthData {
  HealthData({
    required List<DailyMetrics> days,
    required List<WeightEntry> weights,
    required List<GarminActivity> activities,
    required List<GymItem> gym,
    required CalendarDay today,
  }) : this._(
         days: days,
         weights: weights,
         today: today,
         form: FitnessForm.seriesUntil(activities, gym: gym, today: today),
       );

  HealthData._({
    required this.days,
    required List<WeightEntry> weights,
    required List<FormPoint> form,
    required this.today,
  }) : _estimatedDays = {
         for (final point in form)
           if (point.estimated > point.load / 2) point.day,
       },
       extra = {
         HealthWidget.weight: [
           for (final entry in WeightTrend.merged(weights)) DayValue(day: entry.day, value: entry.kilograms),
         ],
         // Ohne Garmin-Konto: Tagesbelastung aus den eigenen Aktivitäten (gleiche Grundlage wie „Fitness & Form“).
         HealthWidget.trainingLoad: [
           for (final point in form)
             if (point.load > 0) DayValue(day: point.day, value: point.load.roundToDouble()),
         ],
       };

  final List<DailyMetrics> days;
  final Map<HealthWidget, List<DayValue>> extra;
  final Set<CalendarDay> _estimatedDays;
  final CalendarDay today;

  bool isEstimated(HealthWidget kind, CalendarDay day) =>
      kind == HealthWidget.trainingLoad && _estimatedDays.contains(day) && metrics(day)?.acuteLoad == null;

  Set<HealthWidget> get available => HealthDashboard.available(days: days, extra: extra, today: today);

  List<DayValue> series(HealthWidget kind, {required int window}) =>
      HealthDashboard.series(kind, days: days, extra: extra, today: today, window: window);

  /// Persönlicher Bereich der letzten 30 Tage ohne heute.
  PersonalNorm? norm(HealthWidget kind) => PersonalNorm.of([
    for (final point in series(kind, window: PersonalNorm.windowDays + 1))
      if (point.day < today) point.value,
  ]);

  DailyMetrics? metrics(CalendarDay day) => days.where((metrics) => metrics.day == day).firstOrNull;
}

extension HealthWidgetStyleExt on HealthWidget {
  IconData get icon => switch (this) {
    HealthWidget.bodyBattery => Icons.battery_charging_full,
    HealthWidget.hrv => Icons.monitor_heart_outlined,
    HealthWidget.restingHeartRate => Icons.favorite,
    HealthWidget.sleep => Icons.bed,
    HealthWidget.stress => Icons.psychology_outlined,
    HealthWidget.vo2Max => Icons.air,
    HealthWidget.trainingLoad => Icons.bar_chart,
    HealthWidget.recoveryTime => Icons.hourglass_bottom,
    HealthWidget.readiness => Icons.speed,
    HealthWidget.steps => Icons.directions_walk,
    HealthWidget.activeCalories => Icons.local_fire_department,
    HealthWidget.restingCalories => Icons.local_fire_department_outlined,
    HealthWidget.weight => Icons.monitor_weight_outlined,
    HealthWidget.heartRateRange => Icons.favorite_border,
    HealthWidget.respiration => Icons.waves,
    HealthWidget.spo2 => Icons.water_drop,
  };

  Color get color => switch (category) {
    HealthCategory.health => AppPalette.red,
    HealthCategory.sleep => AppPalette.indigo,
    HealthCategory.recovery => AppPalette.teal,
    HealthCategory.load => AppPalette.orange,
    HealthCategory.performance => AppPalette.purple,
  };
}

/// Gesundheitsbereich: Morning Report oben, darunter die konfigurierbaren Widgets (Port von `HealthDashboardView`).
class HealthScreen extends ConsumerStatefulWidget {
  const HealthScreen({super.key});

  @override
  ConsumerState<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends ConsumerState<HealthScreen> with TrainingDataReload<HealthScreen> {
  /// Neue Aktivität, Tageswerte oder Gym-Einheit in der Datenbank (gleich aus welcher Quelle): neu laden.
  @override
  Future<void> reloadTrainingData() => _reload();

  List<DailyMetrics> _days = const [];
  List<GarminActivity> _activities = const [];
  List<GymItem> _gym = const [];
  TodayFocus? _focus;

  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final today = CalendarDay.today();
    final results = await (
      ref.read(metricsRepositoryProvider).range(from: today.adding(-400), to: today),
      ref.read(activityRepositoryProvider).all(),
      ref.read(gymRepositoryProvider).sessions(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _days = [...results.$1]..sort((a, b) => a.day.compareTo(b.day));
      _activities = results.$2;
      _gym = [for (final session in results.$3) GymItem.fromSession(session)];
      _focus = plannedFocus(ref, days: _days, activities: _activities, gym: _gym);
      _loaded = true;
    });
  }

  Future<void> _fetch() async {
    await ref.read(appModelProvider).syncNow();
    if (mounted) await _reload();
  }

  void _push(Widget screen) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));

  static const _spacing = 12.0;

  int _columns(BuildContext context, double width, List<HealthDashboardEntry> entries) {
    var columns = (width >= 600 ? 3 : 2) - (hasLargeText(context) ? 1 : 0);
    while (columns > 1 &&
        !entries.every(
          (entry) =>
              HealthWidgetCard.titleFits(context, entry.kind.title, (width - _spacing * (columns - 1)) / columns),
        )) {
      columns--;
    }
    return columns;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    final settings = ref.watch(coachSettingsProvider);
    final model = ref.watch(appModelProvider);
    final today = CalendarDay.today();
    final data = HealthData(days: _days, weights: model.allWeights, activities: _activities, gym: _gym, today: today);
    final available = data.available;
    final visible = settings.healthDashboard.visible(available);
    final report = MorningReportBuilder.make(
      settings: settings,
      days: _days,
      activities: _activities,
      gym: _gym,
      focus: _focus,
    );
    final hidesValues = settings.healthDashboard.entries.any((entry) => entry.hidden && available.contains(entry.kind));
    final missing = [
      for (final entry in settings.healthDashboard.entries)
        if (!entry.hidden && !entry.kind.isWatchOnly && !available.contains(entry.kind)) entry,
    ];
    final addable = available.isEmpty
        ? null
        : tr('Für deine Übersicht fehlen noch Werte; {0} kannst du über „Anpassen“ hinzufügen.', [
            available.map((kind) => kind.title).join(', '),
          ]);
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Gesundheit')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => HealthDashboardEditor(available: available),
              ),
            ),
            child: CompactText(tr('Anpassen')),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Card(
              onTap: () => _push(const MorningReportScreen()),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      Expanded(child: MorningReportHeader(report: report)),
                      const DisclosureChevron(),
                    ],
                  ),
                  if (report.findings.isNotEmpty)
                    Text(
                      report.findings.take(2).join(' '),
                      style: AppText.footnote(context).copyWith(color: secondary),
                    ),
                  Text(report.recommendation, style: AppText.footnote(context).copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _Card(onTap: () => _push(const MobilityScreen()), child: const MobilitySummary()),
            const SizedBox(height: 16),
            _Card(onTap: () => _push(const BreathingScreen()), child: const BreathingSummary()),
            const SizedBox(height: 16),
            if (visible.isEmpty && hidesValues)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  spacing: 8,
                  children: [
                    Icon(Icons.monitor_heart_outlined, size: 44, color: secondary),
                    Text(
                      tr('Alle Widgets ausgeblendet'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      tr('Tippe auf „Anpassen“, um Widgets einzublenden oder hinzuzufügen.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: secondary),
                    ),
                  ],
                ),
              )
            else if (visible.isEmpty)
              _Card(
                child: Column(
                  children: [
                    MissingValuesNotice(
                      loaded: _loaded,
                      unconnected: addable ?? healthSourcesText,
                      connected: addable ?? noValuesText(days: WatchValues.windowDays),
                      onFetch: _fetch,
                    ),
                    const ReportedTodayNote(),
                  ],
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = _columns(context, constraints.maxWidth, visible);
                  final cardWidth = (constraints.maxWidth - _spacing * (columns - 1)) / columns;
                  final showsIcons = visible.every(
                    (entry) => HealthWidgetCard.titleFits(context, entry.kind.title, cardWidth, besideIcon: true),
                  );
                  return Column(
                    spacing: _spacing,
                    children: [
                      for (final row in visible.slices(columns))
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: _spacing,
                            children: [
                              for (final entry in row)
                                Expanded(
                                  child: _Card(
                                    onTap: () => _push(switch (entry.kind) {
                                      HealthWidget.bodyBattery => const BodyBatteryScreen(),
                                      HealthWidget.sleep => const SleepCoachScreen(),
                                      final kind => HealthMetricDetail(kind: kind, data: data),
                                    }),
                                    child: HealthWidgetCard(
                                      entry: entry,
                                      data: data,
                                      width: cardWidth,
                                      showsIcon: showsIcons,
                                    ),
                                  ),
                                ),
                              for (var index = row.length; index < columns; index++) const Spacer(),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            if (visible.isNotEmpty &&
                settings.morningChecks.on(today) != null &&
                missing.any((entry) => entry.kind == HealthWidget.sleep))
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: _Card(child: ReportedTodayNote()),
              ),
            if (_loaded && missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  tr(
                    'Ohne Daten in den letzten 30 Tagen (ausgeblendet): '
                    '{0}',
                    [missing.map((entry) => '${entry.kind.title} (${entry.kind.sources})').join(', ')],
                  ),
                  style: AppText.footnote(context).copyWith(color: secondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(HealthWidgetCard._cardPadding), child: child),
    ),
  );
}

String _value(HealthWidget kind, double value) => formatNumber(value, unit: kind.unit, digits: kind.digits);

/// Graues Band für den eigenen Bereich im Diagramm.
HorizontalRangeAnnotation _band(PersonalNorm norm, {double alpha = 0.12, String unit = ''}) =>
    HorizontalRangeAnnotation(
      y1: Units.number(norm.low, unit),
      y2: Units.number(norm.high, unit),
      color: AppPalette.grey.withValues(alpha: alpha),
    );

/// Ein Widget: aktueller Wert, Einordnung gegen den eigenen Bereich und je nach Darstellung ein kleiner Verlauf.
class HealthWidgetCard extends StatelessWidget {
  const HealthWidgetCard({
    super.key,
    required this.entry,
    required this.data,
    required this.width,
    required this.showsIcon,
  });

  final HealthDashboardEntry entry;
  final HealthData data;
  final double width;
  final bool showsIcon;

  static const double _cardPadding = 12;
  static const double _iconSize = 16;
  static const double _iconGap = 6;

  static TextStyle titleStyle(BuildContext context) => AppText.caption(context).copyWith(fontWeight: FontWeight.w600);

  static double _titleWidth(double cardWidth, {required bool besideIcon}) =>
      cardWidth - 2 * _cardPadding - (besideIcon ? _iconSize + _iconGap : 0);

  static bool titleFits(BuildContext context, String title, double cardWidth, {bool besideIcon = false}) =>
      widestWordWidth(
        context,
        title,
        titleStyle(context).copyWith(fontSize: WholeWordsText.minFontSize),
        scaler: TextScaler.noScaling,
      ) <=
      _titleWidth(cardWidth, besideIcon: besideIcon);

  Widget _title(BuildContext context, String title, Color color) {
    final style = titleStyle(context).copyWith(color: color);
    return Text(
      title,
      maxLines: title.contains(' ') ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textScaler: WholeWordsText.scalerFor(context, title, style, _titleWidth(width, besideIcon: showsIcon)),
      style: style,
    );
  }

  String _valueText(DayValue? latest) {
    if (latest == null) return '–';
    if (entry.kind == HealthWidget.heartRateRange) {
      if (data.metrics(latest.day)?.minHeartRate case final low?) {
        return tr('{0}–{1} bpm', [low.toInt(), latest.value.toInt()]);
      }
    }
    if (entry.kind == HealthWidget.recoveryTime && latest.value == 0) return tr('erholt');
    return _value(entry.kind, latest.value);
  }

  String _caption(DayValue latest, PersonalNorm? norm) {
    final day = latest.day != data.today
        ? '${shortDate(latest.day)} · '
        : entry.kind == HealthWidget.bodyBattery
        ? tr('Beim Aufwachen · ')
        : '';
    final when = data.isEstimated(entry.kind, latest.day) ? '$day${tr('geschätzt')} · ' : day;
    if (norm == null) return tr('{0}Eigener Bereich ab 7 Tagen', [when]);
    return when +
        switch (norm.position(latest.value)) {
          NormPosition.below => tr('unter deinem Bereich'),
          NormPosition.within => tr('im üblichen Bereich'),
          NormPosition.above => tr('über deinem Bereich'),
        };
  }

  Color _color(BuildContext context, DayValue latest, PersonalNorm? norm) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final higher = entry.kind.higherIsBetter;
    // Wenig Schlaf und eine niedrige HRV sind ein Hinweis, viel davon ist kein Lob.
    if (norm != null &&
        (entry.kind == HealthWidget.sleep || entry.kind == HealthWidget.hrv) &&
        norm.position(latest.value) == NormPosition.below) {
      return AppColors.of(context).cautionText;
    }
    if (norm == null || higher == null) return secondary;
    return switch (norm.position(latest.value)) {
      NormPosition.within => secondary,
      NormPosition.above => higher ? AppColors.of(context).goodText : AppColors.of(context).cautionText,
      NormPosition.below => higher ? AppColors.of(context).cautionText : AppColors.of(context).goodText,
    };
  }

  @override
  Widget build(BuildContext context) {
    final kind = entry.kind;
    final series = data.series(kind, window: entry.style.days);
    final latest = data.series(kind, window: 7).lastOrNull;
    final norm = data.norm(kind);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              spacing: _iconGap,
              children: [
                if (showsIcon) Icon(kind.icon, size: _iconSize, color: kind.color),
                Expanded(child: _title(context, kind.title, secondary)),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_valueText(latest), style: AppText.title(context).copyWith(fontWeight: FontWeight.w600)),
            ),
            if (latest != null)
              Text(
                _caption(latest, norm),
                style: AppText.caption(context).copyWith(color: _color(context, latest, norm)),
              )
            else
              Text(
                tr('Keine Werte in den letzten 7 Tagen'),
                style: AppText.caption(context).copyWith(color: secondary),
              ),
            if (entry.style != HealthWidgetStyle.value && series.length >= 2)
              SizedBox(
                height: entry.style == HealthWidgetStyle.month ? 70 : 44,
                child: _MiniChart(series: series, norm: norm, color: kind.color),
              ),
          ],
        ),
      ),
    );
  }
}

double _x(CalendarDay day) => day.referenceDate.millisecondsSinceEpoch / Duration.millisecondsPerDay;

class _MiniChart extends StatelessWidget {
  const _MiniChart({required this.series, required this.norm, required this.color});

  final List<DayValue> series;
  final PersonalNorm? norm;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final norm = this.norm;
    final values = [
      for (final point in series) point.value,
      if (norm != null) ...[norm.low, norm.high],
    ];
    return ExcludeSemantics(
      child: LineChart(
        LineChartData(
          minY: values.reduce(math.min),
          maxY: values.reduce(math.max),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final point in series) FlSpot(_x(point.day), point.value)],
              color: color,
              barWidth: 2,
              isCurved: true,
              preventCurveOverShooting: true,
              dotData: const FlDotData(show: false),
            ),
          ],
          rangeAnnotations: RangeAnnotations(horizontalRangeAnnotations: [if (norm != null) _band(norm)]),
          titlesData: const FlTitlesData(show: false),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
        ),
      ),
    );
  }
}

/// Verlauf eines Werts über 30 oder 90 Tage mit eigenem Bereich (Port von `HealthMetricDetail`).
class HealthMetricDetail extends StatefulWidget {
  const HealthMetricDetail({super.key, required this.kind, required this.data});

  final HealthWidget kind;
  final HealthData data;

  @override
  State<HealthMetricDetail> createState() => _HealthMetricDetailState();
}

class _HealthMetricDetailState extends State<HealthMetricDetail> {
  int _window = 30;

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final series = widget.data.series(kind, window: _window);
    final norm = widget.data.norm(kind);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final latest = series.lastOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(kind.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: norm == null
                ? tr('Dein üblicher Bereich erscheint ab 7 Tagen mit Werten.')
                : tr('Grau: dein üblicher Bereich (Ø {0}, {1} Tage).', [_value(kind, norm.mean), norm.count]),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 30, label: SegmentLabel(tr('30 Tage'))),
                      ButtonSegment(value: 90, label: SegmentLabel(tr('90 Tage'))),
                    ],
                    selected: {_window},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) => setState(() => _window = selection.first),
                  ),
                ),
              ),
              if (series.length >= 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 16, 12),
                  child: SizedBox(
                    height: 200,
                    child: LineChart(
                      LineChartData(
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (final point in series) FlSpot(_x(point.day), Units.number(point.value, kind.unit)),
                            ],
                            color: kind.color,
                            barWidth: 2,
                            isCurved: true,
                            preventCurveOverShooting: true,
                            dotData: FlDotData(
                              getDotPainter: (spot, percent, bar, index) =>
                                  FlDotCirclePainter(radius: 2, color: kind.color, strokeWidth: 0),
                            ),
                          ),
                        ],
                        rangeAnnotations: RangeAnnotations(
                          horizontalRangeAnnotations: [if (norm != null) _band(norm, alpha: 0.15, unit: kind.unit)],
                        ),
                        titlesData: FlTitlesData(
                          topTitles: AxisTitles(),
                          rightTitles: AxisTitles(),
                          bottomTitles: AxisTitles(),
                          leftTitles: valueAxis(reservedSize: 40),
                        ),
                        borderData: FlBorderData(show: false),
                      ),
                    ),
                  ),
                )
              else
                ListTile(
                  title: Text(tr('Zu wenige Werte für einen Verlauf.'), style: TextStyle(color: secondary)),
                ),
            ],
          ),
          FormSection(
            header: tr('Werte'),
            footer: latest != null && widget.data.isEstimated(kind, latest.day)
                ? tr('Aus Dauer und Intensität deiner Trainings geschätzt.')
                : null,
            children: [
              LabeledRow(label: tr('Tage mit Werten'), value: tr('{0} von {1}', [series.length, _window])),
              if (latest != null)
                LabeledRow(label: tr('Zuletzt ({0})', [shortDate(latest.day)]), value: _value(kind, latest.value)),
              if (series.isNotEmpty)
                LabeledRow(
                  label: tr('Schnitt'),
                  value: _value(kind, series.fold(0.0, (sum, point) => sum + point.value) / series.length),
                ),
              LabeledRow(label: tr('Quelle'), value: kind.sources),
            ],
          ),
        ],
      ),
    );
  }
}

/// Widgets hinzufügen, entfernen, ein-/ausblenden, sortieren und die Darstellung wählen (Port von
/// `HealthDashboardEditor`).
class HealthDashboardEditor extends ConsumerWidget {
  const HealthDashboardEditor({super.key, required this.available});

  final Set<HealthWidget> available;

  void _change(WidgetRef ref, void Function(HealthDashboard dashboard) change) {
    final settings = ref.read(coachSettingsProvider);
    final dashboard = HealthDashboard.fromJson(settings.healthDashboard.toJson()) ?? HealthDashboard();
    change(dashboard);
    settings.healthDashboard = dashboard;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(coachSettingsProvider).healthDashboard;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final addable = [
      for (final kind in HealthWidget.values)
        if (!dashboard.contains(kind)) kind,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Übersicht anpassen')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Im Gesundheitsbereich'),
            footer: tr('Ziehen zum Sortieren, Auge zum Ein- und Ausblenden, Papierkorb zum Entfernen.'),
            children: [
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) =>
                    _change(ref, (dashboard) => dashboard.move(fromOffsets: {from}, toOffset: to > from ? to + 1 : to)),
                children: [
                  for (final (index, entry) in dashboard.entries.indexed)
                    ListTile(
                      key: ValueKey(entry.kind),
                      leading: IconButton(
                        tooltip: entry.hidden ? tr('Einblenden') : tr('Ausblenden'),
                        icon: Icon(
                          entry.hidden ? Icons.visibility_off : Icons.visibility,
                          color: entry.hidden ? secondary : Theme.of(context).colorScheme.primary,
                        ),
                        onPressed: () => _change(ref, (dashboard) => dashboard.setHidden(entry.kind, !entry.hidden)),
                      ),
                      title: Row(
                        spacing: 6,
                        children: [
                          Icon(entry.kind.icon, size: 18, color: entry.kind.color),
                          Flexible(
                            child: Text(entry.kind.title, style: TextStyle(color: entry.hidden ? secondary : null)),
                          ),
                        ],
                      ),
                      subtitle: available.contains(entry.kind)
                          ? null
                          : Text(tr('keine Daten ({0})', [entry.kind.sources]), style: AppText.caption(context)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PopupMenuButton<HealthWidgetStyle>(
                            tooltip: tr('Darstellung'),
                            initialValue: entry.style,
                            onSelected: (style) => _change(ref, (dashboard) => dashboard.setStyle(entry.kind, style)),
                            itemBuilder: (_) => [
                              for (final style in HealthWidgetStyle.values)
                                PopupMenuItem(value: style, child: Text(style.label)),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(entry.style.label, style: AppText.caption(context)),
                            ),
                          ),
                          IconButton(
                            tooltip: tr('Entfernen'),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _change(ref, (dashboard) => dashboard.remove(entry.kind)),
                          ),
                          ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
          for (final category in HealthCategory.values)
            if (addable.where((kind) => kind.category == category).toList() case final kinds when kinds.isNotEmpty)
              FormSection(
                header: tr('Hinzufügen · {0}', [category.label]),
                children: [
                  for (final kind in kinds)
                    ListTile(
                      enabled: available.contains(kind),
                      leading: Icon(kind.icon, color: kind.color),
                      title: Text(kind.title),
                      trailing: available.contains(kind)
                          ? Icon(Icons.add_circle, color: AppColors.of(context).good)
                          : Text(tr('keine Daten'), style: AppText.caption(context).copyWith(color: secondary)),
                      onTap: () => _change(ref, (dashboard) => dashboard.add(kind)),
                    ),
                ],
              ),
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Standard wiederherstellen')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: () => ref.read(coachSettingsProvider).healthDashboard = HealthDashboard(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
