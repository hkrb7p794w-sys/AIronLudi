/// Workouts als `.erg` (Watt über der Zeit) und `.mrc` (Prozent der FTP) für AIronQuads (Auftrag vom 23.12.2026): das
/// Format von TrainerRoad, Golden Cheetah und vielen Workout-Seiten. Zeilen „Minute Wert“; zwei aufeinanderfolgende
/// Punkte bilden einen Abschnitt, verschiedene Werte eine Rampe, zwei Punkte zur selben Zeit einen Sprung.
library;

import 'dart:convert';

import '../fit/fit_decoder.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'custom_workout.dart';
import 'fit_workout_reader.dart';
import 'zwo_reader.dart';

/// Workout-Dateien, die AIronQuads liest.
abstract final class WorkoutFile {
  static String get endings => tr('.zwo, .erg, .mrc oder .fit');

  static bool matches(String fileName) =>
      ZwoReader.isZwo(fileName) || ErgReader.isErg(fileName) || FitWorkoutReader.isFit(fileName);

  /// Liest den Inhalt einer Datei; FIT ist binär, alles andere Text. [maxHeartRate] ordnet Pulsbereiche in bpm ein.
  static ZwoImport read(
    List<int> bytes, {
    required String fileName,
    required String id,
    required String fallbackTitle,
    int? maxHeartRate,
  }) => FitWorkoutReader.isFit(fileName) || FitDecoder.looksLikeFit(bytes)
      ? FitWorkoutReader.parse(bytes, id: id, fallbackTitle: fallbackTitle, maxHeartRate: maxHeartRate)
      : parse(utf8.decode(bytes, allowMalformed: true), fileName: fileName, id: id, fallbackTitle: fallbackTitle);

  /// Liest [text] nach der Endung von [fileName].
  static ZwoImport parse(String text, {required String fileName, required String id, required String fallbackTitle}) =>
      ErgReader.isErg(fileName) || text.toUpperCase().contains('[COURSE DATA]')
      ? ErgReader.parse(text, id: id, fallbackTitle: fallbackTitle)
      : ZwoReader.parse(text, id: id, fallbackTitle: fallbackTitle);
}

typedef _Point = ({double minute, double value});

abstract final class ErgReader {
  static bool isErg(String fileName) {
    final name = fileName.toLowerCase();
    return name.endsWith('.erg') || name.endsWith('.mrc');
  }

  /// So viele Abschnitte darf eine Datei höchstens ergeben.
  static const maxSteps = 500;

  static ZwoImport parse(String text, {required String id, required String fallbackTitle}) {
    final header = _section(text, 'COURSE HEADER');
    final data = _section(text, 'COURSE DATA');
    if (header == null || data == null) throw ZwoFormatException(tr('Keine Workout-Datei im Format .erg oder .mrc'));
    final units = RegExp(
      r'^\s*MINUTES\s+(\w+)\s*$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(header)?.group(1)?.toUpperCase();
    final percent = units != null && units.startsWith('PERCENT');
    if (!percent && units != 'WATTS') {
      throw ZwoFormatException(tr('Die Datei gibt weder Watt noch Prozent der FTP vor'));
    }
    final ftp = double.tryParse(_field(header, 'FTP') ?? '');
    final scale = percent ? 1.0 : (ftp != null && ftp > 0 ? 100 / ftp : null);

    var skipped = 0;
    final points = <_Point>[];
    for (final line in data.split(RegExp(r'[\r\n]+'))) {
      if (line.trim().isEmpty) continue;
      final parts = line.trim().replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}').split(RegExp(r'\s+'));
      final minute = double.tryParse(parts.first);
      final value = parts.length < 2 ? null : double.tryParse(parts[1]);
      if (minute == null ||
          value == null ||
          !minute.isFinite ||
          !value.isFinite ||
          minute < 0 ||
          value < 0 ||
          (points.isNotEmpty && minute < points.last.minute)) {
        skipped++;
        continue;
      }
      points.add((minute: minute, value: value));
    }

    final target = scale == null ? CustomTarget.watts : CustomTarget.ftpPercent;
    final range = target.range;
    final peak = points.fold(0.0, (peak, point) => point.value > peak ? point.value : peak);
    var capped = false;
    var shortened = false;
    int convert(double value) {
      final converted = (value * (scale ?? 1)).round();
      if (converted < range.min || converted > range.max) capped = true;
      return converted.clamp(range.min, range.max);
    }

    final steps = <CustomStep>[];
    for (var index = 1; index < points.length; index++) {
      final (from, to) = (points[index - 1], points[index]);
      final seconds = ((to.minute - from.minute) * 60).round();
      if (seconds <= 0) continue;
      final (start, end) = (convert(from.value), convert(to.value));
      // Gleich weiter wie davor: ein Abschnitt.
      if (steps.lastOrNull case final last?
          when !last.isRamp && start == end && last.value == start && last.seconds + seconds <= CustomStep.maxSeconds) {
        steps.last = last.copyWith(seconds: last.seconds + seconds);
        continue;
      }
      final share = scale == null ? (start + end) / 2 / peak * 100 : (start + end) / 2;
      steps.add(
        CustomStep(
          kind: share < ZwoReader.recoveryBelow ? WorkoutStepKind.recovery : WorkoutStepKind.interval,
          seconds: seconds.clamp(1, CustomStep.maxSeconds),
          target: target,
          value: start,
          endValue: start == end ? null : end,
        ),
      );
    }
    if (steps.isEmpty) throw ZwoFormatException(tr('Die Datei enthält keine Abschnitte, die AIronQuads fahren kann'));
    if (steps.length > maxSteps) throw ZwoFormatException(tr('Die Datei hat zu viele Abschnitte'));
    for (final (index, step) in steps.indexed) {
      if (step.seconds >= CustomStep.minSeconds) continue;
      shortened = true;
      steps[index] = step.copyWith(seconds: CustomStep.minSeconds);
    }
    // Anfang bergauf bzw. locker ist Aufwärmen, das Ende bergab bzw. locker Ausklang.
    if (steps.length > 1) {
      final (first, last) = (steps.first, steps.last);
      if (first.kind == WorkoutStepKind.recovery || (first.endValue ?? first.value) > first.value) {
        steps.first = first.copyWith(kind: WorkoutStepKind.warmup);
      }
      if (last.kind == WorkoutStepKind.recovery || (last.endValue ?? last.value) < last.value) {
        steps.last = last.copyWith(kind: WorkoutStepKind.cooldown);
      }
    }

    final title = (_field(header, 'DESCRIPTION') ?? '').trim();
    return (
      workout: CustomWorkout(id: id, title: title.isEmpty ? fallbackTitle : title, blocks: _blocks(steps)),
      skipped: skipped,
      notes: [
        if (target == CustomTarget.watts) tr('Die Datei nennt keine FTP, die Ziele sind feste Watt'),
        if (capped)
          tr(
            'Leistung nur von {0} bis {1} {2}, Werte '
            'darüber und darunter angepasst',
            [range.min, range.max, target == CustomTarget.watts ? 'W' : '% FTP'],
          ),
        if (shortened) tr('Abschnitte unter {0} s dauern {1} s', [CustomStep.minSeconds, CustomStep.minSeconds]),
      ],
    );
  }

  /// Gleiche Folgen von zwei bis vier Abschnitten hintereinander werden zu Wiederholungen, damit sich das Workout gut
  /// bearbeiten lässt.
  static List<CustomBlock> _blocks(List<CustomStep> steps) {
    final blocks = <CustomBlock>[];
    var index = 0;
    while (index < steps.length) {
      var size = 1;
      var repeat = 1;
      for (var length = 2; length <= 4 && repeat == 1; length++) {
        var count = 1;
        while (count < CustomBlock.maxRepeat && _same(steps, index, index + count * length, length)) {
          count++;
        }
        if (count > 1) (size, repeat) = (length, count);
      }
      blocks.add(CustomBlock(repeat: repeat, steps: steps.sublist(index, index + size)));
      index += size * repeat;
    }
    return blocks;
  }

  static bool _same(List<CustomStep> steps, int a, int b, int length) {
    if (b + length > steps.length) return false;
    for (var offset = 0; offset < length; offset++) {
      if (steps[a + offset] != steps[b + offset]) return false;
    }
    return true;
  }

  static String? _section(String text, String name) =>
      RegExp('\\[$name\\]([\\s\\S]*?)(?:\\[END $name\\]|\$)', caseSensitive: false).firstMatch(text)?.group(1);

  static String? _field(String header, String name) => RegExp(
    '^[ \\t]*$name[ \\t]*=[ \\t]*(.*?)[ \\t]*\$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(header.replaceAll('\r', '\n'))?.group(1);
}
