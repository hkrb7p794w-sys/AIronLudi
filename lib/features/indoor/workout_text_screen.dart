import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'custom_workout_screens.dart';
import 'indoor_providers.dart';
import 'indoor_workout_views.dart';
import 'workout_import.dart';

/// Eigene Workouts › Als Text schreiben (Auftrag vom 23.12.2026): eine Zeile je Abschnitt, darunter sofort die Vorschau
/// und, was sich nicht lesen ließ. „Weiter“ öffnet das Workout zum Prüfen und Sichern.
class WorkoutTextScreen extends ConsumerStatefulWidget {
  const WorkoutTextScreen({super.key});

  @override
  ConsumerState<WorkoutTextScreen> createState() => _WorkoutTextScreenState();
}

class _WorkoutTextScreenState extends ConsumerState<WorkoutTextScreen> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _next(WorkoutTextResult result) => unawaited(
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => CustomWorkoutEditorScreen(workout: result.workout(newCustomWorkoutId()), isNew: true),
      ),
    ),
  );

  Future<bool> _discard() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Text verwerfen?')),
          content: Text(tr('Das Workout ist noch nicht gesichert.')),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Weiter bearbeiten'))),
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Verwerfen'))),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final empty = _text.text.trim().isEmpty;
    final result = WorkoutText.parse(_text.text);
    final workout = result.workout('text');
    const page = EdgeInsets.symmetric(horizontal: LiquidSpacing.page);
    return PopScope(
      canPop: empty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !await _discard() || !context.mounted) return;
        _text.clear();
        // Erst im nächsten Bild ist Zurück erlaubt.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.of(context).pop();
        });
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Workout als Text')),
          actions: [
            TextButton(
              key: const ValueKey('quads:text-weiter'),
              onPressed: result.isComplete ? () => _next(result) : null,
              child: CompactText(tr('Weiter')),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
          children: [
            Padding(
              padding: page,
              child: TextField(
                key: const ValueKey('quads:text-eingabe'),
                controller: _text,
                minLines: 6,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr('Ein Abschnitt je Zeile'),
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (empty)
              FormSection(
                header: tr('So geht es'),
                footer: tr(
                  'Ziel: % der FTP, Watt oder Zone 1–5 (Puls). Dauer: 45 s, 10 min, 1:30 oder 1 h. „50-75 %“ ist eine '
                  'Rampe, „88-93 %“ die Mitte. Aufwärmen, Ausklang und Pause gehen ohne Ziel.',
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(WorkoutText.example, style: AppText.body(context)),
                  ),
                  ListTile(
                    key: const ValueKey('quads:text-beispiel'),
                    leading: const Icon(Icons.content_paste_go),
                    title: Text(tr('Beispiel übernehmen')),
                    onTap: () => _text.text = WorkoutText.example,
                  ),
                ],
              ),
            if (result.blocks.isNotEmpty)
              Padding(
                padding: page.copyWith(top: LiquidSpacing.m),
                child: LiquidCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(workout.title, style: AppText.headline(context)),
                      Text(
                        customWorkoutCaption(workout, ftp: ftp),
                        key: const ValueKey('quads:text-summe'),
                        style: AppText.callout(context),
                      ),
                      const SizedBox(height: LiquidSpacing.s),
                      WorkoutProfile(workout: workout.toTrainer(ftp: ftp)),
                      const SizedBox(height: LiquidSpacing.s),
                      for (final block in result.blocks)
                        Text(
                          [
                            if (block.repeat > 1) '${block.repeat} ×',
                            block.steps
                                .map(
                                  (step) => [
                                    '${step.kindLabel} ${workoutClock(step.seconds)}',
                                    step.targetLabel,
                                    if (step.cadence case final cadence?) '$cadence ${tr('U/min')}',
                                  ].join(', '),
                                )
                                .join(' + '),
                          ].join(' '),
                          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                        ),
                    ],
                  ),
                ),
              ),
            if (!empty && result.problems.isNotEmpty)
              FormSection(
                header: tr('Noch nicht verstanden'),
                children: [
                  for (final problem in result.problems)
                    ListTile(
                      key: ValueKey('quads:text-fehler:${problem.line}'),
                      leading: const Icon(Icons.error_outline),
                      title: Text(tr('Zeile {0}', [problem.line])),
                      subtitle: Text(problem.message),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
