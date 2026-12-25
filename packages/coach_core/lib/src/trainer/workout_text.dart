/// Workouts als Text schreiben (Auftrag vom 23.12.2026): eine Zeile je Abschnitt mit Dauer und Ziel, Wiederholungen mit
/// „3x“. Deterministisch, ohne KI; was sich nicht lesen lässt, wird mit der Zeile gemeldet und nicht geraten.
library;

import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'custom_workout.dart';
import 'fit_workout_reader.dart';
import 'zwo_reader.dart';

/// Eine Zeile, die sich nicht lesen ließ.
typedef WorkoutTextProblem = ({int line, String message});

final class WorkoutTextResult {
  const WorkoutTextResult({required this.title, required this.blocks, required this.problems});

  /// Erste Zeile ohne Zahlen; `null` ohne Namen.
  final String? title;
  final List<CustomBlock> blocks;
  final List<WorkoutTextProblem> problems;

  /// Vollständig gelesen und fahrbar.
  bool get isComplete => blocks.isNotEmpty && problems.isEmpty;

  CustomWorkout workout(String id) => CustomWorkout(id: id, title: title ?? tr('Mein Workout'), blocks: blocks);
}

final class _LineError implements Exception {
  const _LineError(this.message);

  final String message;
}

abstract final class WorkoutText {
  /// Beispiel für die Eingabe.
  static String get example => L10n.pick(
    german:
        'Schwelle 3 × 8\n'
        '10 min 50-75 %\n'
        '3x\n'
        '- 8 min 100 % 90 U/min\n'
        '- 4 min 55 %\n'
        '10 min Ausklang',
    english:
        'Threshold 3 × 8\n'
        '10 min 50-75 %\n'
        '3x\n'
        '- 8 min 100 % 90 rpm\n'
        '- 4 min 55 %\n'
        '10 min cool-down',
  );

  static const maxSteps = 500;

  static WorkoutTextResult parse(String text) {
    final lines = text.split(RegExp(r'\r\n?|\n'));
    final blocks = <CustomBlock>[];
    final problems = <WorkoutTextProblem>[];
    String? title;
    var started = false;
    // Offene Wiederholung („3x“ allein in einer Zeile): sammelt die folgenden Zeilen.
    ({int line, int count, bool? bulleted, List<CustomStep> steps})? open;

    void close() {
      final group = open;
      open = null;
      if (group == null) return;
      if (group.steps.isEmpty) {
        // Fehler in den Zeilen darunter sind schon gemeldet.
        if (!problems.any((problem) => problem.line > group.line)) {
          problems.add((line: group.line, message: tr('Nach „{0}x“ fehlen die Abschnitte', [group.count])));
        }
      } else {
        blocks.add(CustomBlock(repeat: group.count, steps: group.steps));
      }
    }

    for (final (index, raw) in lines.indexed) {
      final number = index + 1;
      if (raw.trim().isEmpty) {
        close();
        continue;
      }
      final bulleted = RegExp(r'^(\s+|\s*[-*•–]\s+)\S').hasMatch(raw);
      final line = _normalize(raw.trim().replaceFirst(RegExp(r'^[-*•–]\s+'), ''));
      if (!started && _isTitle(raw)) {
        title = raw.trim().replaceFirst(RegExp(r'^(name|titel|title)\s*:\s*', caseSensitive: false), '');
        started = true;
        continue;
      }
      started = true;
      try {
        if (open case final group?) {
          final inside = group.bulleted ?? bulleted;
          if (bulleted == inside && !_repeat.hasMatch(line)) {
            if (group.bulleted == null) {
              open = (line: group.line, count: group.count, bulleted: bulleted, steps: group.steps);
            }
            group.steps.addAll(_split(line).map(_step));
            continue;
          }
          close();
        }
        for (final part in _parts(line)) {
          final repeat = _repeat.firstMatch(part);
          if (repeat == null) {
            blocks.add(CustomBlock.single(_step(part)));
            continue;
          }
          final count = int.parse(repeat.group(1)!);
          if (count < 1 || count > CustomBlock.maxRepeat) {
            throw _LineError(tr('1 bis {0} Wiederholungen sind möglich', [CustomBlock.maxRepeat]));
          }
          var rest = repeat.group(2)!.trim();
          if (rest.startsWith('(') && rest.endsWith(')')) rest = rest.substring(1, rest.length - 1).trim();
          if (rest.isEmpty) {
            open = (line: number, count: count, bulleted: null, steps: []);
          } else {
            blocks.add(CustomBlock(repeat: count, steps: _split(rest).map(_step).toList()));
          }
        }
      } on _LineError catch (error) {
        problems.add((line: number, message: error.message));
      }
    }
    close();
    if (blocks.fold(0, (sum, block) => sum + block.repeat * block.steps.length) > maxSteps) {
      problems.add((line: lines.length, message: tr('Mehr als {0} Abschnitte', [maxSteps])));
    }
    return WorkoutTextResult(title: title, blocks: _withEnds(blocks), problems: problems);
  }

  static final _repeat = RegExp(r'^(\d{1,3})\s*(?:x|mal|times)(?![a-z])\s*(.*)$');

  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[–—−]'), '-')
      .replaceAll('×', 'x')
      .replaceAll('*', 'x')
      .replaceAll(RegExp('[’′´]'), "'")
      .replaceAll(RegExp('[“”„″]'), '"')
      .replaceAll(RegExp(r'u\s*/\s*min'), 'rpm')
      // „3x10“: Platz, damit die Wiederholung erkennbar ist.
      .replaceAllMapped(RegExp(r'(\d)x(\d)'), (match) => '${match[1]}x ${match[2]}')
      .replaceAllMapped(RegExp(r'(\d),(\d)'), (match) => '${match[1]}.${match[2]}');

  static bool _isTitle(String raw) {
    final text = raw.trim();
    if (RegExp(r'^(name|titel|title)\s*:\s*\S', caseSensitive: false).hasMatch(text)) return true;
    // Mit Dauer oder Wiederholung am Anfang ist es ein Abschnitt („Schwelle 3 × 8“ ist ein Name).
    final line = _normalize(text);
    if (_repeat.hasMatch(line) || RegExp(r'^[-*•–]\s').hasMatch(text)) return false;
    return _findDuration(line) == null && _kind(line) == null;
  }

  /// Zeile an „+“, „;“, „/“ und Kommas geteilt; eine Wiederholung ohne Klammern gilt bis zum Ende der Zeile.
  static List<String> _parts(String line) {
    final parts = <String>[];
    for (final part in _split(line)) {
      if (parts.lastOrNull case final last? when _repeat.hasMatch(last) && !last.contains('(')) {
        parts.last = '$last + $part';
      } else {
        parts.add(part);
      }
    }
    return parts;
  }

  static List<String> _split(String line) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < line.length; index++) {
      switch (line[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case '+' || ';' || '/' || ',' when depth == 0:
          parts.add(line.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(line.substring(start));
    return [
      for (final part in parts)
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  static CustomStep _step(String text) {
    if (_repeat.hasMatch(text)) throw _LineError(tr('Eine Wiederholung in einer Wiederholung geht nicht'));
    final duration = _findDuration(text);
    if (duration == null) throw _LineError(tr('Bei „{0}“ fehlt die Dauer, z. B. „10 min“', [text]));
    final (seconds, match) = duration;
    if (seconds < CustomStep.minSeconds || seconds > CustomStep.maxSeconds) {
      throw _LineError(tr('Ein Abschnitt dauert 10 Sekunden bis 4 Stunden'));
    }
    var rest = text.replaceRange(match.start, match.end, ' ');
    String? take(RegExp pattern, [int group = 0]) {
      final match = pattern.firstMatch(rest);
      if (match == null) return null;
      rest = rest.replaceRange(match.start, match.end, ' ');
      return match.group(group) ?? '';
    }

    int? cadence;
    if (RegExp(r'(\d+)(?:\s*-\s*(\d+))?\s*(?:rpm|upm)').firstMatch(rest) case final match?) {
      final low = int.parse(match.group(1)!);
      final high = int.parse(match.group(2) ?? match.group(1)!);
      cadence = ((low + high) / 2).round();
      if (cadence < 30 || cadence > 150) throw _LineError(tr('Trittfrequenz zwischen 30 und 150 U/min'));
      rest = rest.replaceRange(match.start, match.end, ' ');
    }

    final named = _kind(rest);
    CustomTarget? target;
    var from = 0;
    var to = 0;
    if (RegExp(r'(\d+)\s*(?:%|w(?:atts?)?)?\s*(?:(?:-|bis|to)\s*(\d+)\s*)?(%|w(?:atts?)?(?![a-z]))').firstMatch(rest)
        case final match?) {
      target = match.group(3) == '%' ? CustomTarget.ftpPercent : CustomTarget.watts;
      from = int.parse(match.group(1)!);
      to = int.parse(match.group(2) ?? match.group(1)!);
      rest = rest.replaceRange(match.start, match.end, ' ');
    } else if (take(RegExp(r'(?<![a-z])z(?:one)?\s*(\d)(?!\d)'), 1) case final zone?) {
      target = CustomTarget.heartRateZone;
      from = to = int.parse(zone);
    } else if (_words.entries.where((entry) => rest.contains(entry.key)).firstOrNull case final word?) {
      target = CustomTarget.ftpPercent;
      from = to = word.value;
      rest = rest.replaceFirst(word.key, ' ');
    }
    if (RegExp(r'\d').hasMatch(rest)) throw _LineError(tr('„{0}“ ließ sich nicht ganz lesen', [text]));

    if (target == null) {
      // Aufwärmen, Ausklang und Pause gehen ohne Ziel.
      (from, to) = switch (named) {
        WorkoutStepKind.warmup => (50, 75),
        WorkoutStepKind.cooldown => (65, 45),
        WorkoutStepKind.recovery => (55, 55),
        _ => throw _LineError(tr('Bei „{0}“ fehlt das Ziel, z. B. „90 %“, „200 W“ oder „Zone 2“', [text])),
      };
      target = CustomTarget.ftpPercent;
    }
    final range = target.range;
    if (from < range.min || to < range.min || from > range.max || to > range.max) {
      throw _LineError(switch (target) {
        CustomTarget.watts => tr('Watt zwischen {0} und {1}', [range.min, range.max]),
        CustomTarget.ftpPercent => tr('Leistung zwischen {0} und {1} % der FTP', [range.min, range.max]),
        CustomTarget.heartRateZone => tr('Pulszone 1 bis 5'),
      });
    }
    // Enge Spannen („88-93 %“) meinen die Mitte, weite eine Rampe.
    final ramp = named == WorkoutStepKind.warmup || named == WorkoutStepKind.cooldown || rest.contains('ramp');
    if (!ramp && (from - to).abs() <= (target == CustomTarget.watts ? 25 : 10)) {
      (from, to) = PowerSpan.steps(WorkoutStepKind.interval, from, to);
    }
    final easy = switch (target) {
      CustomTarget.ftpPercent => (from + to) / 2 < ZwoReader.recoveryBelow,
      CustomTarget.heartRateZone => from == 1,
      CustomTarget.watts => false,
    };
    return CustomStep(
      kind: named ?? (easy ? WorkoutStepKind.recovery : WorkoutStepKind.interval),
      seconds: seconds,
      target: target,
      value: from,
      endValue: from == to ? null : to,
      cadence: cadence,
    );
  }

  /// Übliche Wörter statt einer Zahl, in % der FTP.
  static const _words = {
    'sweet spot': 90,
    'sweetspot': 90,
    'vo2max': 115,
    'schwelle': 100,
    'threshold': 100,
    'tempo': 83,
    'grundlage': 65,
    'endurance': 65,
    'locker': 55,
    'easy': 55,
  };

  static WorkoutStepKind? _kind(String line) {
    if (RegExp('aufwärm|einfahr|einroll|warm').hasMatch(line)) return WorkoutStepKind.warmup;
    if (RegExp('ausklang|ausfahr|ausroll|cool').hasMatch(line)) return WorkoutStepKind.cooldown;
    if (RegExp('pause|erholung|recovery').hasMatch(line)) return WorkoutStepKind.recovery;
    if (L10n.isEnglish && RegExp(r'\brest\b').hasMatch(line)) return WorkoutStepKind.recovery;
    return null;
  }

  static final _durations = <(RegExp, int Function(RegExpMatch match))>[
    (
      RegExp(r'(\d{1,2}):(\d{2}):(\d{2})'),
      (match) => int.parse(match[1]!) * 3600 + int.parse(match[2]!) * 60 + int.parse(match[3]!),
    ),
    (
      RegExp(r'(\d{1,2}):(\d{2})\s*(?:h|std|hours?)(?![a-z])'),
      (match) => int.parse(match[1]!) * 3600 + int.parse(match[2]!) * 60,
    ),
    (
      RegExp(r'(\d{1,3}):(\d{2})(?:\s*min(?:uten|utes)?(?![a-z]))?'),
      (match) => int.parse(match[1]!) * 60 + int.parse(match[2]!),
    ),
    (
      RegExp(
        r'(\d+(?:\.\d+)?)\s*(?:h|std|stunden?|hours?|hrs?)(?![a-z])(?:\s*(\d{1,2})\s*(?:minuten|minutes?|min|m)?(?![a-z\d%-]))?',
      ),
      (match) => (double.parse(match[1]!) * 3600).round() + int.parse(match[2] ?? '0') * 60,
    ),
    (
      RegExp(
        r"(\d+(?:\.\d+)?)\s*(?:(?:minuten?|minutes|mins?|m)(?![a-z])|')"
        '(?:\\s*(\\d{1,2})\\s*(?:(?:sekunden?|seconds?|sek|secs?|s)(?![a-z])|"))?',
      ),
      (match) => (double.parse(match[1]!) * 60).round() + int.parse(match[2] ?? '0'),
    ),
    (RegExp('(\\d+)\\s*(?:(?:sekunden?|seconds?|sek|secs?|s)(?![a-z])|")'), (match) => int.parse(match[1]!)),
  ];

  static (int, RegExpMatch)? _findDuration(String line) {
    for (final (pattern, seconds) in _durations) {
      final match = pattern.firstMatch(line);
      if (match != null) return (seconds(match), match);
    }
    return null;
  }

  /// Lockerer oder steigender Anfang ist Aufwärmen, lockeres oder fallendes Ende Ausklang (wie bei `.erg`).
  static List<CustomBlock> _withEnds(List<CustomBlock> blocks) {
    if (blocks.length < 2) return blocks;
    final result = [...blocks];
    if (result.first case CustomBlock(repeat: 1, steps: [final step])
        when step.kind == WorkoutStepKind.recovery ||
            (step.kind == WorkoutStepKind.interval && step.isRamp && step.endValue! > step.value)) {
      result.first = CustomBlock.single(step.copyWith(kind: WorkoutStepKind.warmup));
    }
    if (result.last case CustomBlock(repeat: 1, steps: [final step])
        when step.kind == WorkoutStepKind.recovery ||
            (step.kind == WorkoutStepKind.interval && step.isRamp && step.endValue! < step.value)) {
      result.last = CustomBlock.single(step.copyWith(kind: WorkoutStepKind.cooldown));
    }
    return result;
  }
}
