part of 'workout_parts.dart';

/// Übungen einer Einheit zum Ziehen, Verbinden (Supersatz) und Entfernen; gemeinsam für die laufende Einheit und die
/// Vorschau vor dem Start.
class ExerciseOrderList extends StatelessWidget {
  const ExerciseOrderList({
    super.key,
    required this.session,
    required this.detail,
    required this.onMove,
    required this.onToggleSuperset,
    required this.onRemove,
    this.header,
  });

  final GymSession session;

  /// Zweite Zeile je Übung (Fortschritt bzw. Sätze und Startgewicht).
  final String Function(LoggedExercise exercise) detail;

  /// Zielstelle wie bei [WorkoutEdits.move].
  final void Function(int from, int toOffset) onMove;
  final ValueChanged<LoggedExercise> onToggleSuperset;
  final ValueChanged<LoggedExercise> onRemove;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final exercises = session.exercises;
    final labels = WorkoutFlow.supersetLabels(session);
    return ReorderableListView(
      padding: const EdgeInsets.only(bottom: 16),
      header: header,
      onReorderItem: (from, to) => onMove(from, to > from ? to + 1 : to),
      children: [
        for (final (index, exercise) in exercises.indexed)
          ListTile(
            key: ValueKey(exercise.id),
            contentPadding: const EdgeInsets.only(left: 16, right: 4),
            // Am Griff sofort ziehen, sonst wie bisher nach langem Drücken auf die Zeile.
            leading: ReorderableDragStartListener(
              index: index,
              child: const SizedBox(width: 32, height: 44, child: Icon(Icons.drag_handle)),
            ),
            title: Text(tr(exercise.name)),
            subtitle: Text(
              [
                detail(exercise),
                if (labels[exercise.id] case final label?) tr('Supersatz {0}', [label]),
              ].join(' · '),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (exercise.supersetID != null)
                  IconButton(
                    tooltip: tr('Supersatz mit {0} auflösen', [tr(exercise.name)]),
                    icon: const Icon(Icons.link_off),
                    onPressed: () => onToggleSuperset(exercise),
                  )
                else if (index < exercises.length - 1)
                  IconButton(
                    tooltip: tr('Supersatz: {0} mit {1}', [tr(exercise.name), tr(exercises[index + 1].name)]),
                    icon: const Icon(Icons.link),
                    onPressed: () => onToggleSuperset(exercise),
                  ),
                IconButton(
                  tooltip: tr('{0} entfernen', [tr(exercise.name)]),
                  icon: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                  onPressed: () => onRemove(exercise),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Laufende Einheit ordnen: Reihenfolge, Supersätze, Übungen entfernen (mit „Rückgängig“).
class ReorderExercisesScreen extends StatelessWidget {
  const ReorderExercisesScreen({super.key, required this.gym});

  final GymController gym;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: gym,
    builder: (context, _) {
      final session = gym.active;
      return Scaffold(
        appBar: AppBar(
          title: Text(tr('Übungen ordnen')),
          automaticallyImplyLeading: false,
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
        ),
        bottomNavigationBar: switch (gym.undoLabel) {
          final label? => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: UndoToast(label: label, onUndo: gym.undo),
            ),
          ),
          null => null,
        },
        body: session == null || session.exercises.isEmpty
            ? Center(child: Text(tr('Keine Übungen in dieser Einheit')))
            : ExerciseOrderList(
                session: session,
                detail: (exercise) {
                  final progress = WorkoutFlow.progress(exercise);
                  return tr('{0}/{1} Sätze', [progress.done, progress.total]);
                },
                onMove: (from, to) => gym.moveExercises(fromOffsets: {from}, toOffset: to),
                onToggleSuperset: (exercise) => gym.toggleSuperset(exercise.id),
                onRemove: (exercise) => gym.removeExercise(exercise.id),
              ),
      );
    },
  );
}

/// Vorschau vor dem Start: Übungen, Sätze und Startwerte ansehen und für heute anpassen. Erst „Training starten“ gibt
/// die Einheit zurück; Zurück verwirft sie, der Trainingsplan bleibt in jedem Fall unverändert.
class WorkoutPreviewScreen extends ConsumerStatefulWidget {
  const WorkoutPreviewScreen({super.key, required this.draft, required this.recovered});

  final GymSession draft;
  final bool? recovered;

  @override
  ConsumerState<WorkoutPreviewScreen> createState() => _WorkoutPreviewScreenState();
}

class _WorkoutPreviewScreenState extends ConsumerState<WorkoutPreviewScreen> {
  @override
  Widget build(BuildContext context) {
    final session = widget.draft;
    final settings = ref.watch(coachSettingsProvider).gym;
    final exercises = session.exercises;
    final sets = exercises.fold(0, (sum, exercise) => sum + exercise.sets.length);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final note = AppText.footnote(context).copyWith(color: secondary);
    return Scaffold(
      appBar: AppBar(title: Text(tr(session.title))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: exercises.isEmpty ? null : () => Navigator.of(context).pop(session),
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Training starten'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ),
      body: ExerciseOrderList(
        session: session,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                exercises.isEmpty
                    ? tr('Keine Übungen')
                    : tr(
                        '{0} Übungen · {1} Sätze · '
                        'ca. {2} min',
                        [exercises.length, sets, RoutineRotation.estimatedSessionMinutes(session)],
                      ),
                style: AppText.headline(context),
              ),
              Text(tr('Änderungen hier gelten nur für heute, dein Trainingsplan bleibt gleich.'), style: note),
              if (widget.recovered == false)
                Text(
                  tr('Erholung heute eingeschränkt: Gewichte halten, ggf. weniger Sätze.'),
                  style: note.copyWith(color: AppColors.of(context).caution),
                ),
            ],
          ),
        ),
        detail: (exercise) => [
          tr('{0} Sätze', [exercise.sets.length]),
          if (exercise.sets.firstOrNull case final set?) exerciseSetValues(set, of: exercise, settings: settings),
        ].join(' · '),
        onMove: (from, to) => setState(() => WorkoutEdits.move(fromOffsets: {from}, toOffset: to, session: session)),
        onToggleSuperset: (exercise) => setState(() => WorkoutEdits.toggleSuperset(exercise.id, session)),
        onRemove: (exercise) => setState(() => exercises.removeWhere((other) => other.id == exercise.id)),
      ),
    );
  }
}

/// Deckend: Die Flächenfarbe ist durchscheinend, der Text darunter schiene sonst durch.
Color _toastColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return Color.alphaBlend(colors.surfaceContainerHighest, colors.surface.withValues(alpha: 1));
}

/// „Rückgängig“ nach einer Änderung, die etwas wegnimmt.
class UndoToast extends StatelessWidget {
  const UndoToast({super.key, required this.label, required this.onUndo});

  final String label;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    // Kein Stadion: Bei großer Schrift und langen Namen wird der Hinweis mehrzeilig.
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    color: _toastColor(context),
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          TextButton(
            onPressed: onUndo,
            child: Text(tr('Rückgängig'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    ),
  );
}

/// Neuer Bestwert, gleich beim Abhaken des Satzes; nimmt keine Tipps an und verschwindet nach ein paar Sekunden.
class RecordToast extends StatelessWidget {
  const RecordToast({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Semantics(
      liveRegion: true,
      child: Material(
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        color: _toastColor(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            spacing: 10,
            children: [
              const ExcludeSemantics(child: Icon(Icons.emoji_events, color: AppPalette.amber)),
              Expanded(
                child: Text(label, style: AppText.body(context).copyWith(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
