import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/day_change.dart';
import '../../data/repositories/gym_repository.dart';
import '../../data/storage.dart';
import '../../services/garmin/garmin_connect_session.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../subscription/plus_views.dart';
import 'active_workout_screen.dart';
import 'gym_controller.dart';
import 'gym_export.dart';
import 'gym_heart_rate_view.dart';
import 'gym_library.dart';
import 'gym_providers.dart';
import 'gym_session_edit_screen.dart';
import 'gym_share_views.dart';
import 'muscle_views.dart';
import 'workout_parts.dart' show WorkoutPreviewScreen, exerciseSetValues;

part 'gym_history_screens.dart';

String _day(CalendarDay day) => dateFormat('EEE, d.M.').format(day.referenceDate);

String _duration(Duration duration) {
  final minutes = duration.inMinutes;
  return minutes >= 60 ? tr('{0} h {1} min', [minutes ~/ 60, minutes % 60]) : tr('{0} min', [minutes]);
}

/// Eine laufende Einheit mit erledigten Sätzen wird nur nach Rückfrage ersetzt.
Future<bool> mayReplaceActive(BuildContext context, GymController gym) async {
  if (gym.active case final active? when active.doneSetCount > 0) {
    final replace = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Laufende Einheit ersetzen?')),
        content: Text(
          tr('„{0}“ läuft noch. Ihre {1} erledigten Sätze gehen verloren.', [active.title, active.doneSetCount]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Ersetzen'), style: TextStyle(color: AppColors.of(dialog).alert)),
          ),
        ],
      ),
    );
    return replace ?? false;
  }
  return true;
}

/// Gym (Bereich im Reiter Training): Einheit von heute starten, Planen und Auswerten, letzte Einheiten
/// (Port von `GymView.swift`).
class GymScreen extends ConsumerStatefulWidget {
  const GymScreen({super.key, this.startWorkout = false, this.openWorkout, this.openNextRoutine = false});

  /// Von „Training starten“ (Schnellaktion, Widget, Link): laufende Einheit öffnen, sonst die heutige des Plans starten;
  /// ohne Plan für heute bleibt die Auswahl hier.
  final bool startWorkout;

  /// Aus der Wochenübersicht: gleich die Vorschau dieser Einheit öffnen bzw. sie fortsetzen, wenn sie schon läuft.
  final Workout? openWorkout;

  final bool openNextRoutine;

  @override
  ConsumerState<GymScreen> createState() => _GymScreenState();
}

class _GymScreenState extends ConsumerState<GymScreen> {
  List<StoredGymSession> _records = const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      _reload(loadHints: true).then((_) {
        if (!mounted) return;
        if (widget.openWorkout case final workout?) return unawaited(_openPlanned(workout));
        if (widget.openNextRoutine) return unawaited(_openNextRoutine());
        if (!widget.startWorkout) return;
        final gym = ref.read(gymControllerProvider);
        if (gym.active == null) {
          final workout = gym.todayWorkout;
          if (workout == null) return;
          gym.startWorkout(workout);
        }
        unawaited(_open());
      }),
    );
  }

  /// Daten laden und den Controller aktualisieren; einmal je Öffnen KI-Hinweise (automatisch, wenn erlaubt).
  Future<void> _reload({bool loadHints = false}) async {
    final today = CalendarDay.today();
    final results = await (
      ref.read(gymRepositoryProvider).all(),
      ref.read(activityRepositoryProvider).all(),
      ref.read(metricsRepositoryProvider).range(from: today.adding(-120), to: today),
    ).wait;
    if (!mounted) return;
    final records = [...results.$1]..sort((a, b) => b.session.start.compareTo(a.session.start));
    final days = [...results.$3]..sort((a, b) => b.day.compareTo(a.day));
    setState(() => _records = records);
    final gym = ref.read(gymControllerProvider);
    final settings = ref.read(coachSettingsProvider);
    gym.update(
      sessions: [for (final record in records) record.session],
      activities: results.$2,
      days: settings.morningChecks.applyTo(days.take(3).toList(), today: today),
      gym: settings.gym,
    );
    if (loadHints && !gym.hintSource.startsWith(tr('KI'))) {
      unawaited(
        gym.loadHints(ref.read(aiClientProvider), goal: settings.coachingProfile.goal, trigger: AITrigger.automatic),
      );
    }
  }

  Future<void> _open() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const ActiveWorkoutScreen()));
    if (mounted) await _reload();
  }

  /// Plan erst ansehen und für heute anpassen; gestartet wird nur mit „Training starten“.
  Future<GymSession?> _preview(BuildContext context, GymSession draft) => Navigator.of(context).push(
    MaterialPageRoute<GymSession>(
      builder: (_) => WorkoutPreviewScreen(draft: draft, recovered: ref.read(gymControllerProvider).recovered),
    ),
  );

  Future<void> _previewAndOpen(GymSession draft) async {
    final session = await _preview(context, draft);
    if (session == null || !mounted) return;
    ref.read(gymControllerProvider).begin(session);
    await _open();
  }

  /// Einheit aus der Wochenübersicht. Ohne Start geht es dorthin zurück, nicht auf die Gym-Seite.
  Future<void> _openPlanned(Workout workout) =>
      _openDraft(workout.key, () => ref.read(gymControllerProvider).draftWorkout(workout));

  Future<void> _openNextRoutine() async {
    final gym = ref.read(gymControllerProvider);
    final next = RoutineRotation.next(routines: gym.gym.routines, sessions: gym.sessions);
    if (next != null) await _openDraft(RoutineRotation.key(next), () => gym.draftRoutine(next));
  }

  Future<void> _openDraft(String workoutKey, GymSession Function() draft) async {
    final gym = ref.read(gymControllerProvider);
    if (gym.active?.workoutKey == workoutKey) return _open();
    final session = await _preview(context, draft());
    if (!mounted) return;
    if (session == null || !await _mayReplaceActive(context)) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (!mounted) return;
    gym.begin(session);
    await _open();
  }

  Future<bool> _mayReplaceActive(BuildContext context) => mayReplaceActive(context, ref.read(gymControllerProvider));

  /// Aus den Trainingsplänen starten: Liste schließen und Einheit öffnen.
  Future<void> _startFromRoutines(BuildContext routines, GymSession session) async {
    if (!await _mayReplaceActive(routines) || !mounted || !routines.mounted) return;
    ref.read(gymControllerProvider).begin(session);
    Navigator.of(routines).pop();
    await _open();
  }

  Future<void> _push(Widget Function(BuildContext context) builder) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
    if (mounted) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    // Neuer Kalendertag (Mitternacht, Rückkehr in die App): neu laden wie `onDayChange`.
    ref.listen(currentDayProvider, (_, _) => unawaited(_reload()));
    ref.listen(coachSettingsProvider.select((settings) => settings.morningChecks), (_, _) => unawaited(_reload()));
    final gym = ref.watch(gymControllerProvider);
    final settings = ref.watch(coachSettingsProvider);
    final active = gym.active;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gym'))),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (active != null)
              FormSection(
                footer: switch (gym.sessionState()) {
                  ActiveSessionState.unfinished => tr(
                    'Diese Einheit vom {0} wurde nicht '
                    'beendet. Öffnen und „Beenden“ tippen, damit sie gespeichert, für die Woche gezählt und an '
                    'deine Datenquellen übertragen wird.',
                    [dateFormat('d. MMM').format(active.day.referenceDate)],
                  ),
                  ActiveSessionState.notStarted => tr(
                    'Noch kein Satz abgehakt – erst mit dem ersten Satz gilt die Einheit als gestartet.',
                  ),
                  _ => null,
                },
                children: [
                  ListTile(
                    leading: Icon(Icons.play_circle_fill, color: theme.colorScheme.primary),
                    title: Text(
                      tr('{0} fortsetzen · {1} Sätze', [active.title, active.doneSetCount]),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: _open,
                  ),
                ],
              )
            else if (settings.profile.mode == ProfileMode.personal)
              _PersonalGymSection(
                gym: gym,
                start: (routine) {
                  routine == null ? gym.startEmpty() : gym.startRoutine(routine);
                  unawaited(_open());
                },
                preview: (routine) => unawaited(_previewAndOpen(gym.draftRoutine(routine))),
              )
            else
              _TodaySection(
                gym: gym,
                start: (workout) {
                  workout == null ? gym.startEmpty() : gym.startWorkout(workout);
                  unawaited(_open());
                },
                preview: (workout) => unawaited(_previewAndOpen(gym.draftWorkout(workout))),
              ),
            if (gym.message case final message?)
              FormSection(
                children: [ListTile(title: Text(message, style: theme.textTheme.bodySmall))],
              ),
            FormSection(
              header: tr('Planen und auswerten'),
              children: [
                _HubTile(
                  title: tr('Trainingspläne'),
                  icon: Icons.view_list_outlined,
                  caption: settings.gym.routines.isEmpty
                      ? tr('Plan anlegen oder Vorlage übernehmen')
                      : tr('{0} Pläne · bearbeiten, neu anlegen', [settings.gym.routines.length]),
                  onTap: () => _push(
                    (context) => RoutinesScreen(
                      gym: gym,
                      start: (routine) => unawaited(_startFromRoutines(context, gym.draftRoutine(routine))),
                      preview: (routine) async {
                        final session = await _preview(context, gym.draftRoutine(routine));
                        if (session != null && context.mounted) await _startFromRoutines(context, session);
                      },
                    ),
                  ),
                ),
                _HubTile(
                  title: tr('Übungen'),
                  icon: Icons.menu_book_outlined,
                  caption: tr('Suchen, nach Muskel filtern, Anleitung'),
                  onTap: () => _push((_) => ExerciseLibraryScreen(gym: gym)),
                ),
                _HubTile(
                  title: tr('Auswertung'),
                  icon: Icons.fitness_center,
                  caption: tr('Muskel-Heatmap, Erholung, Fortschritt'),
                  onTap: () => _push((_) => const GymAnalysisScreen()),
                ),
              ],
            ),
            if (_records.isNotEmpty)
              FormSection(
                header: tr('Letzte Einheiten'),
                children: [
                  for (final record in _records.take(3))
                    SessionRow(
                      record: record,
                      onTap: () => _push((_) => SessionDetailScreen(record: record)),
                    ),
                  if (_records.length > 3)
                    ListTile(
                      title: Text(tr('Alle {0} Einheiten', [_records.length])),
                      trailing: const DisclosureChevron(),
                      onTap: () => _push((_) => const GymHistoryScreen()),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Krafttraining für Profile ohne Saisonplan: Karte „Nächste Einheit“ (Rotation der eigenen Routinen) mit großem
/// Start-Knopf, darunter die übrigen Routinen als Leiste.
class _PersonalGymSection extends ConsumerWidget {
  const _PersonalGymSection({required this.gym, required this.start, required this.preview});

  final GymController gym;
  final void Function(Routine? routine) start;
  final void Function(Routine routine) preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final day = CalendarDay.today();
    final today = [
      for (final slot in settings.schedule(day).slots(Weekday.of(day)))
        if (slot.sport == TrainingSport.strength) slot,
    ];
    final routines = settings.gym.routines;
    final next = RoutineRotation.next(routines: routines, sessions: gym.sessions);
    final theme = Theme.of(context);
    final secondary = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final legs = gym.daysSinceLegs;
    return FormSection(
      footer: routines.isEmpty
          ? tr('Lege unter „Trainingspläne“ deine Einheiten an oder übernimm einen Vorschlag passend zu deinem Plan.')
          : tr('Die nächste Einheit folgt der Reihenfolge deiner Trainingspläne nach dem zuletzt trainierten.'),
      children: [
        if (next != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  today.isEmpty ? tr('Nächste Einheit') : tr('Heute laut Wochenplan'),
                  style: theme.textTheme.labelMedium,
                ),
                Text(tr(next.name), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                Text(
                  tr('{0} Übungen · ca. {1} min', [next.items.length, RoutineRotation.estimatedMinutes(next)]),
                  style: secondary,
                ),
                Text(
                  next.items.map((item) => tr(item.name)).join(' · '),
                  style: AppText.footnote(context).copyWith(color: secondary.color),
                ),
                if (legs != null && legs >= 7 && !next.setsPerGroup.containsKey(MuscleGroup.legs))
                  _Warning(tr('Beine seit {0} Tagen nicht trainiert', [legs])),
                if (gym.recovered == false)
                  _Warning(tr('Erholung heute eingeschränkt: Gewichte halten, ggf. weniger Sätze.')),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => start(next),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(tr('Starten'), style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          )
        else if (today.firstOrNull case final slot?)
          ListTile(
            title: Text(slot.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(slot.guide),
          ),
        // Ohne Trainingspläne gibt es genau einen Weg zu starten – als großer Knopf wie sonst „Starten“.
        if (routines.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => start(null),
              icon: const Icon(Icons.play_arrow),
              label: Text(tr('Freies Training'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              spacing: 8,
              children: [
                for (final routine in routines.where((routine) => routine.id != next?.id))
                  OutlinedButton(onPressed: () => preview(routine), child: Text(tr(routine.name))),
                OutlinedButton.icon(
                  onPressed: () => start(null),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Freies Training')),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.warning_amber, size: 16, color: AppColors.of(context).caution),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: AppText.footnote(context).copyWith(color: AppColors.of(context).caution)),
      ),
    ],
  );
}

/// Saisonplan: Einheit laut Plan für heute, andere Einheit oder freies Training.
class _TodaySection extends StatelessWidget {
  const _TodaySection({required this.gym, required this.start, required this.preview});

  final GymController gym;
  final void Function(Workout? workout) start;
  final void Function(Workout workout) preview;

  @override
  Widget build(BuildContext context) {
    final workout = gym.todayWorkout;
    // Angepasster Trainingsplan gleichen Namens: dessen Übungen zeigen und starten (`GymController.startWorkout`).
    final routine = workout == null ? null : gym.routineFor(workout);
    final theme = Theme.of(context);
    final week = [
      for (final item in gym.weekPlan) '${_day(item.day)}: ${tr(item.workout.name)}${item.done ? ' ✓' : ''}',
    ];
    return FormSection(
      header: tr('Heute'),
      footer: week.isEmpty ? null : tr('Diese Woche: {0}', [week.join(' · ')]),
      children: [
        if (workout != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(tr(workout.name), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                Text(
                  [
                    if (routine != null)
                      for (final item in routine.items) tr(item.name)
                    else
                      for (final exercise in workout.exercises) tr(exercise.name),
                  ].join(' · '),
                  style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (gym.recovered == false)
                  _Warning(tr('Erholung heute eingeschränkt: Gewichte halten, ggf. ⅓ weniger Sätze.')),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => start(workout),
              icon: const Icon(Icons.play_arrow),
              label: Text(tr('Einheit starten'), style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ] else
          ListTile(
            title: Text(
              tr('Heute steht laut Plan kein Krafttraining an.'),
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        // Freies Training als eigener Wert: ein Eintrag ohne Wert (`null`) würde nie ausgewählt.
        PopupMenuButton<(Workout?,)>(
          onSelected: (choice) => switch (choice.$1) {
            final workout? => preview(workout),
            null => start(null),
          },
          itemBuilder: (_) => [
            for (final workout in gym.plan.workouts) PopupMenuItem(value: (workout,), child: Text(tr(workout.name))),
            PopupMenuItem(value: (null,), child: Text(tr('Freies Training'))),
          ],
          child: ListTile(
            title: Text(tr('Andere Einheit wählen'), style: TextStyle(color: theme.colorScheme.primary)),
            trailing: const Icon(Icons.expand_more),
          ),
        ),
      ],
    );
  }
}

/// Zeile mit Symbol, Titel und kurzer Beschreibung.
class _HubTile extends StatelessWidget {
  const _HubTile({required this.title, required this.icon, required this.caption, required this.onTap});

  final String title;
  final IconData icon;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
    subtitle: Text(caption),
    trailing: const DisclosureChevron(),
    onTap: onTap,
  );
}
