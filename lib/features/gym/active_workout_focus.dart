part of 'active_workout_screen.dart';

/// Fokus-Karte: Titel, Animation, Gewicht und Wiederholungen passen ohne Scrollen auf den Bildschirm („Satz erledigt“
/// steht fest darunter). Notizen, letzte Leistungen und die nächste Übung folgen beim Scrollen.
class FocusCard extends ConsumerStatefulWidget {
  const FocusCard({super.key, required this.session, required this.gym, required this.edit});

  final GymSession session;
  final GymController gym;
  final void Function(String exerciseID, int set, SetField field) edit;

  @override
  ConsumerState<FocusCard> createState() => _FocusCardState();
}

class _FocusCardState extends ConsumerState<FocusCard> {
  final _scroll = ScrollController();

  /// Zuletzt gezeigte Übung: Bei einer neuen steht wieder das Wesentliche im Bild.
  String? _shown;

  GymSession get session => widget.session;
  GymController get gym => widget.gym;

  /// Ab dieser Höhe (bei normaler Schrift) passt die Übungsleiste bzw. die Animation über die Eingabe.
  static const _stripFrom = 400.0;
  static const _motionFrom = 500.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow(String? exerciseID) {
    if (_shown != null && exerciseID != _shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    _shown = exerciseID;
  }

  @override
  Widget build(BuildContext context) {
    final target = focusTarget(session, gym.focusExerciseID, holding: gym.holding);
    final exercise = target == null ? null : session.exercises[target.exercise];
    _follow(exercise?.id);
    final gymSettings = ref.watch(coachSettingsProvider).gym;
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(10) / 10);
    final strip = _ExerciseStrip(session: session, gym: gym, shown: target?.exercise);
    const padding = EdgeInsets.symmetric(horizontal: 16);
    return LayoutBuilder(
      builder: (context, constraints) {
        final set = target?.set;
        final stripOnTop = set == null || constraints.maxHeight >= _stripFrom * scale;
        final hasMotion =
            exercise != null &&
            ref
                .watch(appAccessProvider)
                .canShowMotion(
                  ExerciseMotionView.shownID(
                    exercise.exerciseID,
                    name: exercise.name,
                    info: gymSettings.exercise(exercise.exerciseID),
                  ),
                );
        final motionOnTop = hasMotion && set != null && constraints.maxHeight >= _motionFrom * scale;
        return SingleChildScrollView(
          controller: _scroll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Das Wesentliche: mindestens so hoch wie der sichtbare Bereich, die Animation füllt den Rest.
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: motionOnTop ? constraints.maxHeight : 0),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: padding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (stripOnTop) ...[const SizedBox(height: 8), strip, const SizedBox(height: 8)],
                        if (exercise == null)
                          _allDone(context)
                        else ...[
                          _header(context, exercise, set),
                          if (motionOnTop)
                            Expanded(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 96),
                                child: _motion(exercise, gymSettings),
                              ),
                            )
                          else
                            const SizedBox(height: 8),
                          if (set != null)
                            _SetEditor(exercise: exercise, index: set, gym: gym, edit: widget.edit)
                          else
                            _exerciseDone(context, exercise),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    if (!stripOnTop) strip,
                    if (target != null && exercise != null) ..._more(context, exercise, target.exercise, set),
                    if (hasMotion && set != null && !motionOnTop) _motion(exercise, gymSettings, height: 150),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Weiteres zur Übung, das erst beim Scrollen kommt.
  List<Widget> _more(BuildContext context, LoggedExercise exercise, int index, int? set) => [
    ExerciseNotes(exercise: exercise, gym: gym, set: set, offersWarmUp: true),
    if (set != null) RecentPerformances(exercise: exercise, gym: gym),
    if (set != null)
      if (WorkoutFlow.upcoming(FlowPosition(exercise: index, set: set), session) case final next?
          when next.exercise == index)
        Text(
          tr('Als Nächstes: Satz {0} · {1}', [
            next.set + 1,
            exerciseSetValues(exercise.sets[next.set], of: exercise, settings: ref.watch(coachSettingsProvider).gym),
          ]),
          textAlign: TextAlign.center,
          style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
    if (WorkoutFlow.nextExercise(index, session) case final following?)
      _NextExercisePreview(exercise: session.exercises[following], gym: gym),
  ];

  /// Ausführung der Übung in 3D: drei Wiederholungen, danach Standbild mit Abspielknopf.
  Widget _motion(LoggedExercise exercise, GymSettings settings, {double? height}) => ExerciseMotionView(
    key: ValueKey(exercise.id),
    exerciseID: exercise.exerciseID,
    name: exercise.name,
    group: exercise.group,
    info: settings.exercise(exercise.exerciseID),
    custom: settings.customExercises,
    height: height,
    cycles: 3,
  );

  Widget _header(BuildContext context, LoggedExercise exercise, int? set) {
    final theme = Theme.of(context);
    final label = WorkoutFlow.supersetLabels(session)[exercise.id];
    final secondary = theme.colorScheme.onSurfaceVariant;
    // Auf der getönten Liquid-Fläche reicht das Akzentblau nicht für 4,5 : 1 – dunkler wie auf getönten Knöpfen.
    final linkOnTint = TextButton.styleFrom(foregroundColor: theme.colorScheme.onPrimaryContainer);
    // Uhr, Name und Menü in einer Zeile, damit die Eingabe ohne Scrollen ins Bild passt.
    return Column(
      children: [
        if (label != null)
          Text(
            tr('Supersatz {0}', [label]),
            style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
          ),
        Row(
          children: [
            SizedBox(
              width: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  elapsedText(session.start, DateTime.now()),
                  style: AppText.footnote(context).copyWith(
                    color: secondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                tr(exercise.name),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: exercise.skipped ? secondary : null,
                ),
              ),
            ),
            SizedBox(
              width: 48,
              child: ExerciseMenu(exercise: exercise, gym: gym),
            ),
          ],
        ),
        if (exercise.skipped)
          Text(
            tr('Übersprungen'),
            style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold, color: secondary),
          ),
        if (set != null)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              _SetKindMenu(
                set: exercise.sets[set],
                index: set,
                total: exercise.sets.length,
                change: (kind) => gym.setKind(kind, set: set, of: exercise.id),
              ),
              if (exercise.skipped)
                TextButton.icon(
                  style: linkOnTint,
                  onPressed: () => gym.resume(exercise.id),
                  icon: const Icon(Icons.undo),
                  label: Text(tr('Wieder aufnehmen')),
                )
              else
                Semantics(
                  hint: tr('Weiter mit der nächsten Übung, offene Sätze werden nicht gespeichert'),
                  child: TextButton.icon(
                    style: linkOnTint,
                    onPressed: () => gym.skip(exercise.id),
                    icon: const Icon(Icons.skip_next),
                    label: Text(tr('Überspringen')),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _exerciseDone(BuildContext context, LoggedExercise exercise) => Column(
    spacing: 12,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle, color: AppPalette.green),
          const SizedBox(width: 6),
          Text(
            tr('Alle Sätze erledigt'),
            style: AppText.title(context).copyWith(fontWeight: FontWeight.bold, color: AppPalette.green),
          ),
        ],
      ),
      OutlinedButton.icon(
        onPressed: () => gym.addSet(exercise.id),
        icon: const Icon(Icons.add_circle_outline),
        label: Text(tr('Noch einen Satz')),
      ),
      if (WorkoutFlow.current(session, preferring: exercise.id) != null)
        OutlinedButton.icon(
          onPressed: () => gym.focus(null),
          icon: const Icon(Icons.arrow_forward),
          label: Text(tr('Zur nächsten Übung')),
        ),
    ],
  );

  /// Plan geschafft: beenden oder fortsetzen (Übung dazu, übersprungene wieder aufnehmen).
  Widget _allDone(BuildContext context) {
    final skipped = [
      for (final exercise in session.exercises)
        if (exercise.skipped && exercise.sets.any((set) => !set.done)) exercise,
    ];
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        spacing: 14,
        children: [
          const Icon(Icons.emoji_events, size: 48, color: AppPalette.amber),
          Text(tr('Plan geschafft'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          Text(
            tr('{0} Sätze · {1} kg bewegt', [session.doneSetCount, GermanFormat.grouped(session.volumeKg)]),
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (skipped.isNotEmpty) ...[
            Text(tr('Übersprungen'), style: TextStyle(fontWeight: FontWeight.bold)),
            for (final exercise in skipped)
              OutlinedButton.icon(
                onPressed: () => gym.resume(exercise.id),
                icon: const Icon(Icons.undo),
                label: Text(tr('{0} nachholen', [tr(exercise.name)])),
              ),
          ],
        ],
      ),
    );
  }
}

/// Übungen als Leiste mit Fortschritt; Tippen wählt die Übung für die Fokus-Karte.
class _ExerciseStrip extends StatelessWidget {
  const _ExerciseStrip({required this.session, required this.gym, required this.shown});

  final GymSession session;
  final GymController gym;
  final int? shown;

  @override
  Widget build(BuildContext context) {
    final labels = WorkoutFlow.supersetLabels(session);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final (index, exercise) in session.exercises.indexed)
            () {
              final progress = WorkoutFlow.progress(exercise);
              final complete = progress.total > 0 && progress.done == progress.total;
              final dimmed = exercise.skipped && !complete;
              return Opacity(
                opacity: dimmed ? 0.5 : 1,
                child: Material(
                  color: index == shown
                      ? theme.colorScheme.primary.withValues(alpha: 0.2)
                      : theme.colorScheme.surfaceContainerHighest,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => gym.focus(exercise.id),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          if (complete) const Icon(Icons.check, size: 16),
                          if (dimmed) const Icon(Icons.skip_next, size: 16),
                          if (labels[exercise.id] case final label?)
                            Text(
                              label,
                              style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                            ),
                          Text(tr(exercise.name), maxLines: 1),
                          Text(
                            '${progress.done}/${progress.total}',
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// Gewicht und Wiederholungen nebeneinander, je groß mit − und +. Tippen auf eine Zahl öffnet den Ziffernblock.
/// Jede Änderung betrifft nur diesen Satz.
class _SetEditor extends ConsumerWidget {
  const _SetEditor({required this.exercise, required this.index, required this.gym, required this.edit});

  final LoggedExercise exercise;
  final int index;
  final GymController gym;
  final void Function(String exerciseID, int set, SetField field) edit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider).gym;
    final info = settings.exercise(exercise.exerciseID);
    final isTime = info?.tracking == ExerciseTracking.time;
    final step = ExerciseLibrary.rule(exercise.exerciseID, name: exercise.name, custom: settings.customExercises).step;
    final set = exercise.sets[index];
    final weight = ExerciseUnits.weightText(set.weightKg, info: info);
    // Derselbe Satz beim letzten Mal: das Ziel, das es zu halten oder zu schlagen gilt.
    final previous = gym.previousSets(exercise)[index];
    // Mit Unterstützung darf das Gewicht unter 0 gehen (−20 kg = 20 kg Hilfe).
    final lowest = ExerciseUnits.allowsAssistance(info) ? -200.0 : 0.0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        spacing: 6,
        children: [
          if (previous != null)
            Text(
              tr('Zuletzt {0}', [setValues(previous, isTime: isTime)]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              _ValueColumn(
                text: weight.value,
                unit: tr(weight.unit),
                label: tr('Gewicht'),
                minus: () => gym.setWeight(math.max(lowest, set.weightKg - step), set: index, of: exercise.id),
                plus: () => gym.setWeight(set.weightKg + step, set: index, of: exercise.id),
                edit: () => edit(exercise.id, index, SetField.weight),
              ),
              _ValueColumn(
                text: '${set.reps}',
                unit: ExerciseUnits.repsUnit(exercise.exerciseID, isTime: isTime),
                label: isTime ? tr('Sekunden') : tr('Wiederholungen'),
                minus: () => gym.setReps(set.reps - (isTime ? 5 : 1), set: index, of: exercise.id),
                plus: () => gym.setReps(set.reps + (isTime ? 5 : 1), set: index, of: exercise.id),
                edit: () => edit(exercise.id, index, SetField.reps),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Eine Spalte: Zahl (Tippen = Ziffernblock), darunter − und +.
class _ValueColumn extends StatelessWidget {
  const _ValueColumn({
    required this.text,
    required this.unit,
    required this.label,
    required this.minus,
    required this.plus,
    required this.edit,
  });

  final String text;
  final String unit;
  final String label;
  final VoidCallback minus;
  final VoidCallback plus;
  final VoidCallback edit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget round(IconData icon, String semantics, VoidCallback action) => Expanded(
      child: Semantics(
        label: semantics,
        button: true,
        excludeSemantics: true,
        child: Material(
          color: theme.colorScheme.surfaceContainerHighest,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              action();
            },
            child: SizedBox(height: 52, child: Icon(icon, size: 28)),
          ),
        ),
      ),
    );
    return Expanded(
      child: Column(
        spacing: 8,
        children: [
          Semantics(
            label: '$label: $text $unit',
            hint: tr('Tippen zum Eintippen'),
            button: true,
            excludeSemantics: true,
            child: Material(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: edit,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 80),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Feste Höhe: Beide Spalten bleiben auf einer Linie, auch wenn eine Zahl schrumpfen muss.
                      SizedBox(
                        height: 60,
                        child: CompactText(
                          text,
                          maxScale: 1.1,
                          style: TextStyle(
                            fontSize: text.length > 5 ? 30 : 46,
                            fontWeight: FontWeight.bold,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      CompactText(
                        unit.isEmpty ? label : unit,
                        style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Row(
            spacing: 8,
            children: [
              round(Icons.remove, tr('{0} verringern', [label]), minus),
              round(Icons.add, tr('{0} erhöhen', [label]), plus),
            ],
          ),
        ],
      ),
    );
  }
}

/// „Satz 2 von 4“ mit Satzart (Aufwärmen, Drop-Satz …) zum Umstellen.
class _SetKindMenu extends StatelessWidget {
  const _SetKindMenu({required this.set, required this.index, required this.total, required this.change});

  final LoggedSet set;
  final int index;
  final int total;
  final ValueChanged<SetKind> change;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: tr('Satz {0} von {1}, {2}. Satzart ändern', [index + 1, total, set.kind.label]),
      button: true,
      excludeSemantics: true,
      child: PopupMenuButton<SetKind>(
        initialValue: set.kind,
        onSelected: change,
        itemBuilder: (_) => [for (final kind in SetKind.values) PopupMenuItem(value: kind, child: Text(kind.label))],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Text(
                tr('Satz {0} von {1}', [index + 1, total]),
                style: AppText.headline(context).copyWith(color: secondary),
              ),
              if (set.kind != SetKind.working)
                Text(
                  set.kind.label,
                  style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.of(context).caution),
                ),
              Icon(Icons.unfold_more, size: 16, color: secondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vorschau der nächsten Übung: Name, Sätze und Startwerte – mit „Überspringen“, falls sie heute ausfällt.
class _NextExercisePreview extends ConsumerWidget {
  const _NextExercisePreview({required this.exercise, required this.gym});

  final LoggedExercise exercise;
  final GymController gym;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = exercise.sets.where((set) => !set.done).toList();
    final settings = ref.watch(coachSettingsProvider).gym;
    final theme = Theme.of(context);
    final secondary = AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  tr('Danach'),
                  style: AppText.caption(context).copyWith(color: secondary.color, fontWeight: FontWeight.bold),
                ),
                Text(tr(exercise.name), maxLines: 1, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  tr('{0} Sätze{1}', [
                    open.length,
                    open.isEmpty ? '' : ' · ${exerciseSetValues(open.first, of: exercise, settings: settings)}',
                  ]),
                  style: secondary,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('{0} überspringen', [tr(exercise.name)]),
            icon: const Icon(Icons.skip_next),
            onPressed: () => gym.skip(exercise.id),
          ),
        ],
      ),
    );
  }
}

/// Großer Knopf im Daumenbereich: hakt den Satz der Fokus-Karte ab (bei Halteübungen die Stoppuhr).
class _DoneButton extends ConsumerWidget {
  const _DoneButton({required this.session, required this.gym, required this.finish});

  final GymSession session;
  final GymController gym;
  final VoidCallback finish;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = focusTarget(session, gym.focusExerciseID, holding: gym.holding);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    if (target == null) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), shape: shape),
        onPressed: finish,
        icon: const Icon(Icons.sports_score),
        label: Text(
          tr('Einheit beenden'),
          style: AppText.headline(context)
              .copyWith(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onPrimary),
        ),
      );
    }
    final set = target.set;
    if (set == null) return const SizedBox.shrink();
    final exercise = session.exercises[target.exercise];
    if (ref.watch(coachSettingsProvider).gym.exercise(exercise.exerciseID)?.tracking == ExerciseTracking.time) {
      return _HoldControls(exercise: exercise, set: set, gym: gym);
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(60),
        shape: shape,
        backgroundColor: AppColors.of(context).goodFill,
      ),
      onPressed: () => gym.complete(set: set, of: exercise.id),
      icon: const Icon(Icons.check),
      label: Text(
        tr('Satz erledigt'),
        style: AppText.headline(context).copyWith(fontWeight: FontWeight.bold, color: AppPalette.onColor),
      ),
    );
  }
}
