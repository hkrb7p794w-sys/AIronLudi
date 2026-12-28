import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/sport_style.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../activities/activities_screen.dart';
import '../activities/activity_detail_screen.dart';
import '../activities/activity_parts.dart';
import '../game/game_views.dart';
import '../plan/start_unit.dart';
import '../plan/today_start.dart';
import 'now_views.dart';
import 'today_controller.dart';
import 'today_start_button.dart';

/// Eine Zeile des Saisonplans: Sportart, Titel, Hinweis, erledigt; Antippen zeigt den Ablauf.
class TodayItemRow extends StatefulWidget {
  const TodayItemRow({super.key, required this.item, this.start});

  final TodayPlanItem item;
  final UnitStart? start;

  @override
  State<TodayItemRow> createState() => _TodayItemRowState();
}

class _TodayItemRowState extends State<TodayItemRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final secondary = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final color = switch (item.sport) {
      TodayPlanSport.swim => TrainingSport.swim.color,
      TodayPlanSport.bike => TrainingSport.bike.color,
      TodayPlanSport.run => TrainingSport.run.color,
      TodayPlanSport.strength => TrainingSport.strength.color,
      TodayPlanSport.rest => AppPalette.tealLight,
    };
    return Semantics(
      hint: item.detail.isEmpty ? null : tr('Doppeltippen zeigt den Ablauf'),
      child: InkWell(
        onTap: item.detail.isEmpty ? null : () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
                    child: Icon(todayPlanIcon(item.sport), color: AppPalette.onColor, size: 18),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              if (item.day case final day?)
                                TextSpan(
                                  text: '$day  ',
                                  style: AppText.caption(context)
                                      .copyWith(color: secondary.color, fontWeight: FontWeight.bold),
                                ),
                              TextSpan(text: item.title, style: AppText.headline(context)),
                            ],
                          ),
                        ),
                        if (item.caption.isNotEmpty) Text(item.caption, style: secondary),
                        if (item.chip.isNotEmpty)
                          CoachChip(
                            text: tr(item.chip),
                            color: item.chip == 'nur locker bewegen'
                                ? AppColors.of(context).alert
                                : AppColors.of(context).caution,
                          ),
                      ],
                    ),
                  ),
                  if (item.done)
                    Icon(Icons.check_circle, color: AppColors.of(context).good, semanticLabel: tr('erledigt')),
                  if (widget.start case final start?)
                    IconButton(
                      tooltip: '${item.title}: ${start.label}',
                      iconSize: 32,
                      icon: Icon(Icons.play_circle_fill, color: Theme.of(context).colorScheme.primary),
                      onPressed: () => startFromToday(context, start),
                    ),
                ],
              ),
              if (_expanded && item.detail.isNotEmpty)
                Text(item.detail, style: AppText.footnote(context).copyWith(color: secondary.color)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saisonplan: offene Läufe ohne festen Tag und Ausfälle (die heutigen Einheiten stehen in „Jetzt dran“).
class SeasonOpenSections extends ConsumerWidget {
  const SeasonOpenSections({super.key, required this.today, this.ranToday = false});

  final TodayPlan today;
  final bool ranToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      if (today.open.isNotEmpty)
        FormSection(
          header: tr('Noch offen · ohne festen Tag'),
          footer: today.hint.isEmpty ? null : today.hint,
          children: [
            for (final item in today.open)
              TodayItemRow(
                item: item,
                start: TodayStart.ofSeason(item, ref, ranToday: ranToday)?.primary,
              ),
          ],
        ),
      if (today.skipped.isNotEmpty)
        FormSection(
          header: tr('Fällt diese Woche aus'),
          children: [for (final item in today.skipped) TodayItemRow(item: item)],
        ),
    ],
  );
}

/// Alles, was nicht nur heute zählt: Rest der Woche, Wochenziele, eigene Ziele, Import-Hinweise
/// (Port von `WeekOverviewView`).
class WeekOverviewScreen extends ConsumerWidget {
  const WeekOverviewScreen({super.key, required this.snapshot, required this.activities, required this.gymDays});

  final TodaySnapshot snapshot;
  final List<GarminActivity> activities;
  final Set<CalendarDay> gymDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final imported = settings.importedNotes;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Diese Woche'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (settings.profile.mode == ProfileMode.season) ...[
            if (snapshot.today case final today? when today.rest.isNotEmpty)
              FormSection(
                header: tr('Rest der Woche'),
                children: [for (final item in today.rest) TodayItemRow(item: item)],
              ),
            _WeekSection(plan: snapshot.plan),
          ] else ...[
            _PersonalWeekStrip(
              schedule: settings.schedule(snapshot.plan.today),
              sessions: snapshot.sessions,
              activityDays: {
                for (final activity in activities)
                  if ((activity.durationSeconds ?? 0) >= 600) ?activity.day,
                ...gymDays,
              },
            ),
            _PersonalGoalSection(snapshot: snapshot, activities: activities),
          ],
          MotivationSections(
            snapshot: snapshot,
            activities: activities,
            gym: const [],
            gymDays: gymDays,
            showsCompanion: false,
          ),
          if (imported != null)
            FormSection(
              header: tr('Vom KI-Coach (Import vom {0})', [shortDate(imported.day)]),
              children: [
                for (final text in imported.texts) ListTile(leading: const Icon(Icons.auto_awesome), title: Text(text)),
                ListTile(
                  title: Text(tr('Hinweise entfernen'), style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () => settings.importedNotes = null,
                ),
              ],
            ),
          if (activities.isNotEmpty)
            FormSection(
              header: tr('Letzte Aktivitäten'),
              children: [
                for (final activity in ([
                  ...activities,
                ]..sort((a, b) => (b.startLocal ?? '').compareTo(a.startLocal ?? ''))).take(5))
                  ActivitySummaryRow(
                    activity: activity,
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: activity))),
                  ),
                ListTile(
                  title: Text(tr('Alle Aktivitäten')),
                  trailing: const DisclosureChevron(),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ActivitiesScreen(initialScope: ActivitiesScope.mine)),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _WeekSection extends StatelessWidget {
  const _WeekSection({required this.plan});

  final PlanState plan;

  @override
  Widget build(BuildContext context) {
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return FormSection(
      header: tr('Woche ({0}, noch {1} Tage)', [tr(plan.weekday), plan.daysLeftInWeek]),
      footer: plan.weekOpen.isEmpty ? null : tr('Noch offen: {0}', [plan.weekOpen.join(', ')]),
      children: [
        for (final item in plan.targets)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(item.target.label)),
                    Text(
                      '${item.done} / ${item.target.minimum == item.target.maximum ? '${item.target.minimum}' : '${item.target.minimum}–${item.target.maximum}'}',
                      style: AppText.callout(context).copyWith(color: secondary.color),
                    ),
                  ],
                ),
                LiquidProgressBar(
                  value: item.percent / 100,
                  color: item.done >= item.target.minimum ? AppColors.of(context).good : null,
                ),
                if (item.target.detail.isNotEmpty) Text(item.target.detail, style: secondary),
              ],
            ),
          ),
        if (plan.todayFixed.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(tr('Heute laut Wochenrahmen'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          for (final item in plan.todayFixed)
            ListTile(
              dense: true,
              leading: Icon(item.done ? Icons.check_circle : Icons.circle_outlined),
              title: Text(
                item.text,
                style: item.done ? AppText.callout(context).copyWith(color: secondary.color) : null,
              ),
            ),
        ],
      ],
    );
  }
}

enum _DayState { done, partial, today, planned, missed, rest, extra }

/// Die sieben Tage der Woche: geplant, erledigt (Soll/Ist je Einheit), frei.
class _PersonalWeekStrip extends StatelessWidget {
  const _PersonalWeekStrip({required this.schedule, required this.sessions, required this.activityDays});

  final WeekSchedule schedule;
  final SessionWeek? sessions;

  /// Tage mit Training (ab 10 Minuten) – an freien Tagen als Extra markiert.
  final Set<CalendarDay> activityDays;

  _DayState _state({required bool planned, required CalendarDay day, required CalendarDay today}) {
    final results = sessions?.resultsOn(day) ?? const <SessionResult>[];
    if (!planned || results.isEmpty) return activityDays.contains(day) ? _DayState.extra : _DayState.rest;
    if (results.every((result) => result.status == SessionStatus.done)) return _DayState.done;
    if (results.every((result) => result.status.counts)) return _DayState.partial;
    if (results.any((result) => result.status == SessionStatus.missed)) {
      return results.any((result) => result.status.counts) ? _DayState.partial : _DayState.missed;
    }
    return day == today ? _DayState.today : _DayState.planned;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = CalendarDay.today();
    final monday = today.adding(-today.weekdayIndex);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Diese Woche'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              for (final weekday in Weekday.values)
                Expanded(
                  child: () {
                    final day = monday.adding(weekday.index);
                    final slots = schedule.slots(weekday);
                    final state = _state(planned: slots.isNotEmpty, day: day, today: today);
                    final fill = switch (state) {
                      _DayState.done => AppColors.of(context).good,
                      _DayState.partial => AppColors.of(context).caution,
                      _DayState.extra => AppColors.of(context).good.withValues(alpha: 0.25),
                      _DayState.today => theme.colorScheme.primary.withValues(alpha: 0.15),
                      _DayState.planned => secondary.withValues(alpha: 0.15),
                      _DayState.missed => AppColors.of(context).alert.withValues(alpha: 0.12),
                      _DayState.rest => Colors.transparent,
                    };
                    final Widget icon = switch (state) {
                      _DayState.done => const Icon(Icons.check, size: 16, color: AppPalette.onColor),
                      _DayState.partial => const Icon(Icons.contrast, size: 16, color: AppPalette.onColor),
                      _DayState.extra => Icon(Icons.add, size: 16, color: AppColors.of(context).good),
                      _DayState.missed => Icon(Icons.close, size: 16, color: AppColors.of(context).alert),
                      _DayState.rest => Text('–', style: TextStyle(color: secondary)),
                      _ => Icon(
                        AppSymbols.of(slots.firstOrNull?.sport.symbol ?? 'circle'),
                        size: 16,
                        color: slots.firstOrNull?.sport.color ?? secondary,
                      ),
                    };
                    final label = switch (state) {
                      _DayState.done => tr('erledigt'),
                      _DayState.partial => tr('teilweise oder anders gemacht'),
                      _DayState.extra => tr('frei, außerplanmäßig trainiert'),
                      _DayState.rest => tr('frei'),
                      _DayState.missed => tr('verpasst'),
                      _ => slots.map((slot) => slot.title).join(', '),
                    };
                    return Semantics(
                      label: '${weekday.long}: $label',
                      excludeSemantics: true,
                      child: Column(
                        spacing: 6,
                        children: [
                          Text(
                            weekday.short,
                            style: AppText.caption(context).copyWith(
                              fontWeight: FontWeight.w600,
                              color: day == today ? theme.colorScheme.primary : secondary,
                            ),
                          ),
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: fill,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: state == _DayState.today ? theme.colorScheme.primary : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: icon,
                          ),
                        ],
                      ),
                    );
                  }(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Fortschritt zu den eigenen Zielen: Wettkampf, Ruhepuls, Laufstrecke.
class _PersonalGoalSection extends ConsumerWidget {
  const _PersonalGoalSection({required this.snapshot, required this.activities});

  final TodaySnapshot snapshot;
  final List<GarminActivity> activities;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(coachSettingsProvider).profile;
    final today = CalendarDay.today();
    final targets = profile.targets;
    final distances = [
      for (final activity in activities)
        if (activity.sport == ActivitySport.run && (activity.day ?? today.adding(-999)) >= today.adding(-28))
          ?activity.distanceMeters,
    ];
    final longestRun = distances.isEmpty ? null : distances.reduce((a, b) => a > b ? a : b) / 1000;
    final event = profile.event;
    if (event == null && targets.restingHeartRate == null && targets.runDistanceKilometers == null) {
      return const SizedBox.shrink();
    }
    Widget row(IconData icon, String title, String value) => ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
    return FormSection(
      header: tr('Deine Ziele'),
      children: [
        if (event != null)
          () {
            final days = today.daysUntil(event.date);
            return row(
              Icons.sports_score,
              event.name,
              days > 0 ? tr('noch {0} Tage', [days]) : (days == 0 ? tr('heute') : tr('vorbei')),
            );
          }(),
        if (targets.restingHeartRate case final target?) ...[
          row(
            Icons.favorite,
            tr('Ruhepuls'),
            tr('{0} → {1} bpm', [
              snapshot.measured?.restingHeartRate == null
                  ? '–'
                  : tr('{0} bpm', [snapshot.measured!.restingHeartRate!.round()]),
              target,
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              GoalRules.restingHeartRateOutlook(current: snapshot.measured?.restingHeartRate, target: target),
              style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
        if (targets.runDistanceKilometers case final target?)
          row(
            Icons.directions_run,
            tr('Längster Lauf (4 Wochen)'),
            tr('{0} von {1} km', [
              longestRun == null ? '–' : GermanFormat.decimal(longestRun),
              GermanFormat.decimal(target),
            ]),
          ),
      ],
    );
  }
}
