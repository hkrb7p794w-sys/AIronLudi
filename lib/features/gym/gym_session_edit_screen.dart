import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/error_text.dart';
import '../../ui/tokens.dart';
import 'exercise_picker.dart';

/// Gespeicherte Einheit berichtigen: Beginn, Dauer, Gewicht und Wiederholungen, Sätze und Übungen ergänzen oder
/// entfernen. Gibt `true` zurück, wenn gespeichert wurde.
class GymSessionEditScreen extends ConsumerStatefulWidget {
  const GymSessionEditScreen({super.key, required this.session});

  final GymSession session;

  @override
  ConsumerState<GymSessionEditScreen> createState() => _GymSessionEditScreenState();
}

class _GymSessionEditScreenState extends ConsumerState<GymSessionEditScreen> {
  late final GymSession _draft = widget.session.copy();
  bool _changed = false;
  bool _saving = false;

  /// Felder mit einer Eingabe, die keine Zahl ist.
  final _invalid = <String>{};

  void _change(VoidCallback change) => setState(() {
    change();
    _changed = true;
  });

  void _number(String field, double? value, ValueChanged<double> set) => _change(() {
    if (value == null) {
      _invalid.add(field);
    } else {
      _invalid.remove(field);
      set(value);
    }
  });

  void _removeSet(LoggedExercise exercise, LoggedSet set) => _change(() {
    exercise.sets.remove(set);
    _invalid.removeWhere((field) => field.startsWith(set.id));
  });

  Future<void> _pickStart() async {
    final start = _draft.start.toLocal();
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(2000),
      lastDate: now.isAfter(start) ? now : start,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null || !mounted) return;
    _change(() => GymSessionEdit.moveStart(_draft, DateTime(day.year, day.month, day.day, time.hour, time.minute)));
  }

  Future<void> _addExercise() async {
    final chosen = await ExercisePickerScreen.pickMany(context, inWorkout: true);
    if (chosen.isEmpty || !mounted) return;
    _change(() {
      for (final info in chosen) {
        final exercise = LoggedExercise(exerciseID: info.id, name: info.name, group: info.group, sets: []);
        exercise.sets.add(GymSessionEdit.nextSet(exercise));
        _draft.exercises.add(exercise);
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(gymRepositoryProvider).save(GymSessionEdit.cleaned(_draft));
      if (!mounted) return;
      _changed = false;
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Nicht gespeichert: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))])),
        ),
      );
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Änderungen verwerfen?')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Weiter bearbeiten'))),
          TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(tr('Verwerfen'))),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _changed = false);
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _invalid.isNotEmpty
        ? tr('Bitte überall eine Zahl eintragen.')
        : GymSessionEdit.problem(_draft, now: DateTime.now());
    final end = _draft.end;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmDiscard());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Einheit berichtigen')),
          actions: [
            TextButton(
              key: const ValueKey('gym:sichern'),
              onPressed: _changed && !_saving && problem == null ? _save : null,
              child: CompactText(tr('Sichern')),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (problem != null)
              FormSection(
                children: [
                  ListTile(
                    leading: Icon(Icons.warning_amber, color: AppColors.of(context).caution),
                    title: Text(problem),
                  ),
                ],
              ),
            FormSection(
              footer: _draft.garmin == null
                  ? null
                  : tr(
                      'In Garmin Connect ändert sich nichts von selbst. Dort stehen die Sätze erst neu, wenn du sie in der '
                      'Einheit erneut überträgst.',
                    ),
              children: [
                ListTile(
                  title: Text(tr('Beginn')),
                  subtitle: Text(dateFormat('EEE, d. MMM y, HH:mm').format(_draft.start.toLocal())),
                  trailing: const DisclosureChevron(),
                  onTap: _pickStart,
                ),
                if (end != null)
                  ListTile(
                    title: Text(tr('Dauer')),
                    trailing: _NumberField(
                      key: const ValueKey('gym:dauer'),
                      label: tr('Dauer in Minuten'),
                      suffix: 'min',
                      value: end.difference(_draft.start).inMinutes.toDouble(),
                      whole: true,
                      onChanged: (value) => _number(
                        'dauer',
                        value,
                        (minutes) => _draft.end = _draft.start.add(Duration(minutes: minutes.round())),
                      ),
                    ),
                  ),
              ],
            ),
            for (final exercise in _draft.exercises)
              FormSection(
                key: ValueKey(exercise.id),
                header: tr(exercise.name),
                children: [
                  for (final (index, set) in exercise.sets.indexed)
                    _SetRow(
                      key: ValueKey(set.id),
                      number: index + 1,
                      set: set,
                      isTime:
                          ref.watch(coachSettingsProvider).gym.exercise(exercise.exerciseID)?.tracking ==
                          ExerciseTracking.time,
                      onWeight: (value) => _number('${set.id}-kg', value, (kg) => set.weightKg = kg),
                      onReps: (value) => _number('${set.id}-wdh', value, (reps) => set.reps = reps.round()),
                      onRemove: () => _removeSet(exercise, set),
                    ),
                  ListTile(
                    key: ValueKey('gym:satz-${exercise.id}'),
                    leading: const Icon(Icons.add),
                    title: Text(tr('Satz hinzufügen')),
                    onTap: () => _change(() => exercise.sets.add(GymSessionEdit.nextSet(exercise))),
                  ),
                ],
              ),
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.playlist_add),
                  title: Text(tr('Übung hinzufügen')),
                  onTap: _addExercise,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({
    super.key,
    required this.number,
    required this.set,
    required this.onWeight,
    required this.onReps,
    required this.onRemove,
    required this.isTime,
  });

  final int number;
  final bool isTime;
  final LoggedSet set;
  final ValueChanged<double?> onWeight;
  final ValueChanged<double?> onReps;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4, top: 4, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          set.kind == SetKind.working ? tr('Satz {0}', [number]) : tr('Satz {0} · {1}', [number, set.kind.label]),
          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
        ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: _NumberField(
                key: ValueKey('gym:kg-${set.id}'),
                label: tr('Satz {0}, Gewicht', [number]),
                suffix: Units.weightUnit,
                value: Units.fromKilograms(set.weightKg),
                signed: true,
                onChanged: (value) => onWeight(value == null ? null : Units.toKilograms(value)),
              ),
            ),
            Expanded(
              child: _NumberField(
                key: ValueKey('gym:wdh-${set.id}'),
                label: isTime ? tr('Satz {0}, Dauer', [number]) : tr('Satz {0}, Wiederholungen', [number]),
                suffix: isTime ? 's' : tr('Wdh.'),
                value: set.reps.toDouble(),
                whole: true,
                onChanged: onReps,
              ),
            ),
            IconButton(
              tooltip: tr('Satz {0} entfernen', [number]),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: onRemove,
            ),
          ],
        ),
      ],
    ),
  );
}

/// Zahl mit Einheit; meldet `null`, wenn der Text keine Zahl ist.
class _NumberField extends StatefulWidget {
  const _NumberField({
    super.key,
    required this.label,
    required this.suffix,
    required this.value,
    required this.onChanged,
    this.whole = false,
    this.signed = false,
  });

  final String label;
  final String suffix;
  final double value;
  final bool whole;

  /// Negativ möglich (Unterstützung beim Klimmzug).
  final bool signed;
  final ValueChanged<double?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _text = TextEditingController(text: GermanFormat.plain(widget.value));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 160),
    child: Semantics(
      label: widget.label,
      child: TextField(
        controller: _text,
        textAlign: TextAlign.end,
        keyboardType: TextInputType.numberWithOptions(decimal: !widget.whole, signed: widget.signed),
        inputFormatters: [if (widget.whole) FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(suffixText: widget.suffix),
        onChanged: (text) => widget.onChanged(parseNumber(text)),
      ),
    ),
  );
}
