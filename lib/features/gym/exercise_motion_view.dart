import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/exercise_figure.dart';
import '../../ui/tokens.dart';

/// 3D-Animation zur Ausführung einer Übung; ohne passenden Ablauf (eigene Übung ohne Muskelgruppe) bleibt sie leer.
class ExerciseMotionView extends StatelessWidget {
  const ExerciseMotionView({
    super.key,
    required this.exerciseID,
    required this.name,
    required this.group,
    this.info,
    this.custom = const [],
    this.height = 280,
    this.cycles = 10,
  });

  /// Übung, deren Ablauf zu sehen ist: bei eigenen Übungen eine ähnliche.
  static String shownID(String exerciseID, {required String name, ExerciseInfo? info}) =>
      ExerciseMotions.match(exerciseID, name: name, info: info)?.similarTo?.id ?? exerciseID;

  final String exerciseID;
  final String name;
  final MuscleGroup group;
  final ExerciseInfo? info;

  /// Eigene Übungen des Nutzers, für die Muskeln.
  final List<ExerciseInfo> custom;

  /// Höhe der Figur; `null`: füllt die vorgegebene Höhe.
  final double? height;
  final int cycles;

  @override
  Widget build(BuildContext context) {
    final match = ExerciseMotions.match(exerciseID, name: name, info: info);
    if (match == null) return const SizedBox.shrink();
    final note = AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final figure = ExerciseFigure(
      motion: match.motion,
      involvement: MuscleMap.involvement(exerciseID, group: group, custom: custom),
      label: '3D-Animation: ${tr(match.similarTo?.name ?? name)}',
      height: height,
      cycles: cycles,
    );
    return Column(
      children: [
        if (height == null) Expanded(child: figure) else figure,
        if (match.similarTo case final similar?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(tr('Ähnliche Bewegung: {0}', [tr(similar.name)]), style: note, textAlign: TextAlign.center),
          ),
      ],
    );
  }
}
