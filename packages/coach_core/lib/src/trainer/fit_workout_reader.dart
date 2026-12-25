/// Workouts als `.fit` (Garmin Connect, TrainingPeaks, intervals.icu) für AIronQuads (Auftrag vom 23.12.2026). Eine
/// FIT-Datei beschreibt das Workout in den Nachrichten `workout` (26) und `workout_step` (27); Feldnummern laut
/// FIT-SDK-Profil 21.x.
library;

import '../fit/fit_decoder.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'custom_workout.dart';
import 'zwo_reader.dart';

abstract final class FitWorkoutReader {
  static bool isFit(String fileName) => fileName.toLowerCase().endsWith('.fit');

  /// Abschnitte bis zur Rundentaste haben keine Dauer; im ERG gelten so viele Sekunden.
  static const openSeconds = 300;

  /// Abschnitte nach Strecke werden mit diesem Tempo (m/s, 30 km/h) zu Zeit.
  static const metersPerSecond = 30 / 3.6;

  static const _maxSteps = 500;

  /// Mitte der Leistungszonen 1–7 in % der FTP.
  static const _powerZones = [50, 65, 83, 98, 113, 135, 150];

  static ZwoImport parse(List<int> bytes, {required String id, required String fallbackTitle, int? maxHeartRate}) {
    if (!FitDecoder.looksLikeFit(bytes)) throw ZwoFormatException(tr('Keine FIT-Datei'));
    String? title;
    int? sport;
    var activity = false;
    final rows = <Map<int, double>>[];
    try {
      FitDecoder.visit(bytes, (global, values, texts) {
        switch (global) {
          case 0:
            activity = activity || values[0] == 4;
          case 26:
            title = texts[8] ?? title;
            sport = values[4]?.toInt() ?? sport;
          case 27:
            rows.add(values);
        }
      });
    } on FitFailure {
      throw ZwoFormatException(tr('Die FIT-Datei ist beschädigt'));
    }
    if (rows.isEmpty) {
      throw ZwoFormatException(
        activity ? tr('Das ist eine aufgezeichnete Aktivität, kein Workout') : tr('Die FIT-Datei enthält kein Workout'),
      );
    }
    // 0 = allgemein, 2 = Rad.
    if (sport != null && sport != 0 && sport != 2) {
      throw ZwoFormatException(tr('Das ist kein Rad-Workout – AIronQuads fährt nur Rad-Workouts'));
    }

    final notes = <String>{};
    var skipped = 0;
    // Je Block die Nummer seines ersten Schritts: Wiederholungen verweisen darauf.
    final blocks = <({int first, CustomBlock block})>[];
    for (final (index, row) in rows.indexed) {
      if (row[1] == 6) {
        final from = (row[2] ?? 0).toInt();
        final count = (row[4] ?? 1).toInt();
        final start = blocks.indexWhere((entry) => entry.first >= from);
        if (start < 0 || count < 1) {
          skipped++;
          continue;
        }
        final inside = blocks.sublist(start);
        blocks.removeRange(start, blocks.length);
        if (inside.every((entry) => entry.block.repeat == 1)) {
          if (count > CustomBlock.maxRepeat) notes.add(tr('Höchstens {0} Wiederholungen', [CustomBlock.maxRepeat]));
          blocks.add((
            first: from,
            block: CustomBlock(
              repeat: count.clamp(1, CustomBlock.maxRepeat),
              steps: [for (final entry in inside) ...entry.block.steps],
            ),
          ));
        } else {
          // Wiederholung in der Wiederholung: die äußere ausgeschrieben.
          if (count * inside.length > _maxSteps) throw ZwoFormatException(tr('Die Datei hat zu viele Abschnitte'));
          for (var round = 0; round < count; round++) {
            blocks.addAll([for (final entry in inside) (first: from, block: entry.block)]);
          }
        }
        continue;
      }
      final step = _step(row, notes, maxHeartRate);
      if (step == null) {
        skipped++;
      } else {
        blocks.add((first: index, block: CustomBlock.single(step)));
      }
    }
    if (blocks.isEmpty) {
      throw ZwoFormatException(tr('Die Datei enthält keine Abschnitte, die AIronQuads fahren kann'));
    }
    if (blocks.fold(0, (sum, entry) => sum + entry.block.repeat * entry.block.steps.length) > _maxSteps) {
      throw ZwoFormatException(tr('Die Datei hat zu viele Abschnitte'));
    }
    final name = title?.trim() ?? '';
    return (
      workout: CustomWorkout(
        id: id,
        title: name.isEmpty ? fallbackTitle : name,
        blocks: [for (final entry in blocks) entry.block],
      ),
      skipped: skipped,
      notes: notes.toList(),
    );
  }

  static CustomStep? _step(Map<int, double> row, Set<String> notes, int? maxHeartRate) {
    final value = row[2];
    int seconds;
    switch (row[1]?.toInt()) {
      case 0 when value != null && value > 0:
        seconds = (value / 1000).round();
      case 1 when value != null && value > 0:
        seconds = (value / 100 / metersPerSecond).round();
        notes.add(tr('Abschnitte nach Strecke dauern so lange wie bei 30 km/h'));
      case 5:
        seconds = openSeconds;
        notes.add(tr('Abschnitte bis zur Rundentaste dauern {0} min', [openSeconds ~/ 60]));
      default:
        return null;
    }
    if (seconds < CustomStep.minSeconds) {
      notes.add(tr('Abschnitte unter {0} s dauern {1} s', [CustomStep.minSeconds, CustomStep.minSeconds]));
    }
    final kind = switch (row[7]?.toInt()) {
      1 || 4 => WorkoutStepKind.recovery,
      2 => WorkoutStepKind.warmup,
      3 => WorkoutStepKind.cooldown,
      _ => WorkoutStepKind.interval,
    };
    final (target, start, end) = _target(row, kind, notes, maxHeartRate);
    return CustomStep(
      kind: kind,
      seconds: seconds.clamp(CustomStep.minSeconds, CustomStep.maxSeconds),
      target: target,
      value: start,
      endValue: start == end ? null : end,
      cadence: _cadence(row),
    );
  }

  static (CustomTarget, int, int) _target(
    Map<int, double> row,
    WorkoutStepKind kind,
    Set<String> notes,
    int? maxHeartRate,
  ) {
    final zone = row[4]?.toInt() ?? 0;
    final low = row[5]?.toInt();
    final high = row[6]?.toInt();
    switch (row[3]?.toInt()) {
      // Leistung, auch gemittelt über 3, 10 oder 30 s bzw. die Runde.
      case 4 || 7 || 8 || 9 || 10:
        if (zone >= 1 && zone <= _powerZones.length) {
          return (CustomTarget.ftpPercent, _powerZones[zone - 1], _powerZones[zone - 1]);
        }
        final from = low ?? high;
        final to = high ?? low;
        // Beide Grenzen in derselben Einheit: bis 1000 % der FTP, darüber Watt plus 1000.
        if (from != null && to != null && to > 0 && (from > 1000) == (to > 1000)) {
          final target = from > 1000 ? CustomTarget.watts : CustomTarget.ftpPercent;
          final offset = from > 1000 ? 1000 : 0;
          final (start, end) = PowerSpan.steps(kind, from - offset, to - offset);
          final range = target.range;
          if (start < range.min || end < range.min || start > range.max || end > range.max) {
            notes.add(tr('Leistung an den Bereich von AIronQuads angepasst'));
          }
          return (target, start.clamp(range.min, range.max), end.clamp(range.min, range.max));
        }
      case 1 || 13:
        if (zone >= 1 && zone <= 5) return (CustomTarget.heartRateZone, zone, zone);
        if (low != null && high != null) {
          final middle = (low + high) / 2;
          final percent = low >= 100 ? (maxHeartRate == null ? null : (middle - 100) / maxHeartRate * 100) : middle;
          if (percent != null) {
            notes.add(tr('Pulsbereiche werden zur passenden Pulszone'));
            final zone = ((percent - 40) / 10).floor().clamp(1, 5);
            return (CustomTarget.heartRateZone, zone, zone);
          }
        }
    }
    notes.add(tr('Abschnitte ohne Vorgabe für Watt oder Puls bekommen eine passende Leistung'));
    final percent = switch (kind) {
      WorkoutStepKind.warmup => 60,
      WorkoutStepKind.interval => 75,
      WorkoutStepKind.recovery || WorkoutStepKind.cooldown => 50,
    };
    return (CustomTarget.ftpPercent, percent, percent);
  }

  /// Trittfrequenz als zweites oder einziges Ziel: Mitte des Bereichs.
  static int? _cadence(Map<int, double> row) {
    final (low, high) = row[19] == 3
        ? (row[21], row[22])
        : row[3] == 3
        ? (row[5], row[6])
        : (null, null);
    if (low == null || high == null || high <= 0) return null;
    return ((low + high) / 2).round().clamp(30, 150);
  }
}

/// Leistungsbereich „von–bis“ aus Dateien und Text: mal ist eine Rampe gemeint, mal eine Spanne, in der man bleibt.
abstract final class PowerSpan {
  /// Aufwärmen steigt, der Ausklang fällt; sonst gilt die Mitte.
  static (int, int) steps(WorkoutStepKind kind, int from, int to) {
    final (low, high) = from <= to ? (from, to) : (to, from);
    return switch (kind) {
      WorkoutStepKind.warmup => (low, high),
      WorkoutStepKind.cooldown => (high, low),
      _ => (((low + high) / 2).round(), ((low + high) / 2).round()),
    };
  }
}
