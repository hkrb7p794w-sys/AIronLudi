import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/training_data_reload.dart';

import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/sport_style.dart';
import '../../ui/tokens.dart';
import '../fuel/fuel_for_slot.dart';
import '../routes/route_for_slot.dart';
import 'plan_controller.dart';
import 'send_to_watch_screen.dart';
import 'start_unit.dart';

/// Farbe und Symbol je Einheit (wie `SportStyle.swift`).
extension PlannedUnitKindStyle on PlannedUnitKind {
  Color get color => switch (this) {
    PlannedUnitKind.bike || PlannedUnitKind.bikeOptional => AppPalette.orange,
    PlannedUnitKind.swim => AppPalette.blue,
    PlannedUnitKind.quality || PlannedUnitKind.easyRun || PlannedUnitKind.longRun => AppPalette.green,
    PlannedUnitKind.gym => AppPalette.purple,
  };

  String get symbol => switch (this) {
    PlannedUnitKind.bike || PlannedUnitKind.bikeOptional => 'figure.outdoor.cycle',
    PlannedUnitKind.swim => 'figure.pool.swim',
    PlannedUnitKind.quality => 'speedometer',
    PlannedUnitKind.easyRun => 'figure.run',
    PlannedUnitKind.longRun => 'road.lanes',
    PlannedUnitKind.gym => 'dumbbell.fill',
  };
}

String _short(CalendarDay day) => L10n.isEnglish
    ? GermanFormat.dayMonth(day)
    : '${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}.';

/// Plan im Saisonmodus: alle Einheiten einer Woche mit Inhalt, Woche für Woche durch die Saison (Port von `PlanView`).
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> with TrainingDataReload<PlanScreen> {
  /// Neue Aktivität, Tageswerte oder Gym-Einheit in der Datenbank (gleich aus welcher Quelle): neu laden.
  @override
  Future<void> reloadTrainingData() => _reload();

  late final PlanController _controller = PlanController(schedule: ref.read(seasonScheduleProvider))
    ..addListener(_changed);

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    final results = await (ref.read(activityRepositoryProvider).all(), ref.read(gymRepositoryProvider).all()).wait;
    if (!mounted) return;
    final settings = ref.read(coachSettingsProvider);
    _controller.update(
      activities: results.$1,
      gymDays: [for (final record in results.$2) record.session.day],
      config: settings.season,
      decisions: settings.competitionDecisions,
      routines: settings.gym.routines,
      schedule: ref.read(seasonScheduleProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Anpassung übernommen (KI, Zeitrahmen, Schwimm-Pace): der wirksame Plan ist ein anderer.
    ref.listen(seasonScheduleProvider, (_, _) => unawaited(_reload()));
    // Saisonwerte oder Wettkampf-Entscheidungen geändert: Einheiten neu aufbauen.
    ref.listen(coachSettingsProvider, (_, _) => unawaited(_reload()));
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    final controller = _controller;
    final week = controller.week;
    final info = controller.phaseInfo;
    return Scaffold(
      appBar: AppBar(
        title: CompactText(tr('Woche')),
        actions: [
          if (!controller.isCurrentWeek)
            TextButton(onPressed: () => controller.show(controller.currentWeekIndex), child: CompactText(tr('Heute'))),
          IconButton(
            tooltip: tr('Saison'),
            icon: const Icon(Icons.calendar_month),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => SeasonOverviewSheet(controller: controller),
            ),
          ),
        ],
      ),
      body: controller.schedule == null
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(tr('Kein Plan\nDer Saisonplan konnte nicht geladen werden.'), textAlign: TextAlign.center),
              ),
            )
          : week == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _WeekHeader(controller: controller, week: week),
                FormSection(
                  header: tr('Einheiten'),
                  footer: tr(
                    'Erledigt-Haken kommen aus deinen Aktivitäten (Uhr, Gesundheitsdaten) und den Krafteinheiten der App. Testwerte unter Einstellungen.',
                  ),
                  children: [
                    for (final unit in controller.units)
                      _PlanUnitRow(
                        unit: unit,
                        start: controller.isCurrentWeek && !unit.done
                            ? UnitStart.of(unit, ref, when: tr('Diese Woche'))
                            : null,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PlanUnitDetailScreen(unit: unit, week: week),
                          ),
                        ),
                      ),
                  ],
                ),
                // Die Musterwoche steht nicht mehr hier (Wunsch vom 25.11.2026): die Einheiten oben zeigen die Woche.
                if (info != null)
                  FormSection(
                    header: tr('Wenn die Zeit knapp ist'),
                    children: [ListTile(title: Text(info.prio))],
                  ),
              ],
            ),
    );
  }
}

class _WeekHeader extends StatelessWidget {
  const _WeekHeader({required this.controller, required this.week});

  final PlanController controller;
  final PlanWeek week;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return FormSection(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: tr('Vorherige Woche'),
              icon: const Icon(Icons.chevron_left),
              onPressed: controller.canGoBack ? () => controller.step(-1) : null,
            ),
            Expanded(
              child: Column(
                spacing: 2,
                children: [
                  Text(controller.weekTitle, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  Text(controller.weekRange, style: TextStyle(color: secondary)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(week.ph, style: AppText.caption(context).copyWith(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('Nächste Woche'),
              icon: const Icon(Icons.chevron_right),
              onPressed: controller.canGoForward ? () => controller.step(1) : null,
            ),
          ],
        ),
        if (controller.requiredCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              spacing: 6,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(tr('Erledigt')),
                      Text(
                        tr('{0} von {1}', [controller.doneCount, controller.requiredCount]),
                        style: TextStyle(color: secondary),
                      ),
                    ],
                  ),
                ),
                LiquidProgressBar(value: controller.doneCount / controller.requiredCount),
              ],
            ),
          ),
        if (week.f.isNotEmpty)
          ListTile(
            dense: true,
            leading: const Icon(Icons.flag_outlined),
            title: Text(week.f, style: TextStyle(color: secondary)),
          ),
      ],
    );
  }
}

class _PlanUnitRow extends StatelessWidget {
  const _PlanUnitRow({required this.unit, required this.onTap, this.start});

  final PlannedUnit unit;

  /// Direkt loslegen (laufende Woche, noch offen); Tippen auf die Zeile zeigt weiter die Einheit im Detail.
  final UnitStart? start;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: unit.kind == PlannedUnitKind.bikeOptional ? 0.7 : 1,
    child: ListTile(
      onTap: onTap,
      leading: SportIcon(symbol: unit.kind.symbol, color: unit.kind.color),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            unit.kind.label,
            style: AppText.caption(context).copyWith(fontWeight: FontWeight.w600, color: unit.kind.color),
          ),
          Text(unit.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
      subtitle: Text(unit.detail, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: unit.done
          ? Icon(Icons.check_circle, color: AppColors.of(context).good, semanticLabel: tr('erledigt'))
          : unit.decision == PlannedUnitDecision.open
          ? Icon(Icons.help_outline, color: AppColors.of(context).caution, semanticLabel: tr('Entscheidung offen'))
          : switch (start) {
              final start? => IconButton(
                tooltip: '${unit.title}: ${start.label}',
                iconSize: 32,
                icon: Icon(Icons.play_circle_fill, color: Theme.of(context).colorScheme.primary),
                onPressed: () => start.start(context),
              ),
              null => const DisclosureChevron(),
            },
    ),
  );
}

/// Alle Wochen der Saison nach Phasen; Tippen springt zur Woche.
class SeasonOverviewSheet extends StatefulWidget {
  const SeasonOverviewSheet({super.key, required this.controller});

  final PlanController controller;

  @override
  State<SeasonOverviewSheet> createState() => _SeasonOverviewSheetState();
}

class _SeasonOverviewSheetState extends State<SeasonOverviewSheet> {
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current.currentContext case final context?) {
        unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final weeks = controller.schedule?.weeks ?? const <PlanWeek>[];
    final phases = <String>[];
    for (final week in weeks) {
      if (phases.lastOrNull != week.ph) phases.add(week.ph);
    }
    final primary = Theme.of(context).colorScheme.primary;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                Text(tr('Saison'), style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Fertig'))),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                for (final phase in phases)
                  FormSection(
                    header: phase,
                    children: [
                      for (final (index, week) in weeks.indexed)
                        if (week.ph == phase)
                          ListTile(
                            key: index == controller.weekIndex ? _current : null,
                            title: Text(
                              week.monday == null ? week.w : tr('ab {0}', [_short(week.monday!)]),
                              style: TextStyle(
                                fontWeight: index == controller.currentWeekIndex ? FontWeight.bold : null,
                              ),
                            ),
                            subtitle: Text(
                              [
                                week.qc,
                                if (week.lr > 0) tr('Longrun {0} km', [GermanFormat.decimal(week.lr)]),
                                if (week.f.isNotEmpty) week.f,
                              ].where((part) => part.isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: index == controller.currentWeekIndex
                                ? Text(
                                    tr('jetzt'),
                                    style: TextStyle(fontWeight: FontWeight.bold, color: primary),
                                  )
                                : null,
                            onTap: () {
                              controller.show(index);
                              Navigator.of(context).pop();
                            },
                          ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Eine Einheit im Detail: Ablauf mit Paces/Watt, Ausrüstung, Wettkampf-Entscheidung, Grundlage (Port von
/// `PlanUnitDetailView`).
class PlanUnitDetailScreen extends ConsumerWidget {
  const PlanUnitDetailScreen({super.key, required PlannedUnit unit, required this.week}) : _opened = unit;

  /// Stand beim Öffnen; eine Wettkampf-Entscheidung auf dieser Seite ändert die Einheit ([_unit]).
  final PlannedUnit _opened;
  final PlanWeek week;

  /// Sportart für „An Uhr senden“ aus dem Text; Schwimmen kommt mit seinen Schritten (`GarminWorkout.swimPlan`).
  static WorkoutSport? watchSport(PlannedUnitKind kind) => switch (kind) {
    PlannedUnitKind.quality || PlannedUnitKind.easyRun || PlannedUnitKind.longRun => WorkoutSport.run,
    PlannedUnitKind.bike || PlannedUnitKind.bikeOptional => WorkoutSport.bike,
    PlannedUnitKind.swim || PlannedUnitKind.gym => null,
  };

  PlannedUnit _unit(CoachSettings settings, SeasonSchedule? schedule) {
    if (!_opened.isCompetition || schedule == null) return _opened;
    final units = schedule.units(
      week,
      config: settings.season,
      routines: settings.gym.routines,
      decisions: settings.competitionDecisions,
    );
    return units.where((unit) => unit.kind == _opened.kind).firstOrNull ?? _opened;
  }

  /// Heute, wenn die Woche läuft oder vorbei ist; bei künftigen Wochen ihr Montag.
  static CalendarDay defaultDay(PlanWeek week, {CalendarDay? today}) {
    final now = today ?? CalendarDay.today();
    final monday = CalendarDay.tryParse(week.w);
    if (monday == null) return now;
    return monday > now ? monday : now;
  }

  static String gymTarget(PlannedExercise exercise) {
    final reps = exercise.reps == null ? tr('{0} Sätze', [exercise.sets]) : '${exercise.sets} × ${exercise.reps}';
    final weight = exercise.weightKg == null ? '' : tr(' · {0} kg', [GermanFormat.number(exercise.weightKg!)]);
    return reps + weight;
  }

  /// Ziel einer Übung aus dem eigenen Trainingsplan: „2 × 10–12“, „2 × 60 s“, mit Startgewicht.
  static String routineTarget(RoutineItem item, {List<ExerciseInfo> custom = const []}) {
    final isTime = ExerciseLibrary.info(item.exerciseID, custom: custom)?.tracking == ExerciseTracking.time;
    final range = item.lowerReps == item.upperReps ? '${item.upperReps}' : '${item.lowerReps}–${item.upperReps}';
    final kg = item.weightKg;
    final weight = kg == null || kg == 0 ? '' : tr(' · {0} kg', [GermanFormat.number(kg)]);
    return '${item.sets} × $range${isTime ? ' s' : ''}$weight';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final unit = _unit(settings, ref.watch(seasonScheduleProvider));
    final tokens = PlanTokens(settings.season);
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    final workout = unit.gymWorkout;
    // Eigener Trainingsplan gleichen Namens ersetzt die Vorlage – aktuell aus den Einstellungen, nicht vom Öffnen.
    final routine = workout == null ? null : settings.gym.routines.forWorkout(workout);
    final sport = watchSport(unit.kind);
    final loggedIn = ref.watch(garminConnectProvider).isLoggedIn;
    final equipment = SwimStepText.equipment(unit.swimSteps);
    final css = settings.season.cssSecondsPer100m;
    // Schwimmen mit den Schritten (Pace als Notiz), sonst aus dem Text.
    final watchPlan = unit.kind == PlannedUnitKind.swim && unit.swimSteps.isNotEmpty
        ? GarminWorkout.swimPlan(
            name: tr('Schwimmen: {0}', [unit.title]),
            text: unit.detail,
            steps: SeasonTransfer.swimSteps(unit.swimSteps, css: css),
          )
        : sport == null
        ? null
        : unit.bikeBlocks?.isNotEmpty ?? false
        ? GarminWorkout.bikePlan(
            name: unit.title,
            text: unit.detail,
            blocks: unit.bikeBlocks!,
            ftp: settings.season.ftpWatts,
          )
        : GarminWorkout.plan(name: unit.title, sport: sport, text: unit.detail.isEmpty ? unit.title : unit.detail);
    final automatic = switch (unit.kind) {
      PlannedUnitKind.swim => settings.seasonPlan.syncSwim,
      PlannedUnitKind.quality => settings.seasonPlan.syncRuns,
      _ => false,
    };
    final bikeBlocks = unit.bikeBlocks;
    return Scaffold(
      appBar: AppBar(title: Text(unit.kind.label)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  spacing: 14,
                  children: [
                    SportIcon(symbol: unit.kind.symbol, color: unit.kind.color, size: 48),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            unit.kind.label,
                            style: TextStyle(fontWeight: FontWeight.w600, color: unit.kind.color),
                          ),
                          Text(unit.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                          if (unit.done)
                            Row(
                              spacing: 4,
                              children: [
                                Icon(Icons.check_circle, color: AppColors.of(context).good, size: 16),
                                Text(
                                  tr('Erledigt'),
                                  style: AppText.footnote(context).copyWith(color: AppColors.of(context).good),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (UnitStart.of(
                unit,
                ref,
                when: week.monday == CalendarDay.today().adding(-CalendarDay.today().weekdayIndex)
                    ? tr('Diese Woche')
                    : week.monday == null
                    ? tr('Saisonplan')
                    : tr('Woche ab {0}', [_short(week.monday!)]),
              )
              case final start?)
            UnitStartSection(start: start),
          if (unit.adjustment case final adjustment?)
            FormSection(
              header: tr('Angepasst'),
              footer: tr('Ändern oder zurücksetzen: Ich › Training und Fitness › Saisonplan.'),
              children: [
                ListTile(
                  leading: const Icon(Icons.edit_calendar_outlined),
                  title: Text(adjustment, style: AppText.footnote(context)),
                ),
              ],
            ),
          if (unit.kind == PlannedUnitKind.swim && unit.swimSteps.isNotEmpty) ...[
            FormSection(
              header: tr('Ablauf'),
              footer: unit.swimMeters == null
                  ? null
                  : tr(
                      'Gesamt {0} m · ≈ {1} min · CSS '
                      '{2} /100 m',
                      [unit.swimMeters, SwimEstimate.minutes(unit.swimSteps, css: css), PlanTokens.mmss(css)],
                    ),
              children: [
                for (final line in SwimStepText.lines(unit.swimSteps, tokens: tokens))
                  Padding(
                    padding: EdgeInsets.fromLTRB(16 + (line.length - line.trimLeft().length) * 8.0, 6, 16, 6),
                    child: Text(line.trim()),
                  ),
              ],
            ),
            if (equipment.isNotEmpty)
              FormSection(
                header: tr('Mitnehmen'),
                children: [
                  for (final item in equipment)
                    ListTile(dense: true, leading: const Icon(Icons.shopping_bag_outlined), title: Text(item)),
                ],
              ),
          ] else if (routine != null) ...[
            FormSection(
              header: tr('Übungen'),
              footer: tr('Aus deinem Trainingsplan „{0}“ (Gym › Trainingspläne).', [tr(routine.name)]),
              children: [
                for (final item in routine.items)
                  LabeledRow(
                    label: item.name,
                    value: routineTarget(item, custom: settings.gym.customExercises),
                  ),
              ],
            ),
          ] else if (workout != null) ...[
            FormSection(
              header: tr('Übungen'),
              children: [
                for (final exercise in workout.exercises)
                  LabeledRow(label: tr(exercise.name), value: gymTarget(exercise)),
              ],
            ),
            if (workout.note.isNotEmpty)
              FormSection(
                children: [
                  ListTile(
                    title: Text(workout.note, style: AppText.footnote(context).copyWith(color: secondary)),
                  ),
                ],
              ),
          ] else
            FormSection(
              header: tr('Ablauf'),
              children: [ListTile(title: Text(unit.detail))],
            ),
          if (unit.kind == PlannedUnitKind.bike && (unit.zwiftCode != null || bikeBlocks != null))
            FormSection(
              footer: settings.seasonPlan.syncZwift
                  ? tr(
                      'Watt-Angaben aus der FTP unter Ich › Training und Fitness › Disziplinen. An Zwift überträgt die App '
                      'automatisch über intervals.icu (Ich › Training und Fitness › Saisonplan).',
                    )
                  : tr('Watt-Angaben aus der FTP unter Ich › Training und Fitness › Disziplinen.'),
              children: [
                LabeledRow(
                  label: tr('Zwift-Workout'),
                  value: switch (unit.zwiftCode) {
                    null => tr('Eigenes Workout'),
                    'RAMP' => tr('FTP Ramp Test Lite'),
                    final code => 'GAC $code',
                  },
                ),
                if (bikeBlocks != null)
                  LabeledRow(label: tr('Dauer'), value: tr('{0} min', [BikeWorkouts.minutes(bikeBlocks)])),
                LabeledRow(label: 'FTP', value: '${settings.season.ftpWatts} W'),
              ],
            ),
          if (unit.isCompetition) _CompetitionSection(unit: unit, week: week),
          if (watchPlan != null && loggedIn && !unit.done)
            FormSection(
              footer: automatic
                  ? tr(
                      'Kommt automatisch auf die Uhr (Ich › Training und Fitness › Saisonplan). Hier nur, um die Einheit sofort oder '
                      'für einen anderen Tag zu senden.',
                    )
                  : tr('Tag im nächsten Schritt wählen. Nur diese Einheit, nichts wird automatisch gesendet.'),
              children: [SendToWatchButton(plan: watchPlan, day: defaultDay(week))],
            ),
          ...unitGuideSections(UnitGuides.guide(unit)),
        ],
      ),
    );
  }
}

class _CompetitionSection extends ConsumerWidget {
  const _CompetitionSection({required this.unit, required this.week});

  final PlannedUnit unit;
  final PlanWeek week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final key = SeasonSchedule.decisionKey(week, unit.kind);
    final decision = settings.competitionDecisions[key] ?? PlannedUnitDecision.open;
    final alternative = unit.alternative;
    return FormSection(
      header: tr('Wettkampf-Einheit 🏁'),
      footer: tr('Renntempo-Einheiten sind ein Angebot: Ablehnen ersetzt sie durch die Alternative, ohne mehr Umfang.'),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SegmentedButton<PlannedUnitDecision>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: PlannedUnitDecision.open, label: SegmentLabel(tr('Offen'))),
              ButtonSegment(value: PlannedUnitDecision.accepted, label: SegmentLabel(tr('Annehmen'))),
              ButtonSegment(value: PlannedUnitDecision.rejected, label: SegmentLabel(tr('Ablehnen'))),
            ],
            selected: {decision},
            onSelectionChanged: (selection) {
              final value = selection.first;
              settings.competitionDecisions = {
                for (final entry in settings.competitionDecisions.entries)
                  if (entry.key != key) entry.key: entry.value,
                if (value != PlannedUnitDecision.open) key: value,
              };
            },
          ),
        ),
        if (alternative != null && decision != PlannedUnitDecision.rejected)
          ListTile(
            title: Text(
              tr('Alternative bei Ablehnen'),
              style: AppText.caption(context)
                  .copyWith(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            subtitle: Text(alternative),
          ),
      ],
    );
  }
}

/// Ausführliche Erklärung einer Einheit: wozu, Schritt für Schritt, Gefühl, typische Fehler, Begriffe (Port von
/// `UnitGuideSections`).
List<Widget> unitGuideSections(UnitGuide guide) => [
  FormSection(
    header: tr('Worum es geht'),
    children: [ListTile(title: Text(guide.purpose))],
  ),
  if (guide.steps.isNotEmpty)
    FormSection(
      header: tr('So gehst du vor'),
      children: [
        for (final (index, step) in guide.steps.indexed)
          ListTile(
            leading: CircleAvatar(
              radius: 11,
              child: Builder(builder: (context) => Text('${index + 1}', style: AppText.caption(context))),
            ),
            title: Text(step),
          ),
      ],
    ),
  FormSection(
    header: tr('So soll es sich anfühlen'),
    children: [ListTile(leading: const Icon(Icons.monitor_heart_outlined), title: Text(guide.feel))],
  ),
  if (guide.mistakes.isNotEmpty)
    FormSection(
      header: tr('Typische Fehler'),
      children: [
        for (final mistake in guide.mistakes)
          ListTile(leading: const Icon(Icons.warning_amber_rounded), title: Text(mistake)),
      ],
    ),
  if (guide.terms.isNotEmpty)
    FormSection(
      header: tr('Begriffe'),
      children: [
        for (final term in guide.terms)
          ExpansionTile(
            title: Text(term.name),
            expandedAlignment: Alignment.centerLeft,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [Text(term.explanation)],
          ),
      ],
    ),
];

/// Eine Einheit des eigenen Wochenplans im Detail (Port von `SessionGuideView`).
class SessionGuideScreen extends StatelessWidget {
  const SessionGuideScreen({super.key, required this.slot, this.day, this.minutes});

  final SessionSlot slot;

  /// Tag und geplante Minuten der Einheit im Wochenplan (für den Verpflegungsplan).
  final CalendarDay? day;
  final int? minutes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(slot.sport.label)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              ListTile(
                leading: SportIcon(symbol: slot.symbol, color: slot.sport.color, size: 48),
                title: Text(
                  slot.intensity.label,
                  style: TextStyle(fontWeight: FontWeight.w600, color: slot.sport.color),
                ),
                subtitle: Text(
                  slot.title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  slot.guide,
                  style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (UnitStart.ofSlot(slot) case final start?) UnitStartSection(start: start),
          ...unitGuideSections(UnitGuides.guideForSlot(slot)),
          if (day case final day?) RouteForSessionSection(slot: slot, day: day, minutes: minutes),
          FuelForSessionSection(slot: slot, day: day, minutes: minutes),
        ],
      ),
    );
  }
}
