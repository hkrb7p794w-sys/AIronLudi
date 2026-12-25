/// Workout-Bibliothek und Tagesvorschlag für AIronQuads (Auftrag vom 23.12.2026). Alle Ziele in % der FTP, die Workouts
/// passen also zu jeder FTP. Regeln entscheiden über den Vorschlag, keine KI.
library;

import 'dart:math' as math;

import '../coach/recovery_level.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import 'custom_workout.dart';

/// Wie anstrengend ein Workout ist.
enum WorkoutLevel {
  easy('Leicht'),
  medium('Mittel'),
  hard('Hart');

  const WorkoutLevel(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Ein Workout der Bibliothek mit Stufe und einem Satz, wofür es gut ist.
final class LibraryWorkout {
  const LibraryWorkout(this.workout, this.level, this._purpose);

  final CustomWorkout workout;
  final WorkoutLevel level;
  final String _purpose;
  String get purpose => tr(_purpose);

  int get minutes => (workout.totalSeconds / 60).round();
}

abstract final class WorkoutLibrary {
  static const _work = WorkoutStepKind.interval;
  static const _rest = WorkoutStepKind.recovery;

  static CustomStep _step(WorkoutStepKind kind, int seconds, int value, {int? to, int? rpm}) =>
      CustomStep(kind: kind, seconds: seconds, value: value, endValue: to, cadence: rpm);

  static CustomBlock _up(int minutes) =>
      CustomBlock.single(_step(WorkoutStepKind.warmup, minutes * 60, 45, to: minutes < 8 ? 65 : 75));
  static CustomBlock _down(int minutes) =>
      CustomBlock.single(_step(WorkoutStepKind.cooldown, minutes * 60, 60, to: 40));

  /// [repeat]-mal [on] Sekunden mit [watts] % und [off] Sekunden mit [rest] %.
  static CustomBlock _sets(int repeat, int on, int watts, int off, {int rest = 50, int? rpm}) => CustomBlock(
    repeat: repeat,
    steps: [
      _step(_work, on, watts, rpm: rpm),
      _step(_rest, off, rest),
    ],
  );
  static CustomBlock _hold(int minutes, int value, {int? rpm}) =>
      CustomBlock.single(_step(_work, minutes * 60, value, rpm: rpm));
  static CustomBlock _easy(int minutes, [int value = 55]) => CustomBlock.single(_step(_rest, minutes * 60, value));

  static LibraryWorkout _entry(String id, String title, WorkoutLevel level, String purpose, List<CustomBlock> blocks) =>
      LibraryWorkout(CustomWorkout(id: 'bib-$id', title: title, blocks: blocks), level, purpose);

  static final List<LibraryWorkout> all = _build();

  static List<LibraryWorkout> _build() {
    const easy = WorkoutLevel.easy;
    const medium = WorkoutLevel.medium;
    const hard = WorkoutLevel.hard;
    return [
      _entry('locker-30', 'Beine lockern 30 min', easy, 'Aktive Erholung', [
        CustomBlock.single(_step(WorkoutStepKind.warmup, 300, 40, to: 50)),
        _hold(20, 50, rpm: 90),
        _down(5),
      ]),
      _entry('locker-45', 'Erholungsfahrt 45 min', easy, 'Aktive Erholung', [
        CustomBlock.single(_step(WorkoutStepKind.warmup, 300, 40, to: 52)),
        _hold(35, 52, rpm: 88),
        _down(5),
      ]),
      _entry('trittfrequenz-40', 'Runder Tritt 40 min', easy, 'Schnell treten bei wenig Druck', [
        _up(6),
        CustomBlock(repeat: 7, steps: [_step(_work, 60, 62, rpm: 105), _step(_rest, 180, 58, rpm: 88)]),
        _down(6),
      ]),
      _entry('grundlage-45', 'Grundlage 45 min', easy, 'Ausdauer aufbauen', [_up(6), _hold(34, 66), _down(5)]),
      _entry('grundlage-75', 'Grundlage 75 min', easy, 'Ausdauer aufbauen', [
        _up(10),
        _hold(20, 65),
        _hold(20, 68),
        _hold(18, 65),
        _down(7),
      ]),
      _entry('grundlage-120', 'Grundlage 2 Stunden', easy, 'Lange Ausdauer', [
        _up(10),
        CustomBlock(repeat: 4, steps: [_step(_work, 1200, 65), _step(_work, 300, 70, rpm: 95)]),
        _down(10),
      ]),
      _entry('tempo-45', 'Tempo 2 × 12 min', medium, 'Zügig fahren, ohne zu überziehen', [
        _up(8),
        _sets(2, 720, 82, 240, rest: 55),
        _down(5),
      ]),
      _entry('tempo-90', 'Tempo 3 × 20 min', medium, 'Ausdauer unter Druck', [
        _up(10),
        _sets(3, 1200, 80, 300, rest: 58),
        _down(5),
      ]),
      _entry('kraft-55', 'Kraftausdauer 5 × 5 min', medium, 'Niedrige Trittfrequenz, viel Druck', [
        _up(10),
        _sets(5, 300, 82, 180, rest: 55, rpm: 60),
        _down(5),
      ]),
      _entry('sweetspot-30', 'Sweet Spot 2 × 7 min', medium, 'Viel Wirkung in kurzer Zeit', [
        _up(6),
        _sets(2, 420, 90, 180, rest: 55),
        _down(4),
      ]),
      _entry('sweetspot-60', 'Sweet Spot 3 × 12 min', medium, 'Schwelle anheben', [
        _up(8),
        _sets(3, 720, 90, 240, rest: 55),
        _down(5),
      ]),
      _entry('sweetspot-90', 'Sweet Spot 3 × 18 min', medium, 'Schwelle anheben, lange Blöcke', [
        _up(10),
        _sets(3, 1080, 88, 360, rest: 55),
        _down(8),
      ]),
      _entry('pyramide-50', 'Tempo-Pyramide', medium, 'Abwechslung zwischen 75 und 95 %', [
        _up(8),
        for (final value in [75, 85, 95, 85, 75]) ...[_hold(5, value), _easy(2)],
        _down(7),
      ]),
      _entry('hügel-60', 'Hügelland', medium, 'Wechselnde Belastung wie draußen', [
        _up(8),
        CustomBlock(repeat: 5, steps: [_step(_work, 180, 80, to: 95), _step(_work, 60, 105), _step(_rest, 300, 60)]),
        _down(7),
      ]),
      _entry('schwelle-45', 'Schwelle 3 × 7 min', hard, 'FTP steigern', [_up(10), _sets(3, 420, 100, 210), _down(5)]),
      _entry('schwelle-70', 'Schwelle 2 × 20 min', hard, 'FTP steigern, der Klassiker', [
        _up(12),
        _sets(2, 1200, 97, 480),
        _down(4),
      ]),
      _entry('ueber-unter-60', 'Über-Unter 3 × 9 min', hard, 'Um die Schwelle herum fahren', [
        _up(10),
        for (var set = 0; set < 3; set++) ...[
          CustomBlock(repeat: 3, steps: [_step(_work, 120, 94), _step(_work, 60, 107)]),
          _easy(5, 50),
        ],
        _down(8),
      ]),
      _entry('vo2-30', 'VO2max 8 × 1 min', hard, 'Kurz und hart', [_up(8), _sets(8, 60, 120, 60, rpm: 95), _down(6)]),
      _entry('vo2-50', 'VO2max 5 × 4 min', hard, 'Sauerstoffaufnahme steigern', [
        _up(10),
        _sets(5, 240, 110, 210),
        _down(5),
      ]),
      _entry('dreissig-45', '30/30 in drei Serien', hard, 'Viel Zeit bei hoher Leistung', [
        _up(10),
        for (var set = 0; set < 3; set++) ...[_sets(8, 30, 125, 30), if (set < 2) _easy(4, 50)],
        _down(5),
      ]),
      _entry('sprint-45', 'Sprints 8 × 15 s', hard, 'Antritt und Kraft', [
        _up(12),
        CustomBlock(repeat: 8, steps: [_step(_work, 15, 190, rpm: 110), _step(_rest, 165, 52)]),
        _down(9),
      ]),
      _entry('rennen-75', 'Rennhärte', hard, 'Tempo mit Attacken', [
        _up(10),
        CustomBlock(
          repeat: 4,
          steps: [_step(_work, 480, 85), _step(_work, 30, 140), _step(_work, 120, 88), _step(_rest, 210, 52)],
        ),
        _down(9),
      ]),
    ];
  }

  /// Auswahl nach Stufe, verfügbarer Zeit und Text (Name oder Zweck; Wörter in beliebiger Reihenfolge).
  static List<LibraryWorkout> filter({WorkoutLevel? level, int? maxMinutes, String query = ''}) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    return [
      for (final entry in all)
        if ((level == null || entry.level == level) &&
            (maxMinutes == null || entry.minutes <= maxMinutes) &&
            words.every(
              '${entry.workout.title} ${entry.workout.label} ${entry._purpose} ${entry.purpose}'.toLowerCase().contains,
            ))
          entry,
    ];
  }
}

/// Vorschlag des Tages.
typedef WorkoutSuggestion = ({LibraryWorkout entry, String reason});

abstract final class WorkoutAdvisor {
  /// Ohne eigene Angabe verfügbare Zeit in Minuten.
  static const defaultMinutes = 60;

  /// Vorschlag aus der Bibliothek: [level] ist die Tagesampel (`null` = unbekannt), [hardDaysAgo] wie viele Tage die
  /// letzte harte Einheit her ist (0 = heute; `null` = keine in letzter Zeit), [trainedToday] ob heute schon trainiert
  /// wurde, [sick] eine gemeldete Krankheit. Steht heute eine Rad-Einheit im Plan ([planned]), gibt es nur dann einen
  /// Vorschlag, wenn die Ampel dagegen spricht – sonst gilt der Plan. [dayIndex] wechselt zwischen gleich passenden
  /// Workouts. `null` = kein Vorschlag (krank oder Plan gilt).
  static WorkoutSuggestion? suggest({
    required RecoveryLevel? level,
    required int? hardDaysAgo,
    required int dayIndex,
    int minutes = defaultMinutes,
    bool trainedToday = false,
    bool planned = false,
    bool sick = false,
  }) {
    if (sick) return null;
    if (level == RecoveryLevel.pause) {
      return _pick(
        WorkoutLevel.easy,
        math.min(minutes, 45),
        dayIndex,
        'Erholung nötig: höchstens locker',
        recovery: true,
      );
    }
    if (planned && level != RecoveryLevel.locker) return null;
    if (level == RecoveryLevel.locker) {
      return _pick(WorkoutLevel.easy, minutes, dayIndex, 'Du bist eingeschränkt erholt: heute locker');
    }
    if (trainedToday) {
      return _pick(WorkoutLevel.easy, math.min(minutes, 45), dayIndex, 'Heute schon trainiert: nur locker');
    }
    if (hardDaysAgo != null && hardDaysAgo <= 1) {
      return _pick(WorkoutLevel.easy, minutes, dayIndex, 'Gestern war es hart: heute Grundlage');
    }
    if (level == null) {
      return _pick(WorkoutLevel.medium, minutes, dayIndex, 'Ohne Werte zur Erholung: mittlere Belastung');
    }
    if (hardDaysAgo == 2) {
      return _pick(WorkoutLevel.medium, minutes, dayIndex, 'Erholt, vorgestern war es hart: mittlere Belastung');
    }
    return _pick(WorkoutLevel.hard, minutes, dayIndex, 'Erholt und länger nichts Hartes: Zeit für Intervalle');
  }

  /// Unter den passenden Workouts die längsten (bis 15 min kürzer als das längste), täglich ein anderes.
  static WorkoutSuggestion? _pick(
    WorkoutLevel level,
    int minutes,
    int dayIndex,
    String reason, {
    bool recovery = false,
  }) {
    final fitting = [
      for (final entry in WorkoutLibrary.filter(level: level, maxMinutes: minutes))
        if (!recovery || entry.workout.averagePercent() <= 55) entry,
    ];
    if (fitting.isEmpty) return null;
    final longest = fitting.fold(0, (longest, entry) => math.max(longest, entry.minutes));
    final candidates = [
      for (final entry in fitting)
        if (entry.minutes >= longest - 15) entry,
    ];
    return (entry: candidates[dayIndex.abs() % candidates.length], reason: tr(reason));
  }
}
