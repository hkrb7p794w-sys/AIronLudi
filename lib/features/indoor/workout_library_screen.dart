import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_workout_views.dart';

/// Zeiten zur Auswahl in Minuten.
const workoutMinutes = [30, 45, 60, 90, 120];

/// Verfügbare Zeit für den Vorschlag, gemerkt für das nächste Mal.
final availableMinutesProvider = NotifierProvider<AvailableMinutes, int>(AvailableMinutes.new);

class AvailableMinutes extends Notifier<int> {
  @override
  int build() {
    final stored = ref.watch(settingsStoreProvider).intValue(SettingsKeys.trainerMinutes);
    return stored != null && workoutMinutes.contains(stored) ? stored : WorkoutAdvisor.defaultMinutes;
  }

  void set(int minutes) {
    state = minutes;
    unawaited(ref.read(settingsStoreProvider).setInt(SettingsKeys.trainerMinutes, minutes));
  }
}

/// Was der Vorschlag braucht: dieselbe Tagesampel wie „Heute“ und die letzten Einheiten.
typedef WorkoutDay = ({
  CalendarDay today,
  RecoveryLevel? level,
  int? hardDaysAgo,
  bool trainedToday,
  bool rodeThisWeek,
  bool sick,
});

final workoutDayProvider = FutureProvider.autoDispose<WorkoutDay>((ref) async {
  ref.watch(appModelProvider.select((model) => model.lastSync));
  final sickDay = ref.watch(coachSettingsProvider).illnessDay;
  final checks = ref.watch(coachSettingsProvider).morningChecks;
  final today = CalendarDay.today();
  final (days, activities, gym) = await (
    ref.watch(metricsRepositoryProvider).range(from: today.adding(-400), to: today),
    ref.watch(activityRepositoryProvider).all(),
    ref.watch(gymRepositoryProvider).sessions(),
  ).wait;
  return workoutDay(
    days: checks.applyTo(days, today: today),
    activities: activities,
    gym: [for (final session in gym) GymItem.fromSession(session)],
    today: today,
    sickDay: sickDay,
  );
});

WorkoutDay workoutDay({
  required List<DailyMetrics> days,
  required List<GarminActivity> activities,
  required List<GymItem> gym,
  required CalendarDay today,
  CalendarDay? sickDay,
}) {
  final state = RecoveryEvaluator.today(
    days: days,
    form: FitnessForm.seriesUntil(activities, gym: gym, today: today),
    today: today,
  );
  final recent = [
    for (final activity in activities)
      if (activity.day case final day? when day <= today && day.daysUntil(today) <= 7) (activity: activity, day: day),
  ];
  int? hardDaysAgo;
  for (final (:activity, :day) in recent) {
    // Kraft zählt hier nicht: Die Regel gilt harten Ausdauereinheiten, wie im Wochenbericht.
    if (activity.sport == ActivitySport.strength || !SessionKind.isHard(activity)) continue;
    final ago = day.daysUntil(today);
    if (hardDaysAgo == null || ago < hardDaysAgo) hardDaysAgo = ago;
  }
  final monday = today.adding(-today.weekdayIndex);
  return (
    today: today,
    level: state.level,
    hardDaysAgo: hardDaysAgo,
    trainedToday: recent.any((item) => item.day == today),
    rodeThisWeek: recent.any((item) => item.activity.sport == ActivitySport.bike && item.day >= monday),
    sick: sickDay == today,
  );
}

/// AIronQuads › Vorschlag für heute: Einheit aus dem Plan oder ein Workout der Bibliothek nach Erholung und Zeit.
class WorkoutSuggestionSection extends ConsumerWidget {
  const WorkoutSuggestionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(workoutDayProvider);
    final minutes = ref.watch(availableMinutesProvider);
    final library = ListTile(
      key: const ValueKey('quads:bibliothek'),
      leading: const Icon(Icons.menu_book_outlined),
      title: Text(tr('Workout-Bibliothek')),
      subtitle: Text(tr('{0} Workouts nach Dauer und Belastung', [WorkoutLibrary.all.length])),
      trailing: const DisclosureChevron(),
      onTap: () => unawaited(
        _ride(
          ref,
          Navigator.of(context).push<TrainerWorkout>(MaterialPageRoute(builder: (_) => const WorkoutLibraryScreen())),
        ),
      ),
    );
    return FormSection(
      header: tr('Vorschlag für heute'),
      children: switch (day) {
        AsyncData(:final value) => [
          ..._suggestion(context, ref, value, minutes),
          MenuPickerTile<int>(
            key: const ValueKey('quads:zeit'),
            title: tr('Verfügbare Zeit'),
            value: minutes,
            values: workoutMinutes,
            label: (value) => tr('{0} min', [value]),
            onChanged: ref.read(availableMinutesProvider.notifier).set,
          ),
          library,
        ],
        AsyncError() => [
          ErrorNotice(
            title: tr('Kein Vorschlag'),
            message: tr('Deine Werte ließen sich nicht lesen.'),
            onRetry: () => ref.invalidate(workoutDayProvider),
          ),
          library,
        ],
        _ => [const LoadingNotice(), library],
      },
    );
  }

  /// Losfahren, wenn in Vorschau oder Bibliothek „Losfahren“ gewählt wurde.
  Future<void> _ride(WidgetRef ref, Future<TrainerWorkout?> chosen) async {
    final ride = ref.read(indoorRideProvider);
    if (await chosen case final workout?) ride.start(kind: RideKind.workout, workout: workout);
  }

  List<Widget> _suggestion(BuildContext context, WidgetRef ref, WorkoutDay day, int minutes) {
    if (day.sick) {
      return [
        ListTile(
          key: ValueKey('quads:vorschlag-krank'),
          leading: Icon(Icons.bed),
          title: Text(tr('Heute kein Training')),
          subtitle: Text(tr('Du hast dich krank gemeldet. Gute Besserung!')),
        ),
      ];
    }
    final settings = ref.watch(coachSettingsProvider);
    // Im Saisonplan gilt die Rad-Einheit der Woche, bis diese Woche gefahren wurde, sonst die von heute.
    final planned = settings.profile.mode == ProfileMode.season
        ? (day.rodeThisWeek ? null : ref.watch(indoorPlanOptionsProvider).firstOrNull)
        : ref.watch(indoorPlanOptionsProvider).where((option) => option.day == day.today).firstOrNull;
    final suggestion = WorkoutAdvisor.suggest(
      level: day.level,
      hardDaysAgo: day.hardDaysAgo,
      dayIndex: CalendarDay(2026, 1, 1).daysUntil(day.today),
      minutes: minutes,
      trainedToday: day.trainedToday,
      planned: planned != null,
    );
    if (suggestion == null) {
      return [
        if (planned != null)
          ListTile(
            key: const ValueKey('quads:vorschlag-plan'),
            leading: const Icon(Icons.event_note),
            title: Text(planned.title),
            subtitle: Text(tr('Aus deinem Plan · {0}', [planned.caption])),
            trailing: const DisclosureChevron(),
            onTap: planned.workout == null
                ? null
                : () => unawaited(
                    _ride(ref, showTrainerWorkoutPreview(context, planned.workout!, note: planned.caption)),
                  ),
          ),
      ];
    }
    final workout = suggestion.entry.workout;
    return [
      ListTile(
        key: const ValueKey('quads:vorschlag'),
        leading: const Icon(Icons.auto_awesome_outlined),
        title: Text(workout.label),
        subtitle: Text(
          '${suggestion.reason} · ${CustomWorkout.durationLabel(workout.totalSeconds)} · '
          '${suggestion.entry.level.label}',
        ),
        trailing: const DisclosureChevron(),
        onTap: () => unawaited(_ride(ref, showWorkoutPreview(context, workout, note: suggestion.entry.purpose))),
      ),
    ];
  }
}

/// Alle Workouts mit Suche und Filtern; schließt sich mit dem Workout, das gefahren werden soll.
class WorkoutLibraryScreen extends ConsumerStatefulWidget {
  const WorkoutLibraryScreen({super.key});

  @override
  ConsumerState<WorkoutLibraryScreen> createState() => _WorkoutLibraryScreenState();
}

class _WorkoutLibraryScreenState extends ConsumerState<WorkoutLibraryScreen> {
  final _search = TextEditingController();
  WorkoutLevel? _level;
  int? _minutes;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset() => setState(() {
    _search.clear();
    _level = null;
    _minutes = null;
  });

  Future<void> _open(LibraryWorkout entry) async {
    final navigator = Navigator.of(context);
    final chosen = await showWorkoutPreview(context, entry.workout, note: entry.purpose);
    if (chosen != null && mounted) navigator.pop(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final found = WorkoutLibrary.filter(level: _level, maxMinutes: _minutes, query: _search.text);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Workout-Bibliothek'))),
      body: ListView(
        padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSearchField(
                  key: const ValueKey('quads:bib-suche'),
                  controller: _search,
                  hint: tr('Workout suchen'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: LiquidSpacing.m),
                Wrap(
                  spacing: LiquidSpacing.s,
                  children: [
                    for (final level in WorkoutLevel.values)
                      ChoiceChip(
                        key: ValueKey('quads:bib-stufe:${level.name}'),
                        label: Text(level.label),
                        selected: _level == level,
                        onSelected: (on) => setState(() => _level = on ? level : null),
                      ),
                    for (final minutes in workoutMinutes)
                      ChoiceChip(
                        key: ValueKey('quads:bib-zeit:$minutes'),
                        label: Text(tr('bis {0} min', [minutes])),
                        selected: _minutes == minutes,
                        onSelected: (on) => setState(() => _minutes = on ? minutes : null),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (found.isEmpty)
            FormSection(
              children: [
                EmptyNotice(
                  text: tr('Kein Workout passt zu deiner Auswahl.'),
                  action: tr('Filter zurücksetzen'),
                  icon: Icons.filter_alt_off_outlined,
                  onAction: _reset,
                ),
              ],
            ),
          for (final level in WorkoutLevel.values)
            if (found.where((entry) => entry.level == level).toList() case final entries when entries.isNotEmpty)
              FormSection(
                header: level.label,
                children: [
                  for (final entry in entries)
                    ListTile(
                      key: ValueKey('quads:bib:${entry.workout.id}'),
                      title: Text(entry.workout.label),
                      subtitle: Text('${entry.purpose} · ${customWorkoutCaption(entry.workout, ftp: ftp)}'),
                      trailing: const DisclosureChevron(),
                      onTap: () => unawaited(_open(entry)),
                    ),
                ],
              ),
        ],
      ),
    );
  }
}

/// Workout ansehen und unter „Eigene Workouts“ speichern; mit [canRide] auch „Losfahren“ – dann kommt das Workout
/// zum Fahren zurück, sonst `null`.
Future<TrainerWorkout?> showWorkoutPreview(
  BuildContext context,
  CustomWorkout workout, {
  String? note,
  bool canRide = true,
}) => _showPreview(
  context,
  (ref) => ref.watch(customTrainerWorkoutProvider)(workout),
  note: note,
  save: workout,
  canRide: canRide,
);

/// Einheit aus dem Plan ansehen und losfahren.
Future<TrainerWorkout?> showTrainerWorkoutPreview(BuildContext context, TrainerWorkout workout, {String? note}) =>
    _showPreview(context, (_) => workout, note: note);

Future<TrainerWorkout?> _showPreview(
  BuildContext context,
  TrainerWorkout Function(WidgetRef ref) workout, {
  String? note,
  CustomWorkout? save,
  bool canRide = true,
}) => showModalBottomSheet<TrainerWorkout>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _WorkoutPreview(workout: workout, note: note, save: save, canRide: canRide),
);

class _WorkoutPreview extends ConsumerWidget {
  const _WorkoutPreview({required this.workout, required this.canRide, this.note, this.save});

  final bool canRide;

  final TrainerWorkout Function(WidgetRef ref) workout;
  final String? note;
  final CustomWorkout? save;

  Future<void> _save(BuildContext context, WidgetRef ref, CustomWorkout custom) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await ref.read(customWorkoutsProvider.notifier).save(custom.copyWith(title: custom.label));
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('„{0}“ unter „Eigene Workouts“ gespeichert', [custom.label]))));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trainer = workout(ref);
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final devices = ref.watch(trainerDevicesProvider);
    final ready = devices.trainerState == TrainerLinkState.connected && devices.canHoldPower;
    final custom = save;
    final saved = custom != null && ref.watch(customWorkoutsProvider).any((item) => item.id == custom.id);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trainer.title, style: AppText.title(context)),
          if (note != null) Text(note!, style: AppText.callout(context)),
          const SizedBox(height: LiquidSpacing.m),
          WorkoutProfile(workout: trainer),
          const SizedBox(height: LiquidSpacing.s),
          Text(
            tr('{0} · Watt mit deiner FTP von {1} W', [CustomWorkout.durationLabel(trainer.totalSeconds), ftp]),
            style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
          ),
          const SizedBox(height: LiquidSpacing.m),
          for (final line in workoutLines(trainer)) Text(line, style: AppText.body(context)),
          const SizedBox(height: LiquidSpacing.l),
          if (canRide)
            FilledButton.icon(
              key: const ValueKey('quads:workout-fahren'),
              onPressed: ready ? () => Navigator.of(context).pop(trainer) : null,
              icon: const Icon(Icons.play_arrow),
              label: Text(tr('Losfahren')),
            ),
          if (canRide && !ready)
            Padding(
              padding: const EdgeInsets.only(top: LiquidSpacing.xs),
              child: Text(
                tr('Losfahren geht, sobald dein Trainer verbunden ist.'),
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
            ),
          if (custom != null) ...[
            const SizedBox(height: LiquidSpacing.s),
            FilledButton.tonalIcon(
              key: const ValueKey('quads:workout-merken'),
              style: tonalButtonStyle(context),
              onPressed: saved ? null : () => unawaited(_save(context, ref, custom)),
              icon: Icon(saved ? Icons.check : Icons.bookmark_add_outlined),
              label: Text(saved ? tr('Unter „Eigene Workouts“') : tr('Speichern')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Abschnitte als Zeilen; gleiche direkt hintereinander zusammengefasst („3 × 12:00 · 225 W / 4:00 · 138 W“).
List<String> workoutLines(TrainerWorkout workout) {
  String text(TrainerSegment segment) => [
    workoutClock(segment.seconds),
    if (segment.startWatts == segment.endWatts)
      '${segment.startWatts} W'
    else
      '${segment.startWatts}–${segment.endWatts} W',
    if (segment.cadence != null) '${segment.cadence} ${tr('U/min')}',
  ].join(' · ');
  final parts = [for (final segment in workout.segments) text(segment)];
  final lines = <String>[];
  var index = 0;
  while (index < parts.length) {
    var (size, repeat) = (1, 1);
    for (var length = 1; length <= 4 && repeat == 1; length++) {
      var count = 1;
      while (index + (count + 1) * length <= parts.length &&
          [for (var i = 0; i < length; i++) parts[index + i] == parts[index + count * length + i]]
              .every((same) => same)) {
        count++;
      }
      if (count > 1) (size, repeat) = (length, count);
    }
    final group = parts.sublist(index, index + size).join(' / ');
    lines.add(repeat > 1 ? '$repeat × $group' : group);
    index += size * repeat;
  }
  return lines;
}
