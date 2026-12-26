import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/tokens.dart';
import '../subscription/plus_views.dart';
import 'exercise_browser.dart';
import 'exercise_history_charts.dart';
import 'exercise_motion_view.dart';
import 'exercise_picker.dart';
import 'gym_controller.dart';
import 'gym_share_views.dart';
import 'muscle_views.dart';
import 'workout_parts.dart';

part 'gym_routines.dart';

/// Übungsbibliothek: nach Muskel sortiert, durchsuchbar, mit eigenen Übungen (Port von `ExerciseLibraryView`).
class ExerciseLibraryScreen extends ConsumerStatefulWidget {
  const ExerciseLibraryScreen({super.key, required this.gym});

  final GymController gym;

  @override
  ConsumerState<ExerciseLibraryScreen> createState() => _ExerciseLibraryScreenState();
}

class _ExerciseLibraryScreenState extends ConsumerState<ExerciseLibraryScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!await mayCreateExercise(context, ref) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<ExerciseInfo>(
        fullscreenDialog: true,
        builder: (_) => CustomExerciseEditor(initialName: _search.text),
      ),
    );
  }

  /// Schon trainierte Übungen bleiben offen, sonst wäre nach dem Ende des Abos der eigene Verlauf weg.
  bool _isLocked(ExerciseInfo exercise) =>
      !ref.watch(appAccessProvider).canUseExercise(exercise) && widget.gym.history(exercise.id).isEmpty;

  Future<void> _open(ExerciseInfo exercise, {required bool locked}) async {
    if (!await requirePlus(context, PlusFeature.exercises, allowed: !locked) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExerciseDetailScreen(exerciseID: exercise.id, gym: widget.gym),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Übungen')),
      actions: [
        IconButton(
          tooltip: tr('Meine Ausstattung'),
          icon: const Icon(Icons.tune),
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EquipmentSettingsScreen())),
        ),
        IconButton(tooltip: tr('Eigene Übung'), icon: const Icon(Icons.add), onPressed: () => unawaited(_create())),
      ],
      bottom: ExerciseSearchBar(controller: _search, hint: tr('Übung oder Muskel suchen')),
    ),
    body: ExerciseBrowser(
      search: _search,
      create: () => unawaited(_create()),
      row: (exercise) => ExerciseLabel(
        exercise: exercise,
        locked: _isLocked(exercise),
        trailing: const DisclosureChevron(),
        onTap: () => unawaited(_open(exercise, locked: _isLocked(exercise))),
      ),
    ),
  );
}

/// Eine Übung: Empfehlung, Beschwerden, beanspruchte Muskeln, Anleitung, Bestwerte, Verlauf und Einheiten.
class ExerciseDetailScreen extends ConsumerStatefulWidget {
  const ExerciseDetailScreen({super.key, required this.exerciseID, required this.gym, this.showsDone = false});

  final String exerciseID;
  final GymController gym;

  /// Als Blatt aus der laufenden Einheit: „Fertig“ oben rechts.
  final bool showsDone;

  @override
  ConsumerState<ExerciseDetailScreen> createState() => _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends ConsumerState<ExerciseDetailScreen> {
  bool _showsHistory = false;

  String get exerciseID => widget.exerciseID;
  GymController get gym => widget.gym;
  bool get showsDone => widget.showsDone;

  Future<void> _edit(ExerciseInfo exercise) async {
    await Navigator.of(context).push(
      MaterialPageRoute<ExerciseInfo>(fullscreenDialog: true, builder: (_) => CustomExerciseEditor(exercise: exercise)),
    );
    // Gelöscht: Es gibt nichts mehr zu zeigen.
    if (mounted && ref.read(coachSettingsProvider).gym.exercise(exercise.id) == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final gymSettings = settings.gym;
    final exercise = gymSettings.exercise(exerciseID);
    final access = ref.watch(appAccessProvider);
    final today = CalendarDay.today();
    final all = gym.history(exerciseID);
    // Bestwerte zählen immer alles, Diagramme und Einheiten nur den sichtbaren Zeitraum.
    final records = GymStats.records(all);
    final history = [
      for (final point in all)
        if (access.showsHistory(point.day, today: today)) point,
    ];
    final progress = gym.progress.where((item) => item.exerciseID == exerciseID).firstOrNull;
    final theme = Theme.of(context);
    final secondary = AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    final involvement = exercise == null
        ? const <Muscle, double>{}
        : MuscleMap.involvement(exercise.id, group: exercise.group, custom: gymSettings.customExercises);
    List<String> names(bool Function(double value) test) => [
      for (final entry in involvement.entries)
        if (test(entry.value)) entry.key.label,
    ]..sort();
    final hint = exercise == null
        ? null
        : ComplaintArea.hint(
            ComplaintArea.loaded(
              exercise.id,
              group: exercise.group,
              custom: gymSettings.customExercises,
              complaints: settings.mobility.complaints,
            ),
          );
    final showsMotion =
        exercise != null &&
        access.canShowMotion(ExerciseMotionView.shownID(exercise.id, name: exercise.name, info: exercise));
    final light = names((value) => value < MuscleMap.primary);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(exercise?.name ?? progress?.name ?? 'Übung')),
        automaticallyImplyLeading: !showsDone,
        actions: [
          if (exercise != null && exercise.isCustom)
            IconButton(
              tooltip: tr('Übung bearbeiten'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => unawaited(_edit(exercise)),
            ),
          if (showsDone) TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Fertig'))),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: SegmentLabel(tr('Anleitung'))),
                ButtonSegment(value: true, label: SegmentLabel(tr('Verlauf'))),
              ],
              selected: {_showsHistory},
              onSelectionChanged: (value) => setState(() => _showsHistory = value.first),
            ),
          ),
          if (progress != null && (access.hasEverything || !showsDone))
            FormSection(
              header: tr('Nächste Einheit'),
              children: [
                if (!access.hasEverything)
                  PlusNotice(
                    feature: PlusFeature.progression,
                    title: tr('Dein nächstes Gewicht'),
                    detail: tr('Im Abo für jede Übung, kostenlos für eine je Einheit'),
                  )
                else
                  ListTile(
                    title: Text(progress.headline, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(progress.detail),
                  ),
              ],
            ),
          if (exercise != null && !_showsHistory) ...[
            if (hint != null)
              FormSection(
                header: tr('Deine Beschwerden'),
                children: [
                  ListTile(
                    leading: Icon(Icons.feedback_outlined, color: AppColors.of(context).caution),
                    title: Text(hint, style: TextStyle(color: AppColors.of(context).caution)),
                  ),
                ],
              ),
            if (ExerciseMotions.match(exercise.id, name: exercise.name, info: exercise) != null &&
                (showsMotion || !showsDone))
              FormSection(
                header: tr('Ausführung in 3D'),
                footer: showsMotion ? tr('Zum Drehen seitlich wischen. Rot: beanspruchte Muskeln.') : null,
                children: [
                  if (!showsMotion)
                    PlusNotice(feature: PlusFeature.motions, title: tr('3D-Animation ansehen'))
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: ExerciseMotionView(
                        exerciseID: exercise.id,
                        name: exercise.name,
                        group: exercise.group,
                        info: exercise,
                        custom: gymSettings.customExercises,
                      ),
                    ),
                ],
              ),
            FormSection(
              header: tr('Beanspruchte Muskeln'),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: BodyMap(values: involvement, full: 1),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    tr(
                      'Kräftig: {0}'
                      '{1}',
                      [
                        names((value) => value >= MuscleMap.primary).join(', '),
                        light.isEmpty ? '' : tr(' · hell: {0}', [light.join(', ')]),
                      ],
                    ),
                    style: secondary,
                  ),
                ),
              ],
            ),
            FormSection(
              children: [
                LabeledRow(
                  label: tr('Muskel'),
                  value: [exercise.group, ...exercise.secondary].map((group) => group.label).join(', '),
                ),
                if (exercise.equipment.isNotEmpty)
                  LabeledRow(label: tr('Geräte'), value: exercise.equipment.map((item) => item.label).join(' / ')),
                LabeledRow(
                  label: exercise.tracking == ExerciseTracking.time ? tr('Zielbereich') : tr('Wiederholungen'),
                  value:
                      '${exercise.lowerReps}–${exercise.upperReps}${exercise.tracking == ExerciseTracking.time ? ' s' : ''}',
                ),
              ],
            ),
            if (exercise.instructions.isNotEmpty)
              FormSection(
                header: tr('Ausführung'),
                children: [
                  for (final (index, step) in exercise.instructions.indexed)
                    ListTile(
                      leading: CircleAvatar(
                        radius: 11,
                        backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.15),
                        child: Text(
                          '${index + 1}',
                          style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      title: Text(tr(step)),
                    ),
                ],
              ),
          ],
          if (_showsHistory && all.isNotEmpty) ...[
            FormSection(
              header: tr('Bestwerte'),
              children: [
                if (records.heaviestKg case final heaviest?)
                  LabeledRow(label: tr('Höchstgewicht'), value: tr('{0} kg', [GermanFormat.number(heaviest)])),
                if (records.bestOneRepMaxKg case final oneRepMax?)
                  LabeledRow(
                    label: tr('Geschätztes 1RM'),
                    value: tr('{0} kg', [GermanFormat.number(oneRepMax.roundToDouble())]),
                  ),
                if (records.mostReps case final reps?) LabeledRow(label: tr('Meiste Wiederholungen'), value: '$reps'),
                if (records.bestVolumeKg case final volume?)
                  LabeledRow(
                    label: tr('Beste bewegte Last'),
                    value: tr('{0} kg', [GermanFormat.number(volume.roundToDouble())]),
                  ),
              ],
            ),
            if (history.length > 1) ExerciseHistoryCharts(history: history),
            if (records.bestOneRepMaxKg case final oneRepMax?)
              FormSection(
                header: tr('Gewicht je Wiederholungszahl'),
                footer: tr('Geschätzt aus deinem besten 1RM; zum Einordnen, nicht als Vorgabe.'),
                children: [
                  for (final reps in const [1, 3, 5, 8, 10, 12])
                    LabeledRow(
                      label: reps == 1 ? tr('1 Wiederholung') : tr('{0} Wiederholungen', [reps]),
                      value: tr('{0} kg', [
                        GermanFormat.number(GymStats.weightFor(oneRepMaxKg: oneRepMax, reps: reps)),
                      ]),
                    ),
                ],
              ),
            if (history.length < all.length && !showsDone)
              FormSection(
                children: [
                  PlusNotice(
                    feature: PlusFeature.gymHistory,
                    title: olderSessions(all.length - history.length),
                    detail: tr('Älter als {0} Monate, im Abo enthalten', [AppAccess.freeHistoryMonths]),
                  ),
                ],
              ),
            if (history.isNotEmpty)
              FormSection(
                header: tr('Einheiten'),
                children: [
                  for (final point in history.reversed)
                    ListTile(
                      title: Text(
                        dateFormat('EEE, d.M.').format(point.day.referenceDate),
                        style: AppText.callout(context).copyWith(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        [
                          for (final set in point.sets)
                            '${set.weightKg > 0 ? tr('{0} kg × {1}', [GermanFormat.number(set.weightKg), set.reps]) : tr('{0} Wdh.', [set.reps])}'
                                '${set.rir == null ? '' : ' (RIR ${set.rir})'}',
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
          ] else if (_showsHistory)
            FormSection(
              children: [
                ListTile(
                  title: Text(
                    tr(
                      'Noch keine Sätze erfasst. Nach der ersten Einheit stehen hier Bestwerte, Diagramme und alle Sätze.',
                    ),
                    style: secondary,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// „12 ältere Einheiten“.
String olderSessions(int count) => count == 1 ? tr('1 ältere Einheit') : tr('{0} ältere Einheiten', [count]);

/// Vorhandene Geräte: bestimmt Vorschläge und die Auswahl in der Bibliothek; Stange und Scheiben für den Rechner.
class EquipmentSettingsScreen extends ConsumerWidget {
  const EquipmentSettingsScreen({super.key});

  static const plateOptions = <double>[25, 20, 15, 10, 5, 2.5, 2, 1.25, 1, 0.5];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final gym = settings.gym;
    void change(void Function(GymSettings gym) update) => changeGym(settings, update);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ausstattung'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Schnellauswahl'),
            children: [
              for (final (label, set) in [
                (tr('Fitnessstudio (alles)'), Equipment.gym),
                (tr('Zuhause mit Kurzhanteln'), Equipment.homeDumbbells),
                (tr('Ohne Geräte'), Equipment.none),
              ])
                ListTile(
                  title: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                  onTap: () => change((gym) => gym.equipment = {...set}),
                ),
            ],
          ),
          FormSection(
            header: tr('Geräte'),
            children: [
              for (final item in Equipment.values)
                SwitchListTile.adaptive(
                  title: Text(item.label),
                  value: gym.equipment.contains(item),
                  onChanged: (on) => change((gym) => on ? gym.equipment.add(item) : gym.equipment.remove(item)),
                ),
            ],
          ),
          FormSection(
            header: tr('Stange und Scheiben'),
            footer: tr(
              'Für den Scheibenrechner und die Aufwärmsätze. Eine andere Stange je Übung (z. B. SZ-Stange) stellst '
              'du während der Einheit im Menü der Übung ein.',
            ),
            children: [
              ListTile(
                title: Text(tr('Langhantelstange')),
                trailing: DropdownButton<double>(
                  value: const <double>[20, 15, 10, 7.5].contains(gym.barKg) ? gym.barKg : 20,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final weight in const <double>[20, 15, 10, 7.5])
                      DropdownMenuItem(value: weight, child: Text(tr('{0} kg', [GermanFormat.number(weight)]))),
                  ],
                  onChanged: (weight) {
                    if (weight != null) change((gym) => gym.barKg = weight);
                  },
                ),
              ),
              for (final plate in plateOptions)
                SwitchListTile.adaptive(
                  title: Text(tr('Scheibe {0} kg', [GermanFormat.number(plate)])),
                  value: gym.plates.contains(plate),
                  onChanged: (on) => change((gym) {
                    gym.plates.removeWhere((other) => other == plate);
                    if (on) gym.plates = [...gym.plates, plate]..sort((a, b) => b.compareTo(a));
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Eigene Routinen und Vorschläge passend zu Profil und Ausstattung (Port von `RoutinesView`).
class RoutinesScreen extends ConsumerWidget {
  const RoutinesScreen({super.key, required this.gym, required this.start, required this.preview});

  final GymController gym;

  /// Sofort starten (Wiedergabe-Knopf) bzw. erst ansehen (Tippen auf den Plan).
  final void Function(Routine routine) start;
  final void Function(Routine routine) preview;

  static Routine duplicate(Routine routine) => Routine(
    name: tr('{0} (Kopie)', [routine.name]),
    items: [
      for (final item in routine.items) RoutineItem.fromJson({...item.toJson(), 'id': newUuid()})!,
    ],
  );

  Future<void> _edit(BuildContext context, WidgetRef ref, Routine routine) async {
    final saved = await Navigator.of(context)
        .push<Routine>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => RoutineEditor(routine: routine)));
    if (saved == null) return;
    changeGym(ref.read(coachSettingsProvider), (gym) {
      final index = gym.routines.indexWhere((other) => other.id == saved.id);
      if (index >= 0) {
        gym.routines[index] = saved;
      } else {
        gym.routines.add(saved);
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final routines = settings.gym.routines;
    final suggestions = RoutineTemplates.suggest(profile: settings.profile, equipment: settings.gym.equipment);
    final access = ref.watch(appAccessProvider);
    Future<void> add(void Function(GymSettings gym) change, {bool? allowed}) async {
      if (await requirePlus(
        context,
        PlusFeature.routines,
        allowed: allowed ?? access.canAddRoutines(settings.gym.routines.length),
      )) {
        changeGym(settings, change);
      }
    }

    bool canAdopt(int adding) => access.canAdoptTemplates(
      existing: settings.gym.routines.map((routine) => routine.name),
      templates: suggestions.map((routine) => routine.name),
      adding: adding,
    );
    final theme = Theme.of(context);
    final secondary = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Trainingspläne'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Ein paar Fragen zu Ziel, Tagen und Beschwerden, dann ein Plan aus deinem Verlauf und deiner '
              'Ausstattung – von den Regeln geprüft.',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: Text(tr('KI-Trainingsplan erstellen'), style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => GymPlanScreen(gym: gym))),
              ),
            ],
          ),
          FormSection(
            header: tr('Meine Trainingspläne'),
            footer: tr(
              'Antippen zeigt den Plan vor dem Start, Stift bearbeitet, lange drücken dupliziert. Ziehen zum Sortieren.',
            ),
            children: [
              if (routines.isEmpty)
                ListTile(
                  title: Text(
                    tr('Noch kein eigener Trainingsplan. Übernimm einen Vorschlag oder lege selbst einen an.'),
                    style: secondary,
                  ),
                ),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) => changeGym(settings, (gym) {
                  final routine = gym.routines.removeAt(from);
                  gym.routines.insert(to, routine);
                }),
                children: [
                  for (final (index, routine) in routines.indexed)
                    Dismissible(
                      key: ValueKey(routine.id),
                      direction: DismissDirection.endToStart,
                      background: Container(color: AppColors.of(context).alert),
                      onDismissed: (_) =>
                          changeGym(settings, (gym) => gym.routines.removeWhere((other) => other.id == routine.id)),
                      child: ListTile(
                        leading: ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle)),
                        title: Text(tr(routine.name), style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          tr(
                            '{0} Übungen · '
                            '{1} Sätze',
                            [routine.items.length, routine.items.fold<int>(0, (sum, item) => sum + item.sets)],
                          ),
                        ),
                        onTap: () => preview(routine),
                        onLongPress: () => unawaited(add((gym) => gym.routines.add(duplicate(routine)))),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GymShareButton(onShare: (context) => shareRoutine(context, ref, routine)),
                            IconButton(
                              tooltip: tr('Bearbeiten'),
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _edit(context, ref, routine),
                            ),
                            IconButton(
                              tooltip: tr('Starten'),
                              icon: const Icon(Icons.play_arrow),
                              onPressed: () => start(routine),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Neuen Trainingsplan anlegen')),
                onTap: () async {
                  final allowed = access.canAddRoutines(settings.gym.routines.length);
                  if (!await requirePlus(context, PlusFeature.routines, allowed: allowed) || !context.mounted) return;
                  await _edit(context, ref, Routine(name: tr('Neuer Plan'), items: []));
                },
              ),
            ],
          ),
          FormSection(
            header: tr('Vorschläge für {0} Krafttage pro Woche', [
              settings.profile.schedule.count(TrainingSport.strength).clamp(1, 7),
            ]),
            footer: tr(
              'Jeder große Muskel kommt mindestens zweimal pro Woche dran. Die Übungen passen zu deiner Ausstattung '
              'und lassen sich nach dem Übernehmen frei ändern.',
            ),
            children: [
              for (final routine in suggestions)
                ListTile(
                  title: Text(tr(routine.name), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(routine.items.map((item) => tr(item.name)).join(' · ')),
                  trailing: TextButton(
                    onPressed: routines.any((other) => other.name == routine.name)
                        ? null
                        : () => unawaited(add((gym) => gym.routines.add(routine), allowed: canAdopt(1))),
                    child: Text(tr('Übernehmen')),
                  ),
                ),
              if (suggestions.length > 1)
                ListTile(
                  title: Text(tr('Alle übernehmen'), style: TextStyle(color: theme.colorScheme.primary)),
                  onTap: () {
                    final existing = {for (final routine in routines) routine.name};
                    final missing = suggestions.where((routine) => !existing.contains(routine.name)).toList();
                    unawaited(add((gym) => gym.routines.addAll(missing), allowed: canAdopt(missing.length)));
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
