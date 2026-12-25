import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../services/providers.dart';
import 'indoor_providers.dart';

/// Gewählte Workout-Datei: Name und Inhalt.
typedef PickedWorkoutFile = ({String name, Uint8List bytes});

/// Kennung für ein neues eigenes Workout.
String newCustomWorkoutId() => 'w${DateTime.now().microsecondsSinceEpoch}';

/// Dateiauswahl des Systems (jede Datei zulassen, weil die Systeme die Endungen nicht kennen).
Future<PickedWorkoutFile?> pickWorkoutFile() async {
  final files = await FilePicker.pickFiles();
  final file = files.firstOrNull;
  final path = file?.path;
  if (file == null || path == null) return null;
  return (name: file.name, bytes: await readWorkoutFile(path));
}

/// Liest eine Workout-Datei; zu große Dateien sind keine Workouts.
Future<Uint8List> readWorkoutFile(String path) async {
  final file = File(path);
  if (await file.length() > ZwoReader.maxBytes) throw ZwoFormatException(tr('Die Datei ist zu groß'));
  return file.readAsBytes();
}

/// Workout-Datei ([WorkoutFile.endings]) lesen und unter „Eigene Workouts“ speichern. Gibt das Workout und den Hinweis für die Person zurück
/// (was übernommen wurde und was anders ist als in der Datei).
Future<(CustomWorkout, String)> importWorkoutFile(WidgetRef ref, PickedWorkoutFile file) async {
  final result = WorkoutFile.read(
    file.bytes,
    fileName: file.name,
    id: newCustomWorkoutId(),
    fallbackTitle: p.basenameWithoutExtension(file.name),
    maxHeartRate: ref.read(maxHeartRateProvider).value?.value,
  );
  await ref.read(customWorkoutsProvider.notifier).save(result.workout);
  final details = [
    if (result.skipped == 1) tr('1 unbekannter Abschnitt übersprungen'),
    if (result.skipped > 1) tr('{0} unbekannte Abschnitte übersprungen', [result.skipped]),
    ...result.notes,
  ];
  final message = tr('„{0}“ unter „Eigene Workouts“ gespeichert', [result.workout.title]);
  return (result.workout, details.isEmpty ? message : '$message. ${details.join('. ')}.');
}

/// Was ist passiert, was kann ich tun – für eine Datei, die sich nicht als Workout laden ließ.
String workoutImportError(Object error) => switch (error) {
  ZwoFormatException(:final message) => tr('{0}. Wähle ein Rad-Workout als {1}.', [message, WorkoutFile.endings]),
  _ => tr('Die Datei ließ sich nicht lesen. Wähle ein Rad-Workout als {0}.', [WorkoutFile.endings]),
};
