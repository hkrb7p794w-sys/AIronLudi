import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_shared_workouts.dart';
import 'indoor_workout_views.dart';
import 'workout_import.dart';
import 'workout_text_screen.dart';

/// AIronQuads › Eigene Workouts (Auftrag vom 13.12.2026): anlegen, bearbeiten, löschen; Vorlagen als Kopie übernehmen.
class CustomWorkoutsScreen extends ConsumerWidget {
  const CustomWorkoutsScreen({super.key, this.pickFile = pickWorkoutFile});

  /// Dateiauswahl für „Workout-Datei importieren“ (in Tests ersetzt).
  final Future<PickedWorkoutFile?> Function() pickFile;

  /// Workout-Datei ([WorkoutFile.endings]) wählen, speichern und zum Ansehen öffnen; Fehler als Hinweis mit dem, was zu tun ist.
  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    void show(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    try {
      final file = await pickFile();
      if (file == null) return;
      final (workout, message) = await importWorkoutFile(ref, file);
      show(message);
      if (context.mounted) _edit(context, workout);
    } on Object catch (error) {
      show(tr('Workout nicht importiert. {0}', [workoutImportError(error)]));
    }
  }

  void _edit(BuildContext context, CustomWorkout workout, {bool isNew = false}) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomWorkoutEditorScreen(workout: workout, isNew: isNew),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workouts = ref.watch(customWorkoutsProvider);
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    void create() => _edit(context, CustomWorkout.draft(newCustomWorkoutId()), isNew: true);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Eigene Workouts')),
        actions: [
          IconButton(
            key: const ValueKey('quads:workout-neu'),
            tooltip: tr('Neues Workout'),
            icon: const Icon(Icons.add),
            onPressed: create,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
        children: [
          FormSection(
            header: tr('Deine Workouts'),
            children: [
              if (workouts.isEmpty)
                EmptyNotice(
                  text: tr('Noch kein eigenes Workout.'),
                  action: tr('Neues Workout'),
                  icon: Icons.add,
                  onAction: create,
                )
              else
                for (final workout in workouts)
                  ListTile(
                    key: ValueKey('quads:workout:${workout.id}'),
                    title: Text(workout.label),
                    subtitle: Text(customWorkoutCaption(workout, ftp: ftp)),
                    trailing: const DisclosureChevron(),
                    onTap: () => _edit(context, workout),
                  ),
            ],
          ),
          FormSection(
            header: tr('Importieren'),
            footer: tr(
              'Workouts aus {0} und Workout-Editoren als .zwo, .erg oder .mrc, dazu .fit aus '
              'Garmin Connect. .zwo, .erg und .mrc kannst du auch antippen und mit AIronLudi öffnen.',
              [AppTerms.pick(tr('Zwift, TrainerRoad'), tr('anderen Apps'))],
            ),
            children: [
              ListTile(
                key: const ValueKey('quads:workout-import'),
                leading: const Icon(Icons.file_download_outlined),
                title: Text(tr('Workout-Datei importieren')),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(_import(context, ref)),
              ),
              ListTile(
                key: const ValueKey('quads:workout-text'),
                leading: const Icon(Icons.edit_note),
                title: Text(tr('Workout als Text schreiben')),
                subtitle: Text(tr('Zum Beispiel „3x 8 min 100 % + 4 min 55 %“')),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WorkoutTextScreen())),
                ),
              ),
            ],
          ),
          const SharedWorkoutsSection(),
          FormSection(
            header: tr('Vorlagen'),
            footer: tr('Eine Vorlage öffnet sich als Kopie, die du anpassen und sichern kannst.'),
            children: [
              for (final template in CustomWorkout.templates())
                ListTile(
                  key: ValueKey('quads:vorlage:${template.id}'),
                  leading: const Icon(Icons.content_copy),
                  title: Text(template.label),
                  subtitle: Text(customWorkoutCaption(template, ftp: ftp)),
                  onTap: () => _edit(
                    context,
                    CustomWorkout(id: newCustomWorkoutId(), title: template.label, blocks: template.blocks),
                    isNew: true,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ein Workout bearbeiten: Name, Abschnitte (Art, Dauer, Ziel, Rampe, Trittfrequenz) und Wiederholungen.
class CustomWorkoutEditorScreen extends ConsumerStatefulWidget {
  const CustomWorkoutEditorScreen({super.key, required this.workout, this.isNew = false});

  final CustomWorkout workout;
  final bool isNew;

  @override
  ConsumerState<CustomWorkoutEditorScreen> createState() => _CustomWorkoutEditorScreenState();
}

class _CustomWorkoutEditorScreenState extends ConsumerState<CustomWorkoutEditorScreen> {
  late CustomWorkout _workout = widget.workout;
  late final TextEditingController _title = TextEditingController(text: widget.workout.label);
  late bool _changed = widget.isNew;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _update(List<CustomBlock> blocks) => setState(() {
    _workout = _workout.copyWith(blocks: blocks);
    _changed = true;
  });

  List<CustomBlock> get _blocks => _workout.blocks;

  Future<void> _save() async {
    final title = _title.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(sharedWorkoutServiceProvider);
    final shared = isWorkoutShared(ref.read(sharedWorkoutsProvider).value, _workout.id);
    final saved = _workout.copyWith(title: title.isEmpty ? tr('Mein Workout') : title);
    await ref.read(customWorkoutsProvider.notifier).save(saved);
    _changed = false;
    if (mounted) Navigator.of(context).pop();
    if (!shared) return;
    // Geteiltes Workout: Freunde sollen den neuen Stand sehen.
    try {
      await service.share(saved);
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr('Gesichert, aber Freunde sehen noch den alten Stand. {0}', [sharedWorkoutError(error)])),
        ),
      );
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Workout löschen?')),
        content: Text(tr('„{0}“ wird gelöscht.', [_workout.label])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Löschen'))),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(sharedWorkoutServiceProvider);
    final shared = isWorkoutShared(ref.read(sharedWorkoutsProvider).value, _workout.id);
    await ref.read(customWorkoutsProvider.notifier).delete(_workout.id);
    _changed = false;
    if (mounted) Navigator.of(context).pop();
    if (!shared) return;
    try {
      await service.unshare(_workout.id);
    } on Object catch (error) {
      // Es steht dann unter „Von Freunden“ als „von dir“ und lässt sich von dort wiederholen.
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Gelöscht, aber Freunde sehen es noch. {0}', [sharedWorkoutError(error)]))),
      );
    }
  }

  Future<void> _leave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Änderungen verwerfen?')),
        content: Text(tr('Das Workout ist noch nicht gesichert.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Weiter bearbeiten'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Verwerfen'))),
        ],
      ),
    );
    if ((discard ?? false) && mounted) {
      setState(() => _changed = false);
      Navigator.of(context).pop();
    }
  }

  Future<void> _editStep(int block, int index) async {
    final ftp = ref.read(indoorFtpProvider) ?? 200;
    final step = await showModalBottomSheet<CustomStep>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StepSheet(step: _blocks[block].steps[index], ftp: ftp),
    );
    if (step == null) return;
    _replaceStep(block, index, step);
  }

  void _replaceStep(int block, int index, CustomStep step) => _update([
    for (final (b, item) in _blocks.indexed)
      b == block ? item.copyWith(steps: [for (final (i, old) in item.steps.indexed) i == index ? step : old]) : item,
  ]);

  void _removeStep(int block, int index) {
    final steps = [..._blocks[block].steps]..removeAt(index);
    _update([
      for (final (b, item) in _blocks.indexed)
        if (b != block) item else if (steps.isNotEmpty) item.copyWith(steps: steps),
    ]);
  }

  /// Nach oben (−1) oder unten (+1): in einer Wiederholung innerhalb ihrer Abschnitte, sonst der ganze Block.
  void _move(int block, int index, int delta) {
    final steps = _blocks[block].steps;
    if (steps.length > 1) {
      final target = index + delta;
      if (target < 0 || target >= steps.length) return;
      final moved = [...steps]
        ..removeAt(index)
        ..insert(target, steps[index]);
      _update([for (final (b, item) in _blocks.indexed) b == block ? item.copyWith(steps: moved) : item]);
      return;
    }
    final target = block + delta;
    if (target < 0 || target >= _blocks.length) return;
    _update(
      [..._blocks]
        ..removeAt(block)
        ..insert(target, _blocks[block]),
    );
  }

  void _addStep() => _update([
    ..._blocks,
    CustomBlock.single(const CustomStep(kind: WorkoutStepKind.interval, seconds: 600, value: 85)),
  ]);

  void _addRepeat() => _update([
    ..._blocks,
    const CustomBlock(
      repeat: 4,
      steps: [
        CustomStep(kind: WorkoutStepKind.interval, seconds: 120, value: 105),
        CustomStep(kind: WorkoutStepKind.recovery, seconds: 120, value: 55),
      ],
    ),
  ]);

  void _addToBlock(int block) => _update([
    for (final (b, item) in _blocks.indexed)
      b == block
          ? item.copyWith(
              steps: [
                ...item.steps,
                const CustomStep(kind: WorkoutStepKind.recovery, seconds: 60, value: 55),
              ],
            )
          : item,
  ]);

  void _setRepeat(int block, int repeat) =>
      _update([for (final (b, item) in _blocks.indexed) b == block ? item.copyWith(repeat: repeat) : item]);

  @override
  Widget build(BuildContext context) {
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final trainer = _workout.toTrainer(ftp: ftp);
    final single = _workout.steps.length == 1;
    const page = EdgeInsets.symmetric(horizontal: LiquidSpacing.page);
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.isNew ? tr('Neues Workout') : tr('Workout bearbeiten')),
          actions: [
            TextButton(
              key: const ValueKey('quads:workout-sichern'),
              onPressed: _save,
              child: CompactText(tr('Sichern')),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
          children: [
            Padding(
              padding: page,
              child: TextField(
                key: const ValueKey('quads:workout-titel'),
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Name')),
                // Neu bauen, damit „Zurück“ auch nach einer reinen Namensänderung nachfragt.
                onChanged: _changed ? null : (_) => setState(() => _changed = true),
              ),
            ),
            const SizedBox(height: LiquidSpacing.m),
            Padding(
              padding: page,
              child: LiquidCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customWorkoutCaption(_workout, ftp: ftp),
                      key: const ValueKey('quads:workout-summe'),
                      style: AppText.callout(context),
                    ),
                    const SizedBox(height: LiquidSpacing.s),
                    WorkoutProfile(workout: trainer),
                    const SizedBox(height: LiquidSpacing.xs),
                    Text(
                      tr('Watt mit deiner FTP von {0} W.', [ftp]),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
            ),
            for (final (b, block) in _blocks.indexed)
              FormSection(
                header: block.steps.length > 1 || block.repeat > 1 ? tr('Wiederholung') : null,
                children: [
                  if (block.steps.length > 1 || block.repeat > 1)
                    _CountRow(
                      key: ValueKey('quads:wiederholung:$b'),
                      title: tr('Durchgänge'),
                      value: '${block.repeat} ×',
                      onLess: block.repeat > 1 ? () => _setRepeat(b, block.repeat - 1) : null,
                      onMore: block.repeat < CustomBlock.maxRepeat ? () => _setRepeat(b, block.repeat + 1) : null,
                    ),
                  for (final (i, step) in block.steps.indexed)
                    ListTile(
                      key: ValueKey('quads:abschnitt:$b:$i'),
                      leading: Icon(Icons.circle, size: 14, color: workoutKindColor(step.kind)),
                      title: Text('${step.kindLabel} · ${workoutClock(step.seconds)}'),
                      subtitle: Text(
                        [step.targetLabel, if (step.cadence != null) '${step.cadence} ${tr('U/min')}'].join(' · '),
                      ),
                      trailing: PopupMenuButton<String>(
                        tooltip: tr('Mehr zu {0}', [step.kindLabel]),
                        onSelected: (action) => switch (action) {
                          'up' => _move(b, i, -1),
                          'down' => _move(b, i, 1),
                          _ => _removeStep(b, i),
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'up', child: Text(tr('Nach oben'))),
                          PopupMenuItem(value: 'down', child: Text(tr('Nach unten'))),
                          PopupMenuItem(value: 'delete', enabled: !single, child: Text(tr('Löschen'))),
                        ],
                      ),
                      onTap: () => _editStep(b, i),
                    ),
                  if (block.steps.length > 1 || block.repeat > 1)
                    ListTile(
                      key: ValueKey('quads:wiederholung-abschnitt:$b'),
                      leading: const Icon(Icons.add),
                      title: Text(tr('Abschnitt in die Wiederholung')),
                      onTap: () => _addToBlock(b),
                    ),
                ],
              ),
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('quads:abschnitt-neu'),
                  leading: const Icon(Icons.add),
                  title: Text(tr('Abschnitt hinzufügen')),
                  onTap: _addStep,
                ),
                ListTile(
                  key: const ValueKey('quads:wiederholung-neu'),
                  leading: const Icon(Icons.repeat),
                  title: Text(tr('Wiederholung hinzufügen')),
                  onTap: _addRepeat,
                ),
              ],
            ),
            if (!widget.isNew)
              FormSection(
                children: [
                  ShareWorkoutTile(workout: widget.workout),
                  ListTile(
                    key: const ValueKey('quads:workout-loeschen'),
                    leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                    title: Text(tr('Workout löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                    onTap: _delete,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Wert mit −/+ (ohne Schieberegler).
class _CountRow extends StatelessWidget {
  const _CountRow({super.key, required this.title, required this.value, required this.onLess, required this.onMore});

  final String title;
  final String value;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4),
    child: Row(
      children: [
        Expanded(child: Text(title, style: AppText.body(context))),
        Text(value, style: AppText.headline(context)),
        IconButton(
          tooltip: tr('{0} verringern', [title]),
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: onLess,
        ),
        IconButton(tooltip: tr('{0} erhöhen', [title]), icon: const Icon(Icons.add_circle_outline), onPressed: onMore),
      ],
    ),
  );
}

/// Einen Abschnitt bearbeiten: Art, Dauer, Ziel (Watt, % FTP, Pulszone), Rampe und Trittfrequenz.
class _StepSheet extends StatefulWidget {
  const _StepSheet({required this.step, required this.ftp});

  final CustomStep step;
  final int ftp;

  @override
  State<_StepSheet> createState() => _StepSheetState();
}

class _StepSheetState extends State<_StepSheet> {
  late CustomStep _step = widget.step;

  /// Schritt der Dauer: unter 10 min je 30 s, darüber je Minute.
  int get _secondsStep => _step.seconds < 600 ? 30 : 60;

  String _value(int value) => switch (_step.target) {
    CustomTarget.watts => '$value W',
    CustomTarget.ftpPercent => '$value % FTP',
    CustomTarget.heartRateZone => tr('Zone {0}', [value]),
  };

  void _set(CustomStep step) => setState(() => _step = step);

  @override
  Widget build(BuildContext context) {
    final range = _step.target.range;
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    final watts = _step.watts(widget.ftp);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(tr('Abschnitt'), style: AppText.headline(context)),
          const SizedBox(height: LiquidSpacing.m),
          Text(tr('Art'), style: muted),
          const SizedBox(height: LiquidSpacing.xs),
          FlowChips<WorkoutStepKind>(
            items: WorkoutStepKind.values,
            label: CustomStep.kindName,
            isSelected: (kind) => kind == _step.kind,
            onToggle: (kind) => _set(_step.copyWith(kind: kind)),
          ),
          const SizedBox(height: LiquidSpacing.s),
          _CountRow(
            key: const ValueKey('quads:abschnitt-dauer'),
            title: tr('Dauer'),
            value: workoutClock(_step.seconds),
            onLess: _step.seconds > CustomStep.minSeconds
                ? () => _set(
                    _step.copyWith(
                      seconds: (_step.seconds - _secondsStep).clamp(CustomStep.minSeconds, CustomStep.maxSeconds),
                    ),
                  )
                : null,
            onMore: _step.seconds < CustomStep.maxSeconds
                ? () => _set(
                    _step.copyWith(
                      seconds: (_step.seconds + _secondsStep).clamp(CustomStep.minSeconds, CustomStep.maxSeconds),
                    ),
                  )
                : null,
          ),
          const SizedBox(height: LiquidSpacing.s),
          Text(tr('Ziel'), style: muted),
          const SizedBox(height: LiquidSpacing.xs),
          FlowChips<CustomTarget>(
            items: CustomTarget.values,
            label: (target) => target.label,
            isSelected: (target) => target == _step.target,
            onToggle: (target) => _set(_step.withTarget(target, ftp: widget.ftp)),
          ),
          _CountRow(
            key: const ValueKey('quads:abschnitt-wert'),
            title: _step.isRamp ? tr('Start') : tr('Wert'),
            value: _value(_step.value),
            onLess: _step.value > range.min
                ? () => _set(_step.copyWith(value: (_step.value - range.step).clamp(range.min, range.max)))
                : null,
            onMore: _step.value < range.max
                ? () => _set(_step.copyWith(value: (_step.value + range.step).clamp(range.min, range.max)))
                : null,
          ),
          if (_step.target != CustomTarget.heartRateZone) ...[
            SwitchListTile(
              key: const ValueKey('quads:abschnitt-rampe'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Rampe')),
              subtitle: Text(tr('Die Leistung ändert sich gleichmäßig bis zum Ende.')),
              value: _step.endValue != null,
              onChanged: (on) => _set(_step.copyWith(endValue: () => on ? _step.value : null)),
            ),
            if (_step.endValue case final end?)
              _CountRow(
                key: const ValueKey('quads:abschnitt-ende'),
                title: tr('Ende'),
                value: _value(end),
                onLess: end > range.min
                    ? () => _set(_step.copyWith(endValue: () => (end - range.step).clamp(range.min, range.max)))
                    : null,
                onMore: end < range.max
                    ? () => _set(_step.copyWith(endValue: () => (end + range.step).clamp(range.min, range.max)))
                    : null,
              ),
          ],
          Text(
            _step.target == CustomTarget.heartRateZone
                ? tr('Start mit etwa {0} W; im ERG führt die App die Watt nach, bis der Puls in der Zone liegt.', [
                    watts.$1,
                  ])
                : tr('Mit deiner FTP: {0} W.', [watts.$1 == watts.$2 ? '${watts.$1}' : '${watts.$1}–${watts.$2}']),
            style: muted,
          ),
          SwitchListTile(
            key: const ValueKey('quads:abschnitt-trittfrequenz'),
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Trittfrequenz vorgeben')),
            value: _step.cadence != null,
            onChanged: (on) => _set(_step.copyWith(cadence: () => on ? 90 : null)),
          ),
          if (_step.cadence case final cadence?)
            _CountRow(
              title: tr('Trittfrequenz'),
              value: '$cadence ${tr('U/min')}',
              onLess: cadence > 50 ? () => _set(_step.copyWith(cadence: () => cadence - 5)) : null,
              onMore: cadence < 130 ? () => _set(_step.copyWith(cadence: () => cadence + 5)) : null,
            ),
          const SizedBox(height: LiquidSpacing.m),
          Row(
            children: [
              Expanded(
                child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
              ),
              const SizedBox(width: LiquidSpacing.m),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('quads:abschnitt-uebernehmen'),
                  onPressed: () => Navigator.of(context).pop(_step),
                  child: Text(tr('Übernehmen')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
