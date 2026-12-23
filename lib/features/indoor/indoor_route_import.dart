import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'indoor_screen.dart';
import 'indoor_shared_routes.dart';
import 'workout_import.dart';

/// Nach dem Speichern: Hat die Datei keine Höhen, gleich aus dem Geländemodell holen, sonst wäre die Strecke flach.
/// Gibt die Strecke und den Hinweis für die Person zurück. [onHeights] meldet, dass die Höhen geladen werden.
Future<(SavedIndoorRoute, String)> completeRouteImport(
  WidgetRef ref,
  SavedIndoorRoute saved, {
  VoidCallback? onHeights,
}) async {
  ref.invalidate(indoorRoutesProvider);
  if (saved.heights != RouteHeights.none) {
    unawaited(shareOwnRoutes(ref));
    return (saved, '„${saved.title}“ gespeichert');
  }
  onHeights?.call();
  try {
    final filled = await ref
        .read(indoorRouteStoreProvider)
        .fillHeights(saved, ref.read(routingBackendProvider).elevations);
    ref.invalidate(indoorRoutesProvider);
    unawaited(shareOwnRoutes(ref));
    return (filled, '„${filled.title}“ gespeichert, Höhen aus dem Geländemodell');
  } on Object {
    unawaited(shareOwnRoutes(ref));
    return (saved, '„${saved.title}“ gespeichert, aber ohne Höhen. Öffne die Strecke, um sie später zu laden.');
  }
}

/// Was ist passiert, was kann ich tun – für eine Datei, die sich nicht laden ließ.
String routeImportError(Object error) => switch (error) {
  GpxFormatException(:final message) => '$message. Wähle eine GPX-Datei oder ein ZIP mit einer GPX-Datei.',
  IndoorRouteDownloadException(:final message) =>
    '$message Prüfe die Verbindung oder lade die Datei auf der Seite des Veranstalters.',
  _ => 'Die Datei ließ sich nicht lesen. Wähle eine GPX-Datei oder ein ZIP mit einer GPX-Datei.',
};

/// Dateien von außen („Öffnen in“ bzw. Tippen auf die Datei, „Teilen › AIronLudi“) als Strecken speichern (Textdateien
/// mit einem Trainingsplan gehen an [onPlanText]): mit dem
/// Namen des Rennens, dessen Seite zuletzt geöffnet wurde, und Höhen aus dem Geländemodell, wo sie fehlen. Zwift-
/// Workouts (`.zwo`, `.erg`, `.mrc`) kommen unter „Eigene Workouts“. [notify] bekommt je Datei den Hinweis bzw. den Fehler. Gibt die
/// zuletzt gespeicherte Strecke zurück; die Kopien im Temp-Ordner werden danach gelöscht.
Future<SavedIndoorRoute?> importIncomingRouteFiles(
  WidgetRef ref, {
  required void Function(String message) notify,
  void Function(String text, String name)? onPlanText,
}) async {
  final files = await ref.read(incomingFilesProvider).take();
  SavedIndoorRoute? last;
  for (final file in files) {
    // Trainingsplan der KI (Textdatei, Markdown, JSON, geteilter Text): an den KI-Import.
    if (onPlanText != null && PlanFile.isPlanFile(file.name)) {
      try {
        final source = File(file.path);
        if (await source.length() > PlanFile.maxBytes) {
          notify('„${file.name}“ ist zu groß für einen Trainingsplan.');
        } else {
          onPlanText(PlanFile.decode(await source.readAsBytes()), file.name);
        }
      } on Object {
        notify(
          '„${file.name}“ ließ sich nicht lesen. Teile die Datei erneut oder füge den Text unter KI › Antwort übernehmen ein.',
        );
      } finally {
        await _delete(file.path);
      }
      continue;
    }
    if (WorkoutFile.matches(file.name)) {
      try {
        final (_, message) = await importWorkoutFile(ref, (name: file.name, bytes: await readWorkoutFile(file.path)));
        notify(message);
      } on Object catch (error) {
        notify('„${file.name}“ nicht geladen. ${workoutImportError(error)}');
      } finally {
        await _delete(file.path);
      }
      continue;
    }
    try {
      final bytes = await _read(file.path);
      final course = ref.read(pendingRaceCourseProvider);
      final saved = await ref.read(indoorRouteStoreProvider).import(bytes, fileName: file.name, courseId: course?.id);
      ref.read(pendingRaceCourseProvider.notifier).set(null);
      final (complete, message) = await completeRouteImport(ref, saved);
      last = complete;
      notify(message);
    } on Object catch (error) {
      notify('„${file.name}“ nicht geladen. ${routeImportError(error)}');
    } finally {
      await _delete(file.path);
    }
  }
  return last;
}

Future<Uint8List> _read(String path) async {
  final file = File(path);
  if (await file.length() > IndoorRouteStore.maxBytes) throw const GpxFormatException('Die Datei ist zu groß');
  return file.readAsBytes();
}

/// Kopie löschen; liegt sie in einem eigenen Ordner unter `incoming` (so legen iOS und Android sie ab), den mit.
Future<void> _delete(String path) async {
  final file = File(path);
  final folder = file.parent;
  try {
    if (folder.parent.uri.pathSegments.where((segment) => segment.isNotEmpty).lastOrNull == 'incoming') {
      await folder.delete(recursive: true);
    } else if (file.existsSync()) {
      await file.delete();
    }
  } on FileSystemException {
    // Der Temp-Ordner wird vom System geleert.
  }
}

/// Vorschau einer neuen Strecke über AIronQuads öffnen. Während einer Fahrt bleibt es beim Hinweis.
void openImportedRoute(BuildContext context, WidgetRef ref, SavedIndoorRoute saved) {
  if (ref.read(indoorRideProvider.exists)) {
    final phase = ref.read(indoorRideProvider).phase;
    if (phase == RidePhase.riding || phase == RidePhase.paused) return;
  }
  unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => IndoorScreen(openRoute: saved))));
}
