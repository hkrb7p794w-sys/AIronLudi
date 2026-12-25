/// Rad-Workouts aus der Antwort einer externen KI (Claude, ChatGPT …) direkt als eigene Workouts für AIronQuads
/// (Wunsch vom 21.12.2026: „so wenig manueller Aufwand wie möglich“). Block `rad_workouts` im gleichen Format wie die
/// Rad-`schritte` im Saisonplan: `{"titel": "Sweet Spot 3×12", "schritte": [{"art": "warmup", "min": 10, "ftp": 0.5,
/// "ftp_bis": 0.75}, {"n": 3, "schritte": [...]}]}`. Ziele bleiben Anteile der FTP, damit das Workout zu jeder FTP
/// passt.
library;

import '../garmin/garmin_workout.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../plan/bike_workouts.dart';
import '../trainer/custom_workout.dart';
import '../util/text_prefix.dart';

/// Ein Rad-Workout aus der KI-Antwort, fertig für „Eigene Workouts“.
final class ImportedBikeWorkout {
  const ImportedBikeWorkout({required this.workout, this.reason = '', this.fromSeasonPlan = false});

  /// Kennung `ki-<titel>`; beim Übernehmen ersetzt es ein gleichnamiges Workout.
  final CustomWorkout workout;

  /// Begründung der KI (optional).
  final String reason;

  /// Kommt aus einer Änderung im Saisonplan (eigene `schritte`), nicht aus `rad_workouts`.
  final bool fromSeasonPlan;

  String get id => workout.id;
  String get title => workout.title;
}

abstract final class BikeWorkoutImport {
  /// Höchstens so viele Workouts je Antwort.
  static const maxWorkouts = 12;

  /// Workouts aus `rad_workouts` (auch `bike_workouts`, `zwift_workouts`, siehe `ImportJson.aliases`); Unlesbares fällt mit
  /// Hinweis in [corrections] weg.
  static List<ImportedBikeWorkout> read(JsonValue json, {required List<String> corrections}) {
    final list = json['rad_workouts'];
    if (list == null) return [];
    final entries = list['liste']?.arrayValue ?? list.arrayValue ?? const <JsonValue>[];
    final result = <ImportedBikeWorkout>[];
    for (final entry in entries) {
      final title = textPrefix(
        (entry['titel']?.stringValue ?? entry['name']?.stringValue ?? entry['title']?.stringValue ?? '').trim(),
        40,
      );
      final raw = entry['schritte']?.raw ?? entry['steps']?.raw;
      final blocks = raw is List ? [for (final item in raw) BikeBlock.fromJson(item)] : const <BikeBlock?>[];
      final label = title.isEmpty ? tr('ohne Titel') : tr('„{0}“', [title]);
      if (title.isEmpty || blocks.isEmpty || blocks.contains(null)) {
        corrections.add(
          tr(
            'Rad-Workout {0} ignoriert: Titel und „schritte“ (art, min, ftp, ftp_bis; Wiederholung n + schritte) '
            'nötig.',
            [label],
          ),
        );
        continue;
      }
      if (problem(blocks.cast<BikeBlock>()) case final message?) {
        corrections.add(tr('Rad-Workout {0} ignoriert: {1}', [label, message]));
        continue;
      }
      if (result.any((item) => item.title.toLowerCase() == title.toLowerCase())) continue;
      if (result.length == maxWorkouts) {
        corrections.add(tr('Mehr als {0} Rad-Workouts: nur die ersten {1} übernommen.', [maxWorkouts, maxWorkouts]));
        break;
      }
      final reason = (entry['begruendung']?.stringValue ?? entry['reason']?.stringValue ?? '').trim();
      result.add(
        ImportedBikeWorkout(workout: workout(title, blocks.cast<BikeBlock>()), reason: textPrefix(reason, 300)),
      );
    }
    return result;
  }

  /// Grenzen wie bei eigenen Workouts: 1–30 Wiederholungen, Abschnitte 30 s bis 2 h, 30–200 % FTP, höchstens 5 h.
  static String? problem(List<BikeBlock> blocks) {
    var total = 0;
    for (final block in blocks) {
      final steps = switch (block) {
        BikeStep() => [block],
        BikeRepeat(:final count, :final steps) => count < 1 || count > CustomBlock.maxRepeat ? null : steps,
      };
      if (steps == null || steps.isEmpty) {
        return tr('Wiederholungen 1–{0} mit mindestens einem Schritt.', [CustomBlock.maxRepeat]);
      }
      for (final step in steps) {
        if (step.seconds < 30 || step.seconds > 7200) return tr('Abschnitte 30 s bis 120 min.');
        if (step.low < 0.3 || step.high > 2) return tr('Leistung 30–200 % FTP.');
      }
      total += block.seconds;
    }
    if (total > 5 * 3600) return tr('Höchstens 5 Stunden.');
    return null;
  }

  /// Kennung aus dem Titel: dasselbe Workout aus einer späteren Antwort ersetzt das frühere.
  static String idFor(String title) {
    final slug = title
        .toLowerCase()
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss')
        .replaceAll('×', 'x')
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'ki-${slug.isEmpty ? 'workout' : slug}';
  }

  /// Rad-Schritte (Anteile der FTP) als eigenes Workout in % FTP. Aufwärmen und Ausklang mit Bereich werden Rampen
  /// (Ausklang fallend), andere Abschnitte mit Bereich fahren die Mitte.
  static CustomWorkout workout(String title, List<BikeBlock> blocks) => CustomWorkout(
    id: idFor(title),
    title: title,
    blocks: [
      for (final block in blocks)
        switch (block) {
          BikeStep() => CustomBlock.single(_step(block)),
          BikeRepeat(:final count, :final steps) => CustomBlock(
            repeat: count,
            steps: [for (final s in steps) _step(s)],
          ),
        },
    ],
  );

  static CustomStep _step(BikeStep step) {
    int percent(double fraction) => (fraction * 100).round().clamp(30, 200);
    final ramp = step.high != step.low && (step.kind == BikeStepKind.warmup || step.kind == BikeStepKind.cooldown);
    final falling = step.kind == BikeStepKind.cooldown;
    return CustomStep(
      kind: step.kind.workoutKind,
      seconds: step.seconds.clamp(CustomStep.minSeconds, CustomStep.maxSeconds),
      value: ramp ? percent(falling ? step.high : step.low) : percent(step.mean),
      endValue: ramp ? percent(falling ? step.low : step.high) : null,
      cadence: step.cadence,
    );
  }

  /// Für die Auswahl: Dauer und Belastungen in % FTP („60 min · 3×12 min @ 90 % FTP“).
  static String summary(CustomWorkout workout) {
    String step(CustomStep step) {
      final time = step.seconds % 60 == 0 ? '${step.seconds ~/ 60} min' : '${step.seconds} s';
      return '$time @ ${step.value}${step.endValue == null ? '' : '–${step.endValue}'} % FTP';
    }

    final hard = [
      for (final block in workout.blocks)
        if (block.steps.any((item) => item.kind == WorkoutStepKind.interval))
          [
            if (block.repeat > 1) '${block.repeat}×',
            block.steps.where((item) => item.kind == WorkoutStepKind.interval).map(step).join(', '),
          ].join(),
    ];
    return ['${(workout.totalSeconds / 60).round()} min', ...hard.take(3)].join(' · ');
  }
}
