part of 'active_workout_screen.dart';

/// Stoppuhr für Plank & Co.: Start, mitlaufende Zeit gegen das Ziel, Stopp übernimmt die Zeit und hakt ab.
class _HoldControls extends StatefulWidget {
  const _HoldControls({required this.exercise, required this.set, required this.gym});

  final LoggedExercise exercise;
  final int set;
  final GymController gym;

  @override
  State<_HoldControls> createState() => _HoldControlsState();
}

class _HoldControlsState extends State<_HoldControls> {
  bool _reached = false;

  @override
  Widget build(BuildContext context) {
    final gym = widget.gym;
    final target = widget.set < widget.exercise.sets.length ? widget.exercise.sets[widget.set].reps : 0;
    final hold = gym.hold;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    if (hold != null && hold.exercise == widget.exercise.id && hold.set == widget.set) {
      final elapsed = math.max(0, DateTime.now().difference(hold.start).inSeconds);
      if (target > 0 && elapsed >= target && !_reached) {
        _reached = true;
        unawaited(HapticFeedback.mediumImpact());
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text(
            elapsedText(hold.start, DateTime.now()),
            style: LiquidText.kpi(
              context,
              size: 48,
            ).copyWith(fontWeight: FontWeight.bold, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (target > 0)
            Text(
              HoldTimer.targetText(elapsed: elapsed, target: target),
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: elapsed >= target ? AppColors.of(context).good : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(60),
              shape: shape,
              backgroundColor: AppColors.of(context).alertFill,
            ),
            onPressed: () {
              _reached = false;
              gym.stopHold();
            },
            icon: const Icon(Icons.stop),
            label: Text(
              tr('Stopp – Zeit übernehmen'),
              style: AppText.headline(context).copyWith(fontWeight: FontWeight.bold, color: AppPalette.onColor),
            ),
          ),
          TextButton(
            onPressed: () {
              _reached = false;
              gym.cancelHold();
            },
            child: Text(tr('Abbrechen')),
          ),
        ],
      );
    }
    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(60),
              shape: shape,
              backgroundColor: AppColors.of(context).goodFill,
            ),
            onPressed: () => gym.startHold(set: widget.set, of: widget.exercise.id),
            icon: const Icon(Icons.timer),
            label: Text(
              target > 0 ? tr('Start · Ziel {0} s', [target]) : tr('Stoppuhr starten'),
              style: AppText.headline(context).copyWith(fontWeight: FontWeight.bold, color: AppPalette.onColor),
            ),
          ),
        ),
        SizedBox(
          width: 60,
          height: 60,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, shape: shape),
            onPressed: () => gym.complete(set: widget.set, of: widget.exercise.id),
            child: Semantics(label: tr('Ohne Stoppuhr erledigt ({0} s)', [target]), child: const Icon(Icons.check)),
          ),
        ),
      ],
    );
  }
}

/// Nach dem Stopp: gemessene Zeit korrigieren, falls zu spät oder zu früh gestoppt.
class _HoldCorrection extends ConsumerWidget {
  const _HoldCorrection({required this.session, required this.gym});

  final GymSession session;
  final GymController gym;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = gym.lastDone;
    if (gym.hold != null || (gym.restEndsAt == null && gym.pendingRest == null) || last == null) {
      return const SizedBox.shrink();
    }
    final exercise = session.exercises.where((exercise) => exercise.id == last.exercise).firstOrNull;
    if (exercise == null ||
        last.set >= exercise.sets.length ||
        ref.watch(coachSettingsProvider).gym.exercise(exercise.exerciseID)?.tracking != ExerciseTracking.time) {
      return const SizedBox.shrink();
    }
    final seconds = exercise.sets[last.set].reps;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Text(tr('Gehalten {0} s', [seconds]), style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            for (final delta in const [-5, -1, 1, 5])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Semantics(
                  label: tr('{0} Sekunden {1}', [delta.abs(), delta > 0 ? tr('mehr') : tr('weniger')]),
                  button: true,
                  excludeSemantics: true,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 40), padding: EdgeInsets.zero),
                    onPressed: () => gym.correctHold(delta),
                    child: Text(delta > 0 ? '+$delta' : '−${-delta}'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pause groß mit Fortschrittsbalken; darunter freiwillig RIR für den gerade erledigten Satz. Klein gemacht nur
/// Restzeit und „Weiter“ (bleibt für die nächsten Pausen).
class _RestPanel extends ConsumerWidget {
  const _RestPanel({required this.gym, required this.store});

  final GymController gym;
  final SettingsStore store;

  /// Die neue Pause gilt auch für die nächsten Male dieser Übung.
  void _adjust(WidgetRef ref, int seconds) {
    final remembered = gym.adjustRestAndRemember(seconds);
    if (remembered == null) return;
    changeGym(ref.read(coachSettingsProvider), (gym) => gym.restOverrides[remembered.exerciseID] = remembered.seconds);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final end = gym.restEndsAt;
    final now = DateTime.now();
    if (gym.pendingRest case final pending? when end == null) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: gym.startRest,
        icon: const Icon(Icons.timer_outlined),
        label: Text(tr('Pause starten · {0}', [RestText.format(pending)])),
      );
    }
    if (end == null || !end.isAfter(now)) return const SizedBox.shrink();
    final remaining = end.difference(now).inSeconds + 1;
    final countdown = '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';
    // Auf kurzen Bildschirmen zunächst klein, damit Gewicht und Wiederholungen des nächsten Satzes sichtbar bleiben.
    final collapsed = store.hasValue(SettingsKeys.gymRestPanelCollapsed)
        ? store.boolValue(SettingsKeys.gymRestPanelCollapsed)
        : MediaQuery.sizeOf(context).height < 740;
    final theme = Theme.of(context);
    if (collapsed) {
      return Material(
        color: theme.colorScheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            spacing: 10,
            children: [
              const ExcludeSemantics(child: Icon(Icons.timer_outlined)),
              Text(countdown, style: AppText.title(context).copyWith(fontWeight: FontWeight.bold)),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(onPressed: gym.skipRest, child: CompactText(tr('Weiter'))),
                ),
              ),
              IconButton(
                tooltip: tr('Pause groß anzeigen'),
                icon: const Icon(Icons.keyboard_arrow_up),
                onPressed: () => store
                    .setBool(SettingsKeys.gymRestPanelCollapsed, false)
                    .then((_) => gym.focus(gym.focusExerciseID)),
              ),
            ],
          ),
        ),
      );
    }
    final total = math.max(gym.restSeconds, 1);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Row(
              children: [
                const Icon(Icons.timer_outlined),
                const SizedBox(width: 6),
                CompactText(tr('Pause'), style: AppText.body(context).copyWith(fontWeight: FontWeight.w600)),
                IconButton(
                  tooltip: tr('Pause klein machen'),
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: () => store
                      .setBool(SettingsKeys.gymRestPanelCollapsed, true)
                      .then((_) => gym.focus(gym.focusExerciseID)),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: CompactText(
                      countdown,
                      maxScale: 1.6,
                      style: LiquidText.kpi(
                        context,
                        size: 36,
                      ).copyWith(fontWeight: FontWeight.bold, fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
                ),
              ],
            ),
            LiquidProgressBar(value: (remaining / total).clamp(0, 1)),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Semantics(
                    label: tr('Pause 15 Sekunden kürzer'),
                    button: true,
                    excludeSemantics: true,
                    child: OutlinedButton(onPressed: () => _adjust(ref, -15), child: const CompactText('−15 s')),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    label: tr('Pause 15 Sekunden länger'),
                    button: true,
                    excludeSemantics: true,
                    child: OutlinedButton(onPressed: () => _adjust(ref, 15), child: const CompactText('+15 s')),
                  ),
                ),
                Expanded(
                  child: FilledButton.tonal(
                    style: tonalButtonStyle(context),
                    onPressed: gym.skipRest,
                    child: CompactText(tr('Weiter'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
            _ReserveQuestion(gym: gym),
          ],
        ),
      ),
    );
  }
}

/// „Wie viele wären noch gegangen?“ – fünf große Knöpfe statt eines zweiten Pflicht-Tipps pro Satz.
class _ReserveQuestion extends ConsumerWidget {
  const _ReserveQuestion({required this.gym});

  final GymController gym;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider).gym;
    final last = gym.lastDone;
    final exercise = gym.active?.exercises.where((exercise) => exercise.id == last?.exercise).firstOrNull;
    if (!settings.tracksRIR ||
        last == null ||
        exercise == null ||
        last.set >= exercise.sets.length ||
        settings.exercise(exercise.exerciseID)?.tracking == ExerciseTracking.time) {
      return const SizedBox.shrink();
    }
    final current = exercise.sets[last.set].rir;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          tr('{0}, Satz {1}: wie viele wären noch gegangen?', [tr(exercise.name), last.set + 1]),
          style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        Semantics(
          label: tr('Wiederholungen in Reserve'),
          child: Row(
            spacing: 8,
            children: [
              for (var value = 0; value < 5; value++)
                Expanded(
                  child: current == value
                      ? FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: EdgeInsets.zero),
                          onPressed: () => gym.setRIR(null, set: last.set, of: exercise.id),
                          child: Text(value == 4 ? '4+' : '$value'),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), padding: EdgeInsets.zero),
                          onPressed: () => gym.setRIR(value, set: last.set, of: exercise.id),
                          child: Text(value == 4 ? '4+' : '$value'),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Liste aller Übungen mit ihren Sätzen.
class WorkoutList extends ConsumerWidget {
  const WorkoutList({
    super.key,
    required this.session,
    required this.gym,
    required this.edit,
    required this.addExercise,
    required this.showFocus,
  });

  final GymSession session;
  final GymController gym;
  final void Function(String exerciseID, int set, SetField field) edit;
  final VoidCallback addExercise;

  /// Übung auf der Fokus-Karte öffnen (Tippen auf den Namen).
  final ValueChanged<String> showFocus;

  /// Sätze mit dem, was beim letzten Mal dort stand.
  List<(LoggedSet, LoggedSet?)> _withPrevious(LoggedExercise exercise) {
    final previous = gym.previousSets(exercise);
    return [for (final (index, set) in exercise.sets.indexed) (set, previous[index])];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final labels = WorkoutFlow.supersetLabels(session);
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        ListTile(
          title: Text(
            elapsedText(session.start, DateTime.now()),
            style: AppText.title(context)
                .copyWith(fontWeight: FontWeight.bold, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          trailing: Text(
            session.doneSetCount == 1 ? tr('1 Satz') : tr('{0} Sätze', [session.doneSetCount]),
            style: TextStyle(color: secondary),
          ),
        ),
        for (final exercise in session.exercises)
          Card(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
                    child: Row(
                      spacing: 6,
                      children: [
                        if (labels[exercise.id] case final label?)
                          Text(
                            label,
                            style: TextStyle(fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
                          ),
                        Expanded(
                          child: Semantics(
                            button: true,
                            hint: tr('Auf der Fokus-Karte zeigen'),
                            child: InkWell(
                              onTap: () => showFocus(exercise.id),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 44),
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  tr(exercise.name) + (exercise.skipped ? tr(' · übersprungen') : ''),
                                  style: AppText.headline(
                                    context,
                                  ).copyWith(fontWeight: FontWeight.bold, color: exercise.skipped ? secondary : null),
                                ),
                              ),
                            ),
                          ),
                        ),
                        ExerciseMenu(exercise: exercise, gym: gym, inList: true),
                      ],
                    ),
                  ),
                  if (exercise.sets.isNotEmpty)
                    _SetHeader(isTime: settings.gym.exercise(exercise.exerciseID)?.tracking == ExerciseTracking.time),
                  for (final (index, (set, previous)) in _withPrevious(exercise).indexed)
                    Dismissible(
                      key: ValueKey(set.id),
                      direction: DismissDirection.endToStart,
                      background: Container(color: AppColors.of(context).alert),
                      onDismissed: (_) => gym.removeSet(index, from: exercise.id),
                      // Übersprungen: offene Sätze leicht ausgegraut, bleiben aber bedienbar.
                      child: Opacity(
                        opacity: exercise.skipped && !set.done ? 0.45 : 1,
                        child: _SetRow(
                          index: index,
                          set: set,
                          previous: previous,
                          isRecord: gym.recordSets.contains(set.id),
                          info: settings.gym.exercise(exercise.exerciseID),
                          exerciseID: exercise.id,
                          gym: gym,
                          edit: (field) => edit(exercise.id, index, field),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => gym.addSet(exercise.id),
                      icon: const Icon(Icons.add_circle_outline),
                      label: Text(tr('Satz hinzufügen')),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        if (ComplaintArea.hint(
                              ComplaintArea.loaded(
                                exercise.exerciseID,
                                group: exercise.group,
                                custom: settings.gym.customExercises,
                                complaints: settings.mobility.complaints,
                              ),
                            )
                            case final hint?)
                          Text(hint, style: AppText.caption(context).copyWith(color: AppColors.of(context).caution)),
                        ExerciseNotes(exercise: exercise, gym: gym, centered: false),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ListTile(leading: const Icon(Icons.add), title: Text(tr('Übungen hinzufügen')), onTap: addExercise),
      ],
    );
  }
}

/// Spalten der Satzliste: Nummer, letztes Mal, Gewicht, Wiederholungen, Haken.
abstract final class _SetColumns {
  static const number = 26.0;
  static const previous = 5;
  static const weight = 5;
  static const reps = 4;
  static const check = 48.0;
}

/// Überschriften der Satzliste.
class _SetHeader extends StatelessWidget {
  const _SetHeader({required this.isTime});

  final bool isTime;

  @override
  Widget build(BuildContext context) {
    final style = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget cell(String text, int flex) => Expanded(
      flex: flex,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, style: style),
      ),
    );
    // Vorgelesen wird jeder Satz mit seinen Einheiten; die Überschrift wäre doppelt.
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 2),
        child: Row(
          spacing: 6,
          children: [
            SizedBox(
              width: _SetColumns.number,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(tr('Satz'), style: style),
              ),
            ),
            cell(tr('Zuletzt'), _SetColumns.previous),
            cell(Units.weightUnit, _SetColumns.weight),
            cell(isTime ? tr('Sekunden') : tr('Wdh.'), _SetColumns.reps),
            const SizedBox(width: _SetColumns.check),
          ],
        ),
      ),
    );
  }
}

/// Ein Satz in der Liste: Werte groß und antippbar (Ziffernblock), Abhaken mit großem Tippziel; lange drücken für
/// Satzart und Wiederholungen in Reserve.
class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.index,
    required this.set,
    required this.previous,
    required this.isRecord,
    required this.info,
    required this.exerciseID,
    required this.gym,
    required this.edit,
  });

  final int index;
  final LoggedSet set;

  /// Derselbe Satz beim letzten Mal; Tippen übernimmt ihn.
  final LoggedSet? previous;

  /// Hat in dieser Einheit einen Bestwert aufgestellt.
  final bool isRecord;
  final ExerciseInfo? info;
  final String exerciseID;
  final GymController gym;
  final ValueChanged<SetField> edit;

  Future<void> _menu(BuildContext context, bool isTime) async {
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(tr('Satzart'), style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final kind in SetKind.values)
              ListTile(
                title: Text(kind.label),
                trailing: kind == set.kind ? const Icon(Icons.check) : null,
                onTap: () => Navigator.of(sheet).pop(() => gym.setKind(kind, set: index, of: exerciseID)),
              ),
            if (set.done && !isTime) ...[
              ListTile(
                title: Text(tr('Wiederholungen in Reserve'), style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              for (var value = 0; value < 5; value++)
                ListTile(
                  title: Text(value == 4 ? tr('4 oder mehr') : '$value'),
                  trailing: set.rir == value ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(sheet).pop(() => gym.setRIR(value, set: index, of: exerciseID)),
                ),
              ListTile(
                title: Text(tr('Keine Angabe')),
                onTap: () => Navigator.of(sheet).pop(() => gym.setRIR(null, set: index, of: exerciseID)),
              ),
            ],
          ],
        ),
      ),
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isTime = info?.tracking == ExerciseTracking.time;
    final weight = ExerciseUnits.weightText(set.weightKg, info: info);
    final repsUnit = ExerciseUnits.repsUnit(info?.id ?? '', isTime: isTime);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final big = LiquidText.kpi(context, size: 20);
    final small = AppText.caption(context).copyWith(color: muted);
    // Hilfe steht als „−20“, Zusatzgewicht als „+10“; die Einheit nennt die Überschrift.
    final short = set.weightKg == 0 ? '–' : (set.weightKg < 0 ? '−${weight.value}' : weight.value);
    Widget value(String text, int flex, String label, SetField field, {String? below}) => Expanded(
      flex: flex,
      child: Semantics(
        label: label,
        button: true,
        hint: tr('Ändern'),
        excludeSemantics: true,
        child: Material(
          color: set.done ? Colors.transparent : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => edit(field),
            onLongPress: () => _menu(context, isTime),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(text, style: big),
                    if (below != null) Text(below, style: small),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final before = previous;
    return InkWell(
      onLongPress: () => _menu(context, isTime),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
        child: Row(
          spacing: 6,
          children: [
            SizedBox(
              width: _SetColumns.number,
              child: Semantics(
                container: true,
                label: [
                  if (set.kind == SetKind.working) tr('Satz {0}', [index + 1]) else set.kind.label,
                  if (isRecord) tr('Bestwert'),
                ].join(', '),
                excludeSemantics: true,
                child: isRecord
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(Icons.emoji_events, size: 20, color: AppPalette.amber),
                      )
                    : Text(
                        set.kind.badge ?? '${index + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: set.kind == SetKind.working ? muted : AppColors.of(context).caution,
                        ),
                      ),
              ),
            ),
            Expanded(
              flex: _SetColumns.previous,
              child: before == null
                  ? ExcludeSemantics(
                      child: Center(child: Text('–', style: small)),
                    )
                  : Semantics(
                      label: tr('Zuletzt {0}', [setValues(before, isTime: isTime)]),
                      button: !set.done,
                      hint: set.done ? null : tr('Übernehmen'),
                      excludeSemantics: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: set.done ? null : () => gym.takePrevious(before, set: index, of: exerciseID),
                        onLongPress: () => _menu(context, isTime),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          alignment: Alignment.center,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              before.weightKg == 0
                                  ? '${before.reps}${isTime ? ' s' : ''}'
                                  : '${ExerciseUnits.weightNumber(before.weightKg)} × ${before.reps}${isTime ? ' s' : ''}',
                              style: AppText.footnote(context).copyWith(color: muted),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            value(
              short,
              _SetColumns.weight,
              tr('Gewicht: {0} {1}', [weight.value, tr(weight.unit)]).trim(),
              SetField.weight,
            ),
            value(
              '${set.reps}',
              _SetColumns.reps,
              '${set.reps} $repsUnit${set.done && set.rir != null ? tr(', {0} in Reserve', [set.rir]) : ''}',
              SetField.reps,
              below: set.done && set.rir != null ? 'RIR ${set.rir == 4 ? '4+' : set.rir}' : null,
            ),
            SizedBox(
              width: _SetColumns.check,
              child: IconButton(
                iconSize: 32,
                tooltip: set.done ? tr('Satz erledigt, tippen für wieder offen') : tr('Satz abhaken'),
                icon: Icon(
                  set.done ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: set.done ? AppColors.of(context).good : muted,
                ),
                onPressed: () => gym.toggleDone(set: index, of: exerciseID),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
