import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/reminders/bedtime_reminder.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../health/value_sources.dart';

/// Schlaf-Coach: Bedarf für heute Nacht, Schlafenszeit, Verlauf der letzten zwei Wochen, Hinweise und Einstellungen
/// (Port von `SleepCoachView`).
class SleepCoachScreen extends ConsumerStatefulWidget {
  const SleepCoachScreen({super.key});

  @override
  ConsumerState<SleepCoachScreen> createState() => _SleepCoachScreenState();
}

class _SleepCoachScreenState extends ConsumerState<SleepCoachScreen> {
  List<DailyMetrics> _days = const [];
  String? _scheduled;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final today = CalendarDay.today();
    final days = await ref.read(metricsRepositoryProvider).range(from: today.adding(-60), to: today);
    if (!mounted) return;
    setState(() {
      _days = days;
      _loaded = true;
    });
  }

  Future<void> _fetch() async {
    await ref.read(appModelProvider).syncNow();
    if (mounted) await _load();
  }

  void _change(CoachSettings settings, void Function(SleepSettings sleep) update) {
    final sleep = settings.sleep;
    update(sleep);
    settings.sleep = sleep;
  }

  Future<void> _pickTime(CoachSettings settings, {required bool free}) async {
    final sleep = settings.sleep;
    final picked = await showTimePicker(
      context: context,
      initialTime: free
          ? TimeOfDay(hour: sleep.freeWakeHour, minute: sleep.freeWakeMinute)
          : TimeOfDay(hour: sleep.wakeHour, minute: sleep.wakeMinute),
    );
    if (picked == null) return;
    _change(settings, (sleep) {
      if (free) {
        sleep
          ..freeWakeHour = picked.hour
          ..freeWakeMinute = picked.minute;
      } else {
        sleep
          ..wakeHour = picked.hour
          ..wakeMinute = picked.minute;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final sleep = settings.sleep;
    final today = CalendarDay.today();
    final report = SleepCoach.report(days: _days, settings: sleep, goal: settings.profile.goal, today: today);
    // Erinnerung neu planen, wenn sich Einstellungen oder Schlafenszeit ändern.
    final key = '${sleep.toJson()}-${report?.bedtimeMinutes}';
    if (key != _scheduled) {
      _scheduled = key;
      unawaited(
        BedtimeReminder.schedule(
          ref.read(notificationCenterProvider),
          settings: sleep,
          bedtimeMinutes: report?.bedtimeMinutes,
        ),
      );
    }
    final theme = Theme.of(context);
    final secondary = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    String clock(int hour, int minute) => GermanFormat.clock(hour, minute, padded: true);
    final recent = [
      for (final night in _days)
        if (night.day >= today.adding(-13) && (night.sleepSeconds ?? 0) > 0) night,
    ]..sort((a, b) => a.day.compareTo(b.day));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Schlaf-Coach'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (report != null) ...[
            FormSection(
              header: tr('Heute Nacht'),
              children: [
                ListTile(
                  title: Text(
                    tr('Heute um {0} ins Bett', [SleepCoach.clock(report.bedtimeMinutes)]),
                    style: AppText.title(context).copyWith(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    tr(
                      'Für {0} Stunden Schlaf bis '
                      '{1}, inklusive etwa {2} Minuten '
                      'zum Einschlafen.',
                      [
                        GermanFormat.decimal(report.tonightMinutes / 60),
                        SleepCoach.clock(report.nextWakeMinutes),
                        SleepCoach.latencyMinutes,
                      ],
                    ),
                  ),
                ),
                LabeledRow(
                  label: tr('Schnitt {0} Nächte', [report.nights]),
                  value: '${GermanFormat.decimal(report.averageHours)} h',
                ),
                if (report.debtHours > 0)
                  LabeledRow(label: tr('Unter deinem Ziel'), value: '${GermanFormat.decimal(report.debtHours)} h'),
                if (report.bedtimeSpreadMinutes case final spread?)
                  LabeledRow(label: tr('Schwankung Einschlafzeit'), value: tr('± {0} min', [spread.toInt()])),
              ],
            ),
            FormSection(
              header: tr('Hinweise'),
              children: [
                for (final tip in report.tips)
                  ListTile(
                    leading: Icon(tip.id == 'good' ? Icons.check_circle : Icons.bedtime_outlined),
                    title: Text(tip.text),
                  ),
              ],
            ),
          ] else
            FormSection(
              children: [
                MissingValuesNotice(
                  loaded: _loaded,
                  unconnected: sleepSourcesText,
                  connected: tr('In den letzten 7 Tagen weniger als drei Nächte mit Schlafdaten.'),
                  onFetch: _fetch,
                ),
              ],
            ),
          if (recent.isNotEmpty)
            FormSection(
              header: tr('Letzte 14 Nächte'),
              children: [
                Semantics(
                  label: tr('Schlafdauer der letzten 14 Nächte'),
                  excludeSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                    child: SizedBox(
                      height: 160,
                      child: BarChart(
                        BarChartData(
                          maxY: math.max(
                            sleep.targetHours + 1,
                            recent.map((night) => (night.sleepSeconds ?? 0) / 3600).reduce(math.max) + 0.5,
                          ),
                          barGroups: [
                            for (final (index, night) in recent.indexed)
                              BarChartGroupData(
                                x: index,
                                barRods: [
                                  BarChartRodData(
                                    toY: (night.sleepSeconds ?? 0) / 3600,
                                    width: 12,
                                    color: (night.sleepSeconds ?? 0) / 3600 >= 7
                                        ? AppPalette.indigo
                                        : AppColors.of(context).caution,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ],
                              ),
                          ],
                          extraLinesData: ExtraLinesData(
                            horizontalLines: [
                              HorizontalLine(
                                y: sleep.targetHours,
                                color: theme.colorScheme.onSurfaceVariant,
                                strokeWidth: 1,
                                dashArray: const [4, 4],
                              ),
                            ],
                          ),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(),
                            rightTitles: const AxisTitles(),
                            leftTitles: valueAxis(reservedSize: 28),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: AxisLabel.reservedSize(context),
                                getTitlesWidget: (value, meta) => AxisBarTick(
                                  meta: meta,
                                  index: value.toInt(),
                                  count: recent.length,
                                  label: (index) => '${recent[index].day.day}',
                                ),
                              ),
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          FormSection(
            header: tr('Einstellungen'),
            footer: tr('Erwachsene brauchen regelmäßig 7–9 Stunden. Gleichmäßige Zeiten helfen am meisten.'),
            children: [
              ListTile(
                title: Text(tr('Ziel: {0} Stunden', [GermanFormat.decimal(sleep.targetHours)])),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('Ziel verringern'),
                      icon: const Icon(Icons.remove),
                      onPressed: sleep.targetHours > 7
                          ? () => _change(settings, (sleep) => sleep.targetHours -= 0.25)
                          : null,
                    ),
                    IconButton(
                      tooltip: tr('Ziel erhöhen'),
                      icon: const Icon(Icons.add),
                      onPressed: sleep.targetHours < 9
                          ? () => _change(settings, (sleep) => sleep.targetHours += 0.25)
                          : null,
                    ),
                  ],
                ),
              ),
              ListTile(
                title: Text(tr('Aufstehen')),
                trailing: Text(clock(sleep.wakeHour, sleep.wakeMinute)),
                onTap: () => _pickTime(settings, free: false),
              ),
              SwitchListTile.adaptive(
                title: Text(tr('Erinnerung 30 min vorher')),
                value: sleep.reminder,
                onChanged: (value) => _change(settings, (sleep) => sleep.reminder = value),
              ),
              SwitchListTile.adaptive(
                title: Text(tr('An freien Tagen später aufstehen')),
                value: sleep.usesFreeDayTime,
                onChanged: (value) => _change(settings, (sleep) => sleep.usesFreeDayTime = value),
              ),
              if (sleep.usesFreeDayTime) ...[
                ListTile(
                  title: Text(tr('Aufstehen (frei)')),
                  trailing: Text(clock(sleep.freeWakeHour, sleep.freeWakeMinute)),
                  onTap: () => _pickTime(settings, free: true),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<GermanState?>(
                    initialValue: sleep.state,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Bundesland')),
                    items: [
                      DropdownMenuItem(child: Text(tr('Nicht festgelegt'))),
                      for (final state in GermanState.values) DropdownMenuItem(value: state, child: Text(state.label)),
                    ],
                    onChanged: (state) => _change(settings, (sleep) => sleep.state = state),
                  ),
                ),
                if (sleep.state == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      tr('Ohne Bundesland zählen nur Wochenenden als frei.'),
                      style: AppText.footnote(context).copyWith(color: secondary.color),
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
