/// Zwift-Workouts (`.zwo`) als eigene Workouts für AIronQuads (Auftrag vom 14.12.2026, Punkt 2): Aufwärmen, Ausklang,
/// gleichbleibende Abschnitte, Rampen, Intervalle, freies Fahren und Vollgas. Ziele in Zwift sind Anteile der FTP;
/// sie werden zu Prozent der FTP, damit das Workout zu jeder FTP passt.
library;

import '../app/app_terms.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'custom_workout.dart';

/// Die Datei ist kein (Rad-)Workout aus Zwift.
final class ZwoFormatException implements Exception {
  const ZwoFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Gelesenes Workout und wie viele Elemente nicht übernommen wurden (unbekannte Abschnitte).
typedef ZwoImport = ({CustomWorkout workout, int skipped, List<String> notes});

abstract final class ZwoReader {
  /// Freies Fahren hat in Zwift kein Ziel; im ERG wird es locker mit diesem Anteil der FTP (Prozent).
  static const freeRidePercent = 50;

  /// Vollgas („MaxEffort“) hat kein Ziel; im ERG gilt dieser Anteil der FTP (Prozent).
  static const maxEffortPercent = 150;

  /// Unter diesem Anteil der FTP (Prozent) ist ein Abschnitt Erholung, sonst Intervall.
  static const recoveryBelow = 60;

  /// Liest den Text einer `.zwo`-Datei; [id] wird die Kennung, ohne Namen in der Datei gilt [fallbackTitle].
  static ZwoImport parse(String text, {required String id, required String fallbackTitle}) {
    final lower = text.toLowerCase();
    if (!lower.contains('<workout_file')) {
      throw ZwoFormatException(AppTerms.pick(tr('Keine Zwift-Workout-Datei'), tr('Keine .zwo-Datei')));
    }
    final sport = _leaf(text, 'sportType')?.toLowerCase();
    if (sport != null && sport != 'bike') {
      throw ZwoFormatException(tr('Das ist kein Rad-Workout – AIronQuads fährt nur Rad-Workouts'));
    }
    final body = RegExp(r'<workout(\s[^>]*)?>([\s\S]*?)</workout\s*>', caseSensitive: false).firstMatch(text);
    if (body == null) throw ZwoFormatException(tr('Die Datei enthält kein Workout'));

    final blocks = <CustomBlock>[];
    final notes = <String>[];
    var skipped = 0;
    var shortened = false;
    var freeRide = false;
    var maxEffort = false;
    var capped = false;
    final range = CustomTarget.ftpPercent.range;
    final element = RegExp(
      r'<([A-Za-z_][\w-]*)((?:\s+[\w:-]+\s*=\s*(?:"[^"]*"|'
      "'[^']*'"
      r'))*)\s*/?>',
    );
    for (final match in element.allMatches(body.group(2)!)) {
      final name = match.group(1)!.toLowerCase();
      final attributes = _attributes(match.group(2) ?? '');
      double? number(String key) {
        final value = double.tryParse(attributes[key.toLowerCase()] ?? '');
        if (value != null && key.contains('Power')) {
          final percent = (value * 100).round();
          if (percent < range.min || percent > range.max) capped = true;
        }
        return value;
      }

      int? seconds(String key) {
        final value = number(key);
        if (value == null || value <= 0) return null;
        final rounded = value.round();
        if (rounded < CustomStep.minSeconds) shortened = true;
        return rounded.clamp(CustomStep.minSeconds, CustomStep.maxSeconds);
      }

      int? cadence(String key) => number(key)?.round().clamp(30, 150);
      switch (name) {
        case 'warmup' || 'cooldown' || 'ramp' || 'steadystate':
          final duration = seconds('Duration');
          final low = number('PowerLow') ?? number('Power');
          final high = number('PowerHigh') ?? number('Power');
          if (duration == null || low == null || high == null) {
            skipped++;
            continue;
          }
          final start = _percent(low);
          final end = _percent(high);
          blocks.add(
            CustomBlock.single(
              CustomStep(
                kind: switch (name) {
                  'warmup' => WorkoutStepKind.warmup,
                  'cooldown' => WorkoutStepKind.cooldown,
                  _ => _kind((start + end) / 2),
                },
                seconds: duration,
                value: start,
                endValue: end == start ? null : end,
                cadence: cadence('Cadence'),
              ),
            ),
          );
        case 'intervalst':
          final on = seconds('OnDuration');
          final off = seconds('OffDuration');
          final onLow = number('OnPower') ?? number('PowerOnLow');
          final onHigh = number('OnPower') ?? number('PowerOnHigh') ?? onLow;
          final offLow = number('OffPower') ?? number('PowerOffLow');
          final offHigh = number('OffPower') ?? number('PowerOffHigh') ?? offLow;
          if (on == null || onLow == null || onHigh == null) {
            skipped++;
            continue;
          }
          final repeat = (number('Repeat') ?? 1).round();
          if (repeat > CustomBlock.maxRepeat) notes.add(tr('Höchstens {0} Wiederholungen', [CustomBlock.maxRepeat]));
          blocks.add(
            CustomBlock(
              repeat: repeat.clamp(1, CustomBlock.maxRepeat),
              steps: [
                _step(WorkoutStepKind.interval, on, onLow, onHigh, cadence('Cadence')),
                if (off != null && offLow != null && offHigh != null)
                  _step(WorkoutStepKind.recovery, off, offLow, offHigh, cadence('CadenceResting')),
              ],
            ),
          );
        case 'freeride':
          final duration = seconds('Duration');
          if (duration == null) {
            skipped++;
            continue;
          }
          freeRide = true;
          blocks.add(
            CustomBlock.single(
              CustomStep(
                kind: WorkoutStepKind.recovery,
                seconds: duration,
                value: freeRidePercent,
                cadence: cadence('Cadence'),
              ),
            ),
          );
        case 'maxeffort':
          final duration = seconds('Duration');
          if (duration == null) {
            skipped++;
            continue;
          }
          maxEffort = true;
          blocks.add(
            CustomBlock.single(CustomStep(kind: WorkoutStepKind.interval, seconds: duration, value: maxEffortPercent)),
          );
        case 'textevent' || 'textnotification':
          // Texte während der Einheit übernimmt AIronQuads nicht.
          break;
        default:
          skipped++;
      }
    }
    if (blocks.isEmpty) {
      throw ZwoFormatException(tr('Die Datei enthält keine Abschnitte, die AIronQuads fahren kann'));
    }
    if (freeRide) notes.add(tr('Freies Fahren wird zu {0} % FTP', [freeRidePercent]));
    if (maxEffort) notes.add(tr('Vollgas wird zu {0} % FTP', [maxEffortPercent]));
    if (capped) {
      notes.add(tr('Leistung nur von {0} bis {1} % FTP, Werte darüber und darunter angepasst', [range.min, range.max]));
    }
    if (shortened) notes.add(tr('Abschnitte unter {0} s dauern {1} s', [CustomStep.minSeconds, CustomStep.minSeconds]));
    final title = _unescape(_leaf(text.substring(0, body.start), 'name') ?? '').trim();
    return (
      workout: CustomWorkout(id: id, title: title.isEmpty ? fallbackTitle : title, blocks: blocks),
      skipped: skipped,
      notes: notes,
    );
  }

  static CustomStep _step(WorkoutStepKind kind, int seconds, double low, double high, int? cadence) {
    final start = _percent(low);
    final end = _percent(high);
    return CustomStep(
      kind: kind,
      seconds: seconds,
      value: start,
      endValue: end == start ? null : end,
      cadence: cadence,
    );
  }

  static WorkoutStepKind _kind(double percent) =>
      percent < recoveryBelow ? WorkoutStepKind.recovery : WorkoutStepKind.interval;

  /// Anteil der FTP (0,75) als Prozent im erlaubten Bereich.
  static int _percent(double share) {
    final range = CustomTarget.ftpPercent.range;
    return (share * 100).round().clamp(range.min, range.max);
  }

  static Map<String, String> _attributes(String text) => {
    for (final match in RegExp(
      r'([\w:-]+)\s*=\s*(?:"([^"]*)"|'
      "'([^']*)')",
    ).allMatches(text))
      match.group(1)!.toLowerCase(): _unescape(match.group(2) ?? match.group(3) ?? ''),
  };

  /// Inhalt des ersten Elements [tag] ohne Kinder (Groß- und Kleinschreibung egal).
  static String? _leaf(String text, String tag) =>
      RegExp('<$tag(?:\\s[^>]*)?>([^<]*)</$tag\\s*>', caseSensitive: false).firstMatch(text)?.group(1);

  static String _unescape(String text) => text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#(\d+);'), (match) => String.fromCharCode(int.parse(match.group(1)!)))
      .replaceAll('&amp;', '&');

  /// Größte Datei, die gelesen wird (Workouts sind wenige Kilobyte).
  static const maxBytes = 512 * 1024;

  /// Passt die Endung zu einem Zwift-Workout?
  static bool isZwo(String fileName) => fileName.toLowerCase().endsWith('.zwo');
}
