import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/garmin/power_curve_service.dart';
import '../../services/providers.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../activities/activity_detail_screen.dart';

/// Rad-Leistungskurve: beste Watt über 5 Sekunden bis 60 Minuten, letzte sechs Wochen gegen das letzte halbe Jahr.
class PowerCurveScreen extends ConsumerStatefulWidget {
  const PowerCurveScreen({super.key});

  @override
  ConsumerState<PowerCurveScreen> createState() => _PowerCurveScreenState();
}

class _PowerCurveScreenState extends ConsumerState<PowerCurveScreen> {
  static const _recentDays = 42;

  List<GarminActivity> _activities = const [];
  PowerCurveState? _state;
  String? _error;
  int? _loading;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final activities = await ref.read(activityRepositoryProvider).all();
      final state = await ref.read(powerCurveServiceProvider).refresh(activities, today: CalendarDay.today());
      if (!mounted) return;
      setState(() {
        _activities = activities;
        _state = state;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _loadMissing() async {
    setState(() => _loading = 0);
    String? problem;
    try {
      final state = await ref
          .read(powerCurveServiceProvider)
          .loadMissing(
            _activities,
            today: CalendarDay.today(),
            onProgress: (done) {
              if (mounted) setState(() => _loading = done);
            },
          );
      if (mounted) setState(() => _state = state);
    } on Object {
      problem = tr('Garmin ist gerade nicht erreichbar. Versuche es später erneut.');
    }
    if (!mounted) return;
    setState(() => _loading = null);
    if (problem != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
  }

  void _open(int id) {
    final activity = _activities.where((activity) => activity.id == id).firstOrNull;
    if (activity == null) return;
    unawaited(
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Leistungskurve'))),
      body: switch ((state, _error)) {
        (_, final error?) => ListView(
          children: [
            FormSection(
              children: [
                ListTile(title: Text(tr('Laden hat nicht geklappt')), subtitle: Text(error)),
                ListTile(leading: const Icon(Icons.refresh), title: Text(tr('Erneut versuchen')), onTap: _load),
              ],
            ),
          ],
        ),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final state?, _) => _content(context, state),
      },
    );
  }

  Widget _content(BuildContext context, PowerCurveState state) {
    final all = PowerCurve.curve(state.reports);
    final recent = PowerCurve.curve(state.reports, since: CalendarDay.today().adding(-_recentDays));
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (all.isEmpty)
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Noch keine Fahrt mit Watt')),
                subtitle: Text(
                  state.pending > 0
                      ? tr('Lade unten die Dateien deiner Fahrten von Garmin.')
                      : tr('Fahre mit einem Wattmesser oder in AIronQuads, dann erscheint hier deine Kurve.'),
                ),
              ),
            ],
          )
        else ...[
          FormSection(
            footer: tr('Durchgezogen: letzte 6 Wochen. Gestrichelt: letztes halbes Jahr.'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                child: _CurveChart(all: all, recent: recent),
              ),
            ],
          ),
          FormSection(
            header: tr('Bestwerte im letzten halben Jahr'),
            children: [
              for (final MapEntry(key: seconds, value: best) in all.entries)
                ListTile(
                  key: ValueKey('leistung:$seconds'),
                  title: Text('${PowerCurve.label(seconds)}: ${best.watts} W'),
                  subtitle: Text(
                    [
                      GermanFormat.date(best.day),
                      ?best.name,
                      switch (recent[seconds]) {
                        null => tr('keine Fahrt in 6 Wochen'),
                        final now when now.watts == best.watts => tr('aktuell'),
                        final now => tr('zuletzt {0} W', [now.watts]),
                      },
                    ].join(' · '),
                  ),
                  trailing: const DisclosureChevron(),
                  onTap: () => _open(best.activityID),
                ),
            ],
          ),
        ],
        if (state.pending > 0)
          FormSection(
            footer: tr('Lädt je Durchgang bis zu {0} Dateien von Garmin.', [PowerCurveService.maxDownloads]),
            children: [
              ListTile(
                key: const ValueKey('leistung:laden'),
                leading: const Icon(Icons.download_outlined),
                title: Text(
                  state.pending == 1
                      ? tr('1 weitere Fahrt auswerten')
                      : tr('{0} weitere Fahrten auswerten', [state.pending]),
                ),
                subtitle: _loading == null ? null : Text(tr('{0} geladen …', [_loading])),
                trailing: _loading == null
                    ? null
                    : const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                enabled: _loading == null,
                onTap: _loadMissing,
              ),
            ],
          ),
      ],
    );
  }
}

class _CurveChart extends StatelessWidget {
  const _CurveChart({required this.all, required this.recent});

  final Map<int, PowerBest> all;
  final Map<int, PowerBest> recent;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final muted = AppColors.muted(context);
    // Gleiche Abstände je Dauer (die Zeit ist in Wahrheit etwa logarithmisch).
    List<FlSpot> spots(Map<int, PowerBest> curve) => [
      for (final (index, seconds) in PowerCurve.durations.indexed)
        if (curve[seconds] case final best?) FlSpot(index.toDouble(), best.watts.toDouble()),
    ];
    final top = all.values.map((best) => best.watts).reduce(math.max);
    final step = top > 800 ? 200.0 : 100.0;
    return Semantics(
      label: tr(
        'Leistungskurve: '
        '{0}',
        [
          [
            for (final MapEntry(:key, :value) in all.entries) tr('{0} {1} Watt', [PowerCurve.label(key), value.watts]),
          ].join(', '),
        ],
      ),
      child: SizedBox(
        height: 220,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: PowerCurve.durations.length - 1,
            minY: 0,
            maxY: (top / step).ceil() * step,
            lineBarsData: [
              LineChartBarData(
                spots: spots(all),
                color: muted,
                barWidth: 2,
                dashArray: const [6, 4],
                dotData: const FlDotData(show: false),
              ),
              if (recent.isNotEmpty) LineChartBarData(spots: spots(recent), color: color, barWidth: 3),
            ],
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: valueAxis(reservedSize: 44, interval: step),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: AxisLabel.reservedSize(context),
                  getTitlesWidget: (value, meta) {
                    final index = value.round();
                    // Jede zweite Dauer, damit die Beschriftung auch auf schmalen Telefonen passt.
                    if (index.isEven || index < 0 || index >= PowerCurve.durations.length) return const SizedBox();
                    return SideTitleWidget(meta: meta, child: AxisLabel(PowerCurve.label(PowerCurve.durations[index])));
                  },
                ),
              ),
            ),
            gridData: FlGridData(drawVerticalLine: false, horizontalInterval: step),
            borderData: FlBorderData(show: false),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipItems: (touched) => [
                  for (final spot in touched)
                    LineTooltipItem(
                      '${PowerCurve.label(PowerCurve.durations[spot.x.round()])}: ${spot.y.round()} W',
                      AppText.caption(context).copyWith(color: AppPalette.onColor),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
