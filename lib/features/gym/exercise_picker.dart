import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/exercise_figure.dart';
import '../../ui/tokens.dart';
import '../subscription/paywall_screen.dart';
import '../subscription/plus_views.dart';
import 'exercise_browser.dart';
import 'gym_library.dart';
import 'gym_providers.dart';

/// Filter nach Muskelgruppe als Chips („Alle“ hebt ihn auf).
class MuscleGroupChips extends StatelessWidget {
  const MuscleGroupChips({super.key, required this.selection, required this.onChanged});

  final MuscleGroup? selection;
  final ValueChanged<MuscleGroup?> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      spacing: 8,
      children: [
        ChoiceChip(label: Text(tr('Alle')), selected: selection == null, onSelected: (_) => onChanged(null)),
        for (final group in MuscleGroup.values.where((group) => group != MuscleGroup.other))
          ChoiceChip(
            label: Text(group.label),
            selected: selection == group,
            onSelected: (_) => onChanged(selection == group ? null : group),
          ),
      ],
    ),
  );
}

/// Standbild der Ausführung, Name, Geräte und „eigene Übung“.
class ExerciseLabel extends StatelessWidget {
  const ExerciseLabel({
    super.key,
    required this.exercise,
    this.onTap,
    this.trailing,
    this.selected = false,
    this.locked = false,
  });

  final ExerciseInfo exercise;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Ausgewählt (Mehrfachauswahl in der Übungsauswahl).
  final bool selected;

  /// Nur im Abo: Schloss statt [trailing].
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final detail = [
      if (locked) tr('Im Abo enthalten') else exercise.equipment.map((item) => item.label).join(' / '),
      if (exercise.isCustom) tr('eigene Übung'),
    ].where((text) => text.isNotEmpty).join(' · ');
    final match = ExerciseMotions.match(exercise.id, name: exercise.name, info: exercise);
    final shown = match?.similarTo ?? exercise;
    return ListTile(
      leading: match == null
          ? const SizedBox(width: 52)
          : ExerciseThumbnail(
              motion: match.motion,
              involvement: MuscleMap.involvement(shown.id, group: shown.group),
            ),
      title: WholeWordsText(tr(exercise.name)),
      subtitle: detail.isEmpty ? null : WholeWordsText(detail),
      trailing: locked ? Icon(Icons.lock_outline, semanticLabel: tr('gesperrt')) : trailing,
      selected: selected,
      onTap: onTap,
    );
  }
}

/// Übung auswählen (für Training und Routinen); gibt die gewählte Übung zurück (Port von `ExercisePickerView`).
/// Mit [multiple] (Trainingsplan) werden mehrere Übungen angetippt und mit „Hinzufügen“ in dieser Reihenfolge als
/// `List<ExerciseInfo>` zurückgegeben.
class ExercisePickerScreen extends ConsumerStatefulWidget {
  const ExercisePickerScreen({super.key, this.multiple = false, this.inWorkout = false});

  final bool multiple;

  /// Im laufenden Training führt Gesperrtes nicht zum Kaufbildschirm, sondern zu einer freien Übung.
  final bool inWorkout;

  /// Mehrere Übungen auf einmal wählen; leer bei „Abbrechen“.
  static Future<List<ExerciseInfo>> pickMany(BuildContext context, {bool inWorkout = false}) async =>
      await Navigator.of(context).push<List<ExerciseInfo>>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ExercisePickerScreen(multiple: true, inWorkout: inWorkout),
        ),
      ) ??
      const [];

  @override
  ConsumerState<ExercisePickerScreen> createState() => _ExercisePickerScreenState();
}

class _ExercisePickerScreenState extends ConsumerState<ExercisePickerScreen> {
  final _search = TextEditingController();

  /// Gewählte Übungen in der Reihenfolge des Antippens (nur bei Mehrfachauswahl).
  final _selected = <ExerciseInfo>[];

  bool _isSelected(ExerciseInfo exercise) => _selected.any((item) => item.id == exercise.id);

  Future<void> _tap(ExerciseInfo exercise) async {
    final access = ref.read(appAccessProvider);
    if (access.canUseExercise(exercise)) return _choose(exercise);
    if (!widget.inWorkout) {
      if (await PaywallScreen.show(context, PlusFeature.exercises) && mounted) _choose(exercise);
      return;
    }
    final free = await offerFreeAlternative(context, access, exercise);
    if (free != null && mounted && !_isSelected(free)) _choose(free);
  }

  void _choose(ExerciseInfo exercise) {
    if (!widget.multiple) {
      Navigator.of(context).pop(exercise);
      return;
    }
    setState(() {
      if (_isSelected(exercise)) {
        _selected.removeWhere((item) => item.id == exercise.id);
      } else {
        _selected.add(exercise);
      }
    });
  }

  Future<void> _create() async {
    if (!await mayCreateExercise(context, ref, inWorkout: widget.inWorkout) || !mounted) return;
    final exercise = await Navigator.of(context).push<ExerciseInfo>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => CustomExerciseEditor(initialName: _search.text)),
    );
    if (exercise != null && mounted) _choose(exercise);
  }

  /// Anleitung, Animation und eigener Verlauf, ohne die Auswahl zu verlassen.
  void _info(ExerciseInfo exercise) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExerciseDetailScreen(exerciseID: exercise.id, gym: ref.read(gymControllerProvider)),
      ),
    ),
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(appAccessProvider);
    return Scaffold(
      appBar: AppBar(
        title: CompactText(widget.multiple ? tr('Übungen wählen') : tr('Übung wählen')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [
          if (widget.multiple)
            TextButton(
              onPressed: _selected.isEmpty ? null : () => Navigator.of(context).pop(<ExerciseInfo>[..._selected]),
              child: CompactText(tr('Hinzufügen')),
            ),
        ],
        bottom: ExerciseSearchBar(controller: _search, hint: tr('Übung suchen'), height: searchRowHeight(context)),
      ),
      // Im Daumenbereich, sobald etwas gewählt ist.
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => Navigator.of(context).pop(<ExerciseInfo>[..._selected]),
                  child: Text(
                    _selected.length == 1 ? tr('1 Übung hinzufügen') : tr('{0} Übungen hinzufügen', [_selected.length]),
                  ),
                ),
              ),
            ),
      body: ExerciseBrowser(
        search: _search,
        create: () => unawaited(_create()),
        top: widget.multiple
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _selected.isEmpty
                      ? tr('Tippe alle Übungen an, die dazukommen sollen, dann „Hinzufügen“.')
                      : tr('{0} gewählt: {1}', [_selected.length, _selected.map((item) => tr(item.name)).join(', ')]),
                  style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                ),
              )
            : null,
        row: (exercise) => ExerciseLabel(
          exercise: exercise,
          locked: !access.canUseExercise(exercise),
          selected: widget.multiple && _isSelected(exercise),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: tr('Anleitung zu {0}', [tr(exercise.name)]),
                icon: const Icon(Icons.info_outline),
                onPressed: () => _info(exercise),
              ),
              if (widget.multiple)
                Icon(
                  _isSelected(exercise) ? Icons.check_circle : Icons.circle_outlined,
                  semanticLabel: _isSelected(exercise) ? tr('ausgewählt') : tr('nicht ausgewählt'),
                ),
            ],
          ),
          onTap: () => unawaited(_tap(exercise)),
        ),
      ),
    );
  }
}

/// Passt noch eine eigene Übung dazu? Sonst Kaufbildschirm, im laufenden Training nur ein Hinweis.
Future<bool> mayCreateExercise(BuildContext context, WidgetRef ref, {bool inWorkout = false}) async {
  final existing = ref.read(coachSettingsProvider).gym.customExercises.length;
  final allowed = ref.read(appAccessProvider).canAddCustomExercise(existing);
  if (allowed || !inWorkout) return requirePlus(context, PlusFeature.customExercises, allowed: allowed);
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(tr('Eigene Übungen')),
      content: Text(
        tr(
          'Kostenlos sind {0} eigene Übungen dabei, mehr gibt es im Abo. Nimm für heute eine '
          'ähnliche aus der Liste.',
          [AppAccess.freeCustomExercises],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(tr('Verstanden')))],
    ),
  );
  return false;
}

/// Eigene Übung anlegen oder ([exercise]) ändern und löschen; wird in den Gym-Einstellungen gespeichert.
class CustomExerciseEditor extends ConsumerStatefulWidget {
  const CustomExerciseEditor({super.key, this.initialName = '', this.exercise});

  final String initialName;

  /// Vorhandene eigene Übung, die geändert wird.
  final ExerciseInfo? exercise;

  @override
  ConsumerState<CustomExerciseEditor> createState() => _CustomExerciseEditorState();
}

class _CustomExerciseEditorState extends ConsumerState<CustomExerciseEditor> {
  late final _name = TextEditingController(text: widget.exercise?.name ?? widget.initialName);
  late MuscleGroup _group = widget.exercise?.group ?? MuscleGroup.chest;
  late Equipment _equipment = widget.exercise?.equipment.firstOrNull ?? Equipment.dumbbell;
  late ExerciseTracking _tracking = widget.exercise?.tracking ?? ExerciseTracking.weightReps;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _delete(ExerciseInfo exercise) async {
    final settings = ref.read(coachSettingsProvider);
    final plans = settings.gym.routinesWith(exercise.id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('„{0}“ löschen?', [tr(exercise.name)])),
        content: Text(
          tr(
            'Gespeicherte Einheiten behalten ihre Sätze.'
            '{0}',
            [
              plans.isEmpty
                  ? ''
                  : tr(' Aus {0} wird die Übung entfernt.', [
                      plans.map((plan) => tr('„{0}“', [plan.name])).join(', '),
                    ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(dialog).alert)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    settings.gym = settings.gym..removeCustom(exercise.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.exercise == null ? tr('Eigene Übung') : tr('Übung bearbeiten')),
      leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
      leadingWidth: 100,
      actions: [
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => TextButton(
            onPressed: _name.text.trim().isEmpty
                ? null
                : () {
                    final exercise = ExerciseInfo.custom(
                      name: _name.text,
                      group: _group,
                      equipment: _equipment,
                      tracking: _tracking,
                      id: widget.exercise?.id,
                    );
                    final settings = ref.read(coachSettingsProvider);
                    settings.gym = settings.gym..updateCustom(exercise);
                    Navigator.of(context).pop(exercise);
                  },
            child: CompactText(tr('Sichern')),
          ),
        ),
      ],
    ),
    body: ListView(
      children: [
        FormSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _name,
                autofocus: widget.exercise == null,
                decoration: InputDecoration(labelText: tr('Name')),
              ),
            ),
            MenuPickerTile<MuscleGroup>(
              title: tr('Muskel'),
              value: _group,
              values: MuscleGroup.values,
              label: (group) => group.label,
              onChanged: (group) => setState(() => _group = group),
            ),
            MenuPickerTile<Equipment>(
              title: tr('Gerät'),
              value: _equipment,
              values: Equipment.values,
              label: (item) => item.label,
              onChanged: (item) => setState(() => _equipment = item),
            ),
            MenuPickerTile<ExerciseTracking>(
              title: tr('Erfassung'),
              value: _tracking,
              values: ExerciseTracking.values,
              label: (tracking) => switch (tracking) {
                ExerciseTracking.weightReps => tr('Gewicht × Wiederholungen'),
                ExerciseTracking.reps => tr('Nur Wiederholungen'),
                ExerciseTracking.time => tr('Haltezeit (Sekunden)'),
              },
              onChanged: (tracking) => setState(() => _tracking = tracking),
            ),
          ],
        ),
        if (widget.exercise case final exercise?)
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Übung löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                onTap: () => unawaited(_delete(exercise)),
              ),
            ],
          ),
      ],
    ),
  );
}
