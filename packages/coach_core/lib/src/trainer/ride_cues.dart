import '../fuel/fuel_plan.dart';
import '../garmin/garmin_workout.dart';
import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'power_hold.dart';
import 'route_climbs.dart';
import 'trainer_workout.dart';

/// Was die App während einer Fahrt in AIronQuads von sich gibt (Auftrag vom 14.12.2026, Punkt 3).
enum RideCueMode {
  off,

  /// Nur Töne: Countdown vor einem Wechsel, Signal beim Wechsel und am Ende.
  tones,

  /// Töne und gesprochene Ansagen.
  voice,
}

/// Art eines Tons.
enum CueTone {
  /// Die letzten drei Sekunden vor einem Wechsel.
  countdown,

  /// Neuer Abschnitt, fällige Verpflegung, Anstieg voraus.
  change,

  /// Einheit geschafft.
  done,
}

/// Eine Ansage: Ton, gesprochener Text oder beides.
final class RideCue {
  const RideCue({this.tone, this._speech});

  final CueTone? tone;
  final String? _speech;
  String? get speech => switch (_speech) {
    final speech? => tr(speech),
    null => null,
  };

  @override
  bool operator ==(Object other) => other is RideCue && other.tone == tone && other.speech == speech;

  @override
  int get hashCode => Object.hash(tone, speech);

  @override
  String toString() => 'RideCue($tone, $speech)';
}

/// Regeln für Ansagen und Töne. Gesprochen wird kurz und in ganzen Wörtern, die die Sprachausgabe sicher liest
/// („Watt“ statt „W“, „mal“ statt „×“).
abstract final class RideCues {
  /// So weit vor einem Anstieg kommt die Ansage.
  static const climbNotice = 500.0;

  /// Ab dieser Länge eines Abschnitts kommt „Noch eine Minute“.
  static const lastMinuteFrom = 180;

  /// Ansagen einer Einheit nach [elapsed] Sekunden (0 beim Start): neuer Abschnitt mit Ton und Ansage, „Noch eine
  /// Minute“ in langen Abschnitten, Countdown in den letzten drei Sekunden vor einem Wechsel, am Ende „geschafft“.
  /// [offset] sind die Watt, um die der Fahrer das ERG verschoben hat.
  static List<RideCue> workout(TrainerWorkout workout, int elapsed, {int offset = 0}) {
    if (elapsed == workout.totalSeconds && elapsed > 0) {
      return [RideCue(tone: CueTone.done, speech: tr('Einheit geschafft. Locker ausrollen.'))];
    }
    final position = workout.at(elapsed);
    if (position == null) return const [];
    final remaining = position.remainingInSegment;
    return [
      if (position.secondsIn == 0)
        RideCue(
          tone: CueTone.change,
          speech: segment(position.segment, offset: offset),
        ),
      if (remaining == 60 && position.segment.seconds >= lastMinuteFrom) RideCue(speech: tr('Noch eine Minute.')),
      if (remaining <= 3 && position.next != null) const RideCue(tone: CueTone.countdown),
    ];
  }

  /// „Belastung: 5 Minuten, 250 Watt, Trittfrequenz 95.“
  static String segment(TrainerSegment segment, {int offset = 0}) {
    final name = _name(segment);
    final start = _watts(segment.startWatts + offset);
    final end = _watts(segment.endWatts + offset);
    final heartRate = segment.heartRate;
    final target = heartRate != null
        ? tr('Puls {0} bis {1}', [heartRate.low, heartRate.high])
        : segment.isRamp
        ? tr('von {0} auf {1} Watt', [start, end])
        : tr('{0} Watt', [start]);
    final parts = [
      if (segment.seconds >= PowerHold.openSeconds) name else '$name: ${duration(segment.seconds)}',
      target,
      if (segment.cadence case final cadence?) tr('Trittfrequenz {0}', [cadence]),
    ];
    return '${parts.join(', ')}.';
  }

  static String kindName(WorkoutStepKind kind) => switch (kind) {
    WorkoutStepKind.warmup => tr('Aufwärmen'),
    WorkoutStepKind.interval => L10n.pick(german: 'Belastung', english: 'Effort'),
    WorkoutStepKind.recovery => tr('Erholung'),
    WorkoutStepKind.cooldown => tr('Ausklang'),
  };

  /// „1 Minute 30 Sekunden“, „5 Minuten“, „45 Sekunden“, „1 Stunde 10 Minuten“.
  static String duration(int seconds) {
    String unit(int value, String one, String many) => '$value ${value == 1 ? one : many}';
    final hours = seconds ~/ 3600;
    final minutes = seconds % 3600 ~/ 60;
    final rest = seconds % 60;
    return [
      if (hours > 0) unit(hours, tr('Stunde'), tr('Stunden')),
      if (minutes > 0) unit(minutes, tr('Minute'), tr('Minuten')),
      if (rest > 0 || seconds == 0) unit(rest, tr('Sekunde'), L10n.pick(german: 'Sekunden', english: 'seconds')),
    ].join(' ');
  }

  /// Fällige Verpflegung: „Verpflegung: 1 mal Gel klassisch und 200 Milliliter Wasser.“
  static RideCue fuel(FuelStep step) {
    final parts = [
      for (final portion in step.portions)
        portion.product.isDrink
            ? tr('{0} Milliliter {1}', [portion.milliliters.round(), spoken(portion.product.label)])
            : tr('{0} mal {1}', [GermanFormat.decimal(portion.servings), spoken(portion.product.label)]),
      if (step.water > 0) tr('{0} Milliliter Wasser', [step.water.round()]),
    ];
    final what = parts.isEmpty ? step.title : parts.join(tr(' und '));
    return RideCue(tone: CueTone.change, speech: tr('Verpflegung: {0}.', [what]));
  }

  /// Name zum Vorlesen: ohne Klammern („Gel klassisch (2:1)“ → „Gel klassisch“), „%“ ausgeschrieben.
  static String spoken(String name) => name
      .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
      .replaceAll(RegExp(r'\s*%'), L10n.pick(german: ' Prozent', english: ' per cent'))
      .trim();

  /// Anstieg voraus: einmal, wenn der Abstand unter [climbNotice] fällt. [before] ist der Stand eine Sekunde vorher.
  static RideCue? climb(ClimbAhead? before, ClimbAhead? now) {
    if (now == null || now.inside || now.ahead > climbNotice) return null;
    if (before != null && before.climb == now.climb && (before.inside || before.ahead <= climbNotice)) return null;
    final climb = now.climb;
    return RideCue(
      tone: CueTone.change,
      speech: tr('In {0}: Anstieg, {1} mit {2} Prozent.', [
        Units.spokenDistance(now.ahead, dative: true),
        Units.isImperial
            ? Units.spokenDistance(climb.length)
            : tr('{0} Kilometer', [GermanFormat.decimal(climb.length / 1000)]),
        GermanFormat.decimal(climb.averageGrade),
      ]),
    );
  }

  /// Stand auf Knopfdruck („Ansage wiederholen“): in einer Einheit der Abschnitt mit Restzeit, sonst Watt.
  static String summary({TrainerPosition? position, int offset = 0, int? watts, double? remainingMeters}) {
    if (position != null) {
      final name = _name(position.segment);
      final target = _watts(position.segment.wattsAt(position.secondsIn) + offset);
      // „Ohne Ende“ (24 Stunden) hat keine Restzeit.
      if (position.segment.seconds >= PowerHold.openSeconds) return tr('{0}, {1} Watt.', [name, target]);
      return tr('{0}, noch {1}, {2} Watt.', [name, duration(position.remainingInSegment), target]);
    }
    final parts = [
      if (remainingMeters != null)
        Units.isImperial
            ? tr('Noch {0}', [Units.spokenDistance(remainingMeters)])
            : tr('Noch {0} Kilometer', [GermanFormat.decimal(remainingMeters / 1000)]),
      if (watts != null) tr('{0} Watt', [watts]),
    ];
    return parts.isEmpty ? tr('Keine Werte.') : '${parts.join(', ')}.';
  }

  /// Was von [cue] mit [mode] bleibt: mit „Töne“ nur der Ton, ohne Ansagen nichts.
  static RideCue? allowed(RideCue cue, RideCueMode mode) => switch (mode) {
    RideCueMode.off => null,
    RideCueMode.tones => cue.tone == null ? null : RideCue(tone: cue.tone),
    RideCueMode.voice => cue,
  };

  /// Name eines Abschnitts: seine Bezeichnung zum Vorlesen, sonst die Art („Belastung“).
  static String _name(TrainerSegment segment) {
    final label = spoken(segment.label);
    return label.isEmpty ? kindName(segment.kind) : label;
  }

  static int _watts(int value) => value < 0 ? 0 : value;
}

/// Ansagen Sekunde für Sekunde; merkt sich, was schon gesagt ist (fällige Verpflegung, Anstieg voraus).
final class RideCueTracker {
  int? _fuel;
  ClimbAhead? _climb;

  /// Neue Fahrt.
  void reset() {
    _fuel = null;
    _climb = null;
  }

  /// Ansagen nach [elapsed] Sekunden: Abschnitte der Einheit, [fuel] einmal, sobald sie fällig wird, Anstieg einmal
  /// [RideCues.climbNotice] Meter vor dem Fuß.
  List<RideCue> second({
    TrainerWorkout? workout,
    required int elapsed,
    int offset = 0,
    ({int index, FuelStep step})? fuel,
    ClimbAhead? climb,
  }) {
    final cues = [if (workout != null) ...RideCues.workout(workout, elapsed, offset: offset)];
    if (fuel != null && fuel.index != _fuel) cues.add(RideCues.fuel(fuel.step));
    _fuel = fuel?.index;
    if (RideCues.climb(_climb, climb) case final cue?) cues.add(cue);
    _climb = climb;
    return cues;
  }
}
