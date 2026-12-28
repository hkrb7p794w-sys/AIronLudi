import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/sport_style.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../endurance/endurance_screens.dart';
import '../gear/gear_screen.dart';
import '../health/mobility_screen.dart';
import '../plan/my_week_screen.dart';
import '../plan/send_to_watch_screen.dart';
import '../plan/today_start.dart';
import 'plan_day_actions.dart';
import 'today_controller.dart';
import 'today_start_button.dart';

/// Kleine farbige Kapsel für Phase, Countdown und Hinweise.
class CoachChip extends StatelessWidget {
  const CoachChip({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: AppColors.badgeTint),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption(context).copyWith(fontWeight: FontWeight.w600, color: AppColors.textOn(context, color)),
    ),
  );
}

/// „26.10.“
String shortDate(CalendarDay day) => L10n.isEnglish
    ? GermanFormat.dayMonth(day)
    : '${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}.';

/// „Jetzt dran“: immer die erste Karte auf „Heute“, in beiden Modi gleich. Heutige Einheiten mit Soll, Ampel, eine
/// Zeile „warum“ und – wenn Regel und Plan sich widersprechen – beides mit der Entscheidung (Port von `NowSection`).
class NowSection extends ConsumerWidget {
  const NowSection({super.key, required this.snapshot, required this.focus, this.openDone, this.ranToday = false});

  final TodaySnapshot snapshot;
  final TodayFocus focus;

  /// Ansicht der Aufzeichnung zu einer erledigten Einheit (`null` = keine gefunden).
  final Widget? Function(TodayFocusItem item)? openDone;

  final bool ranToday;

  static WorkoutPlan? watchPlan(TodayFocusItem item, {required bool season}) {
    final sport = item.sport == null ? null : WorkoutSport.of(item.sport!);
    if (sport == null || (season && sport == WorkoutSport.swim)) return null;
    final text = [item.detail, item.target].where((part) => part.isNotEmpty).join(' · ');
    return GarminWorkout.plan(name: item.title, sport: sport, text: text.isEmpty ? item.title : text);
  }

  Color get _color => switch (focus.level) {
    RecoveryLevel.normal => AppPalette.green,
    RecoveryLevel.locker => AppPalette.orange,
    RecoveryLevel.pause => AppPalette.red,
    null => AppPalette.grey,
  };

  IconData get _icon {
    if (snapshot.advice?.mode == ScheduleAdviceMode.done) return Icons.verified;
    if (snapshot.advice?.mode == ScheduleAdviceMode.rest) return Icons.eco;
    return switch (focus.level) {
      RecoveryLevel.normal => Icons.check_circle,
      RecoveryLevel.locker => Icons.slow_motion_video,
      RecoveryLevel.pause => Icons.bed,
      null => Icons.help,
    };
  }

  static String countdown(int days) => switch (days) {
    0 => tr('heute'),
    1 => tr('morgen'),
    _ => tr('in {0} T.', [days]),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final plan = snapshot.plan;
    final today = plan.today;
    final theme = Theme.of(context);
    final secondary = AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    final season = settings.profile.mode == ProfileMode.season;
    final loggedIn = ref.watch(garminConnectProvider).isLoggedIn;
    final pause = settings.activeBreak(today);
    final advice = snapshot.advice;
    final note = settings.planAdjustments.note(Weekday.of(today), inWeekOf: today);
    final slots = settings.schedule(today).slots(Weekday.of(today));
    final starts = [for (final item in focus.items) TodayStart.ofFocus(item, ref, ranToday: ranToday)];
    final paused = focus.level == RecoveryLevel.pause;
    final highlighted =
        starts.nonNulls.where((start) => start.resumesGym).firstOrNull ?? (paused ? null : starts.nonNulls.firstOrNull);
    return FormSection(
      header: tr('Jetzt dran · {0}, {1}', [tr(plan.weekday), shortDate(today)]),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Row(
                spacing: 12,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(14)),
                      child: Icon(_icon, color: AppPalette.onColor, size: 30),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WholeWordsText(
                          focus.headline,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        // Nur, wenn es nicht die Überschrift wiederholt („Normal trainieren“ / „Erholung: Normal trainieren“).
                        if (focus.level == null)
                          Text(tr('Noch keine Erholungswerte für heute'), style: secondary)
                        else if (focus.level!.label != focus.headline)
                          Text(tr('Erholung: {0}', [focus.level!.label]), style: secondary),
                      ],
                    ),
                  ),
                  if (advice != null && advice.mode != ScheduleAdviceMode.done && (slots.isNotEmpty || note != null))
                    PlanDayActions(day: today, suggested: advice.move),
                ],
              ),
              if (focus.detail.isNotEmpty) Text(focus.detail),
              // Die Begründung der Ampel – nicht der Belastungsring darüber (Rückmeldung vom 02.12.2026).
              if (focus.why case final why?)
                _IconLine(Icons.info_outline, switch (focus.level) {
                  RecoveryLevel.locker || RecoveryLevel.pause => MorningCheck.causeText(why),
                  _ => why,
                }, secondary),
              if (focus.conflict case final conflict?)
                _IconLine(
                  Icons.sync_problem,
                  conflict,
                  AppText.footnote(context)
                      .copyWith(fontWeight: FontWeight.w500, color: AppColors.of(context).cautionText),
                ),
              if (snapshot.isFromYesterday)
                _IconLine(
                  Icons.schedule,
                  tr('Noch keine {0} für heute – Einordnung mit den Werten von gestern.', [
                    AppTerms.pick(tr('Garmin-Werte'), tr('Werte')),
                  ]),
                  AppText.footnote(context).copyWith(color: AppColors.of(context).cautionText),
                ),
              if (season)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    CoachChip(text: plan.phase.rawValue, color: theme.colorScheme.primary),
                    if (plan.daysToMarathon >= 0)
                      CoachChip(text: tr('Marathon {0}', [countdown(plan.daysToMarathon)]), color: AppPalette.pink),
                    if (plan.daysToRace >= 0)
                      CoachChip(
                        text: '${settings.season.mainRaceName} ${countdown(plan.daysToRace)}',
                        color: AppPalette.teal,
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (pause != null && pause.contains(today))
          ListTile(
            leading: const Icon(Icons.luggage_outlined),
            title: Text(
              tr('Pause bis {0} – keine Erinnerungen, nichts gilt als verpasst.', [GermanFormat.date(pause.end)]),
              style: secondary,
            ),
          ),
        if (focus.items.isEmpty)
          ListTile(title: Text(season ? tr('Heute nichts Festes.') : tr('Heute nichts geplant.'), style: secondary)),
        for (final (index, item) in focus.items.indexed) ...[
          FocusItemRow(
            item: item,
            onOpen: switch (item.status) {
              SessionStatus.done || SessionStatus.partial || SessionStatus.substituted => switch (openDone?.call(
                item,
              )) {
                final screen? => () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
                null => null,
              },
              // Offene Einheit aus dem Ausdauerplan: dort stehen Ablauf, Route, Verpflegung und „An Uhr senden“.
              _ when item.id.startsWith(TodayFocus.enduranceItemPrefix) => () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => const EnduranceScreen())),
              _ => null,
            },
            footer: switch (starts[index]) {
              final start? => TodayStartButton(
                title: item.title,
                start: start,
                highlighted: identical(start, highlighted),
                paused: paused,
              ),
              null => null,
            },
          ),
          // Auf Wunsch an die Uhr; Schwimmen des Saisonplans überträgt die App automatisch (Ich › Training und Fitness › Saisonplan).
          if (watchPlan(item, season: season) case final plan? when loggedIn && item.status != SessionStatus.done)
            SendToWatchButton(plan: plan, day: snapshot.plan.today),
        ],
        if (MobilityPlanner.suggestToday(
          hasTraining: focus.items.any((item) => item.sport != null),
          recovery: focus.level,
          doneToday: settings.mobility.log.any((entry) => entry.day == snapshot.plan.today),
        ))
          ListTile(
            leading: const Icon(Icons.self_improvement),
            title: Text(tr('Mobility für heute · {0} min', [settings.mobility.minutes])),
            trailing: const DisclosureChevron(),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MobilityScreen())),
          ),
        // Wochenfokus gehört zum Saisonplan und nicht in ein eigenes Profil.
        if (season && (snapshot.today?.focus ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(snapshot.today!.focus, style: secondary),
          ),
        if (advice != null) ...[
          if (note != null)
            ListTile(
              dense: true,
              leading: const Icon(Icons.event_note),
              title: Text(tr('Heute: {0}', [note]), style: secondary),
            ),
        ],
      ],
    );
  }
}

class _IconLine extends StatelessWidget {
  const _IconLine(this.icon, this.text, this.style);

  final IconData icon;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 16, color: style.color),
      ),
      Expanded(child: Text(text, style: style)),
    ],
  );
}

/// Eine heutige Einheit: Sportart, Titel, Soll bzw. Soll/Ist, Status; Antippen zeigt den Ablauf.
class FocusItemRow extends StatefulWidget {
  const FocusItemRow({super.key, required this.item, this.onOpen, this.footer});

  final Widget? footer;

  final TodayFocusItem item;

  /// Erledigt mit Aufzeichnung: Antippen öffnet sie (wie unter „Aktivitäten“) statt den Ablauf aufzuklappen.
  final VoidCallback? onOpen;

  @override
  State<FocusItemRow> createState() => _FocusItemRowState();
}

class _FocusItemRowState extends State<FocusItemRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final secondary = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final status = item.status;
    final row = InkWell(
      onTap: widget.onOpen ?? (item.detail.isEmpty ? null : () => setState(() => _expanded = !_expanded)),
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
                SportIcon(symbol: item.sport?.symbol ?? 'leaf.fill', color: item.sport?.color ?? AppPalette.tealLight),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      WholeWordsText(item.title, style: AppText.headline(context)),
                      if (item.target.isNotEmpty) Text(item.target, style: secondary),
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
                if (status != null && status != SessionStatus.open && status != SessionStatus.planned)
                  SessionStatusBadge(status: status),
                if (widget.onOpen != null) const DisclosureChevron(),
              ],
            ),
            if (_expanded && item.detail.isNotEmpty)
              Text(item.detail, style: AppText.footnote(context).copyWith(color: secondary.color)),
          ],
        ),
      ),
    );
    return switch (widget.footer) {
      final footer? => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [row, footer]),
      null => row,
    };
  }
}

/// Status einer Einheit als kleine Kapsel.
class SessionStatusBadge extends StatelessWidget {
  const SessionStatusBadge({super.key, required this.status});

  final SessionStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      SessionStatus.done => AppColors.of(context).good,
      SessionStatus.partial || SessionStatus.substituted => AppColors.of(context).caution,
      SessionStatus.missed => AppColors.of(context).alert,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return CoachChip(text: status.label, color: color);
  }
}

/// Gemeinsame Vorschlagsliste: jeder Vorschlag mit Änderungen je Tag, Regelprüfung, Übernehmen und Verwerfen.
/// Übernommene bleiben mit Rückgängig stehen, solange die Seite offen ist (Port von `SuggestionsSection`).
class SuggestionsSection extends ConsumerStatefulWidget {
  const SuggestionsSection({super.key, required this.suggestions, this.title = 'Vorschläge'});

  final List<PlanSuggestion> suggestions;
  final String title;

  @override
  ConsumerState<SuggestionsSection> createState() => _SuggestionsSectionState();
}

class _SuggestionsSectionState extends ConsumerState<SuggestionsSection> {
  final List<({String id, String title, PlanAdjustments previous})> _applied = [];

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final visible = [
      for (final suggestion in widget.suggestions)
        if (!settings.dismissedSuggestions.contains(suggestion.id) &&
            !_applied.any((entry) => entry.id == suggestion.id))
          suggestion,
    ];
    if (visible.isEmpty && _applied.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: tr(widget.title),
      children: [
        for (final entry in _applied)
          StackingTile(
            leading: const Icon(Icons.check),
            title: Text(tr('Übernommen: {0}', [entry.title])),
            trailing: TextButton(
              // Der Stand davor kennt später Übernommenes nicht: Das wird mit zurückgenommen und wieder angeboten.
              onPressed: () => setState(() {
                settings.planAdjustments = entry.previous;
                _applied.removeRange(_applied.indexOf(entry), _applied.length);
              }),
              child: Text(tr('Rückgängig')),
            ),
          ),
        for (final suggestion in visible)
          SuggestionCard(
            suggestion: suggestion,
            apply: () => setState(() {
              _applied.add((
                id: suggestion.id,
                title: suggestion.title,
                previous: PlanAdjustments.fromJson(settings.planAdjustments.toJson()) ?? PlanAdjustments(),
              ));
              settings.planAdjustments = suggestion.adjustments;
            }),
            adjust: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => NextWeekPlanScreen(monday: suggestion.week, initial: suggestion.schedule),
              ),
            ),
            dismiss: () {
              final dismissed = [...settings.dismissedSuggestions, suggestion.id];
              settings.dismissedSuggestions = dismissed.length > 60
                  ? dismissed.sublist(dismissed.length - 60)
                  : dismissed;
            },
          ),
      ],
    );
  }
}

/// Ein Vorschlag als Karte: Quelle, Titel, Begründung, Änderungen je Tag, was bleibt, neue Regelkonflikte.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({super.key, required this.suggestion, required this.apply, required this.dismiss, this.adjust});

  final PlanSuggestion suggestion;
  final VoidCallback apply;
  final VoidCallback dismiss;

  /// „Anpassen“: Vorschlag als Vorbelegung im Wochenplan-Editor.
  final VoidCallback? adjust;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            suggestion.source.label.toUpperCase(),
            style: AppText.caption(context).copyWith(color: secondary.color, fontWeight: FontWeight.w600),
          ),
          Text(suggestion.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (suggestion.reason.isNotEmpty)
            Text(suggestion.reason, style: AppText.footnote(context).copyWith(color: secondary.color)),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                for (final change in suggestion.changes)
                  Semantics(
                    label: tr(
                      '{0}: {1} wird '
                      '{2}',
                      [change.weekday.long, PlanSuggestion.text(change.before), PlanSuggestion.text(change.after)],
                    ),
                    excludeSemantics: true,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${change.weekday.short}  ',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(
                            text: PlanSuggestion.text(change.before),
                            style: secondary.copyWith(decoration: TextDecoration.lineThrough),
                          ),
                          const TextSpan(text: '  →  '),
                          TextSpan(text: PlanSuggestion.text(change.after)),
                        ],
                      ),
                      style: AppText.caption(context),
                    ),
                  ),
              ],
            ),
          ),
          if (suggestion.unchanged.isNotEmpty) Text(suggestion.unchanged.join(' · '), style: secondary),
          if (suggestion.conflicts.isEmpty)
            _IconLine(
              Icons.verified_user_outlined,
              tr('Planregeln geprüft: kein neuer Konflikt'),
              AppText.caption(context).copyWith(color: AppColors.of(context).goodText),
            ),
          for (final hint in suggestion.conflicts)
            _IconLine(
              Icons.warning,
              hint.message,
              AppText.caption(context).copyWith(color: AppColors.of(context).cautionText),
            ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(onPressed: apply, child: Text(tr('Übernehmen'))),
              if (adjust case final adjust?) OutlinedButton(onPressed: adjust, child: Text(tr('Anpassen'))),
              TextButton(
                onPressed: dismiss,
                child: Text(tr('Verwerfen'), style: TextStyle(color: AppColors.of(context).alertText)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sonntags: Soll/Ist der Woche, Belastung, Höhepunkte.
class WeeklyReviewSection extends StatelessWidget {
  const WeeklyReviewSection({super.key, required this.review, required this.onOverview, this.status});

  final WeeklyReview review;
  final VoidCallback onOverview;
  final String? status;

  String get _loadText {
    final load = review.load;
    final increase = load.increase;
    if (increase == null) return tr('Belastung der letzten 7 Tage: {0}', [load.last.toInt()]);
    final percent = (increase * 100).round();
    return tr('Belastung {0} ({1}{2} % zum Schnitt)', [load.last.toInt(), percent >= 0 ? '+' : '', percent]);
  }

  @override
  Widget build(BuildContext context) {
    final progress = review.progress;
    final secondary = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return FormSection(
      header: tr('Wochenrückblick'),
      footer: tr(
        'Belastung: Wert der Uhr, sonst aus Dauer × Intensität geschätzt; Vergleich mit dem Schnitt der drei Wochen '
        'davor.',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(progress.text, style: AppText.headline(context)),
              LiquidProgressBar(
                value: progress.fraction.clamp(0, 1),
                color: progress.fraction >= 1 ? AppColors.of(context).good : null,
              ),
            ],
          ),
        ),
        if (review.missed.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.cancel_outlined),
            title: Text(tr('Verpasst: {0}', [review.missed.join(', ')]), style: secondary),
          ),
        ListTile(leading: const Icon(Icons.speed), title: Text(_loadText)),
        for (final line in review.highlights)
          ListTile(
            leading: const Icon(Icons.star, color: AppPalette.amber),
            title: Text(line),
          ),
        ListTile(
          leading: const Icon(Icons.calendar_view_week),
          title: Text(tr('Diese Woche, Ziele und Verlauf')),
          subtitle: status == null ? null : Text(status!),
          trailing: const DisclosureChevron(),
          onTap: onOverview,
        ),
        ListTile(
          leading: const Icon(Icons.edit_calendar),
          title: Text(tr('Nächste Woche planen')),
          textColor: Theme.of(context).colorScheme.primary,
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const NextWeekPlanScreen())),
        ),
      ],
    );
  }
}

/// Hinweise, die heute zählen, als kleine Chips; Antippen öffnet die Einzelheiten.
class TodayHintsSection extends ConsumerWidget {
  const TodayHintsSection({super.key, required this.snapshot, required this.activities, required this.days});

  final TodaySnapshot snapshot;
  final List<GarminActivity> activities;
  final List<DailyMetrics> days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final today = snapshot.plan.today;
    final run = LoadCheck.running(activities, today: today);
    final sleep = DateTime.now().hour >= 17
        ? SleepCoach.report(days: days, settings: settings.sleep, goal: settings.profile.goal, today: today)
        : null;
    final load = snapshot.load;
    final loadWarning = load?.warning;
    final gear = dueGear(settings.gear, activities);
    if (run.warning == null && loadWarning == null && sleep == null && gear.isEmpty) return const SizedBox.shrink();
    void open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    return FormSection(
      header: tr('Hinweise'),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            spacing: 8,
            children: [
              if (sleep != null)
                _HintChip(
                  text: tr('Ins Bett um {0}', [SleepCoach.clock(sleep.bedtimeMinutes)]),
                  icon: Icons.bedtime,
                  color: AppPalette.indigo,
                ),
              if (gear.firstOrNull case final item?)
                _HintChip(
                  text: gear.length == 1 ? tr('{0} wechseln', [item.name]) : tr('{0} Teile wechseln', [gear.length]),
                  icon: Icons.build_outlined,
                  color: AppColors.of(context).caution,
                  onTap: () => open(const GearScreen()),
                ),
              if (run.warning case final warning?)
                _HintChip(
                  text: tr('Laufumfang +{0} %', [((run.increase ?? 0) * 100).round()]),
                  icon: Icons.warning,
                  color: AppColors.of(context).caution,
                  onTap: () =>
                      open(HintPage(title: tr('Laufumfang'), text: warning, ruleIDs: const ['run.progression'])),
                ),
              if (loadWarning != null && load != null)
                _HintChip(
                  text: tr('Belastung +{0} %', [((load.increase ?? 0) * 100).round()]),
                  icon: Icons.speed,
                  color: AppColors.of(context).caution,
                  onTap: () => open(
                    HintPage(
                      title: tr('Wochenbelastung'),
                      text: loadWarning,
                      ruleIDs: load.evidenceIDs,
                      bySport: load.bySport,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({required this.text, required this.icon, required this.color, this.onTap});

  final String text;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color.withValues(alpha: AppColors.badgeTint),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(icon, size: 16, color: AppColors.textOn(context, color)),
            Text(
              text,
              style: TextStyle(fontWeight: FontWeight.w500, color: AppColors.textOn(context, color)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Einzelheiten eines Hinweises mit Grundlage.
class HintPage extends StatelessWidget {
  const HintPage({super.key, required this.title, required this.text, required this.ruleIDs, this.bySport = const {}});

  final String title;
  final String text;
  final List<String> ruleIDs;
  final Map<TrainingSport, double> bySport;

  @override
  Widget build(BuildContext context) {
    final sorted = bySport.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        children: [
          FormSection(children: [ListTile(title: Text(text))]),
          if (sorted.isNotEmpty)
            FormSection(
              header: tr('Letzte 7 Tage je Sportart'),
              children: [
                for (final entry in sorted) LabeledRow(label: entry.key.label, value: '${entry.value.toInt()}'),
              ],
            ),
        ],
      ),
    );
  }
}

/// Symbol für eine Sportart des Tagesplans (Saisonplan).
IconData todayPlanIcon(TodayPlanSport sport) => switch (sport) {
  TodayPlanSport.swim => AppSymbols.of('figure.pool.swim'),
  TodayPlanSport.bike => AppSymbols.of('figure.outdoor.cycle'),
  TodayPlanSport.run => AppSymbols.of('figure.run'),
  TodayPlanSport.strength => AppSymbols.of('dumbbell.fill'),
  TodayPlanSport.rest => Icons.eco,
};
