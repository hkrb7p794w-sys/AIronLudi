import 'dart:math' as math;

import '../endurance/endurance_plan.dart';
import '../endurance/training_load.dart';
import 'season_schedule.dart';

/// Geschätzte Dauer einer Schwimmeinheit aus den Schritten und der CSS. Tempo wie die Zonen des Ausdauerplans
/// ([EnduranceZones.swimSpeed]): Schritte mit Ziel (`lo`/`hi`) in der Mitte des Bands, lockeres Ein- und
/// Ausschwimmen in Zone 2 (CSS-Geschwindigkeit × 0,89), Technikübungen in Zone 1 (× 0,83), „steigernd“ in Zone 3
/// (× 0,945); Pausen wie angegeben, Erholung bis zur Taste („5–10 min locker“) mit 7,5 min.
abstract final class SwimEstimate {
  static const recoverySeconds = 450;

  static double _zonePace(int css, IntensityZone zone) {
    final (low, high) = EnduranceZones.swimSpeed[zone]!;
    return css / ((low + high) / 2);
  }

  /// Tempo eines Schritts in Sekunden je 100 m.
  static double pace(SwimStep step, {required int css}) {
    if ((step.lo, step.hi) case (final low?, final high?)) return css + (low + high) / 2;
    final note = (step.note ?? '').toLowerCase();
    if (note.contains('test')) return css - 3.0;
    if (note.contains('technik')) return _zonePace(css, IntensityZone.recovery);
    if (note.contains('steigernd')) return _zonePace(css, IntensityZone.tempo);
    return _zonePace(css, IntensityZone.endurance);
  }

  static double _seconds(SwimStep step, int css) => switch (step.t) {
    'rep' => (step.n ?? 1) * seconds(step.steps ?? const [], css: css),
    'rest' => (step.s ?? 0).toDouble(),
    'rec' => (step.s ?? recoverySeconds).toDouble(),
    _ => (step.m ?? 0) / 100 * pace(step, css: css),
  };

  static double seconds(List<SwimStep> steps, {required int css}) =>
      steps.fold(0.0, (sum, step) => sum + _seconds(step, css));

  static int minutes(List<SwimStep> steps, {required int css}) => (seconds(steps, css: css) / 60).round();

  /// Gesamtstrecke in Metern.
  static int meters(List<SwimStep> steps) => steps.fold(
    0,
    (sum, step) => sum + (step.t == 'rep' ? (step.n ?? 1) * meters(step.steps ?? const []) : (step.m ?? 0)),
  );
}

/// Ergebnis von [SwimBudget.fit].
final class SwimFit {
  const SwimFit({
    required this.steps,
    required this.minutesBefore,
    required this.minutesAfter,
    required this.budgetMinutes,
    this.changes = const [],
  });

  final List<SwimStep> steps;
  final int minutesBefore;
  final int minutesAfter;
  final int budgetMinutes;

  /// Was gekürzt wurde („Hauptteil 16×100 m → 10×100 m“); leer = unverändert.
  final List<String> changes;

  bool get changed => changes.isNotEmpty;
}

/// Zeitrahmen der Schwimmeinheiten im Saisonplan (Entscheidung vom 08.12.2026, `docs/decisions.md`).
///
/// Der Plan aus dem Altbestand legt Meter fest (1200–2700 m). Wie lange das dauert, hängt an der CSS: bei 2:10 /100 m
/// sind es bis zu 66 min reine Schwimmzeit – in Phasen, in denen Schwimmen weit hinten in der Priorität steht und am
/// selben Tag noch Zwift folgt. Die Regel begrenzt deshalb die Dauer je Phase und kürzt, falls nötig, zuerst den
/// Hauptteil, dann die Technikserie (Technik ist bei einer CSS um 2:10 der größte Hebel und bleibt am längsten).
/// Ein- und Ausschwimmen bleiben, Tests bleiben unverändert.
abstract final class SwimBudget {
  /// Minuten je Phase (Name wie im Saisonplan).
  static const phaseMinutes = {
    'Grundlage': 50,
    'Marathon-Aufbau': 45,
    'Marathon-Taper': 35,
    'Regeneration': 35,
    'Almere-Aufbau': 60,
    'Almere-Peak': 60,
    'Almere-Taper': 40,
  };

  /// Entlastungswochen: 80 % des Rahmens.
  static const deloadFactor = 0.8;

  /// Ohne bekannte Phase.
  static const defaultMinutes = 50;

  /// Rahmen der Woche in Minuten (auf 5 min gerundet).
  static int minutes(PlanWeek week) {
    final base = phaseMinutes[week.ph] ?? defaultMinutes;
    if (!week.f.toLowerCase().contains('entlastung')) return base;
    return (base * deloadFactor / 5).round() * 5;
  }

  static bool _hasTarget(SwimStep step) =>
      (step.lo != null && step.hi != null) || (step.steps ?? const []).any(_hasTarget);

  static bool isTest(List<SwimStep> steps) =>
      steps.any((step) => (step.note ?? '').contains('TEST') || isTest(step.steps ?? const []));

  static bool _isMain(SwimStep step) => (step.t == 'rep' || step.t == 'int') && _hasTarget(step);

  static bool _isDrill(SwimStep step) =>
      step.t == 'rep' &&
      !_hasTarget(step) &&
      (step.steps ?? const []).any((inner) => (inner.note ?? '').toLowerCase().contains('technik'));

  static int _unit(int originalMeters) => originalMeters >= 400 ? 100 : 50;

  static SwimStep _copy(SwimStep step, {int? m, int? n, List<SwimStep>? steps}) => SwimStep(
    t: step.t,
    m: m ?? step.m,
    s: step.s,
    n: n ?? step.n,
    note: step.note,
    lo: step.lo,
    hi: step.hi,
    eq: step.eq,
    steps: steps ?? step.steps,
  );

  static int _meters(SwimStep step) => SwimEstimate.meters([step]);

  /// Anteil des Originals, der noch übrig ist (Meter).
  static double _ratio(SwimStep original, SwimStep current) => _meters(current) / math.max(1, _meters(original));

  /// Die eine Teilstrecke eines Wiederholungsblocks (`null` bei mehreren oder keiner).
  static int? _single(SwimStep step) {
    final swims = [
      for (final (index, inner) in (step.steps ?? const <SwimStep>[]).indexed)
        if (inner.t == 'int' && inner.m != null) index,
    ];
    return swims.length == 1 ? swims.single : null;
  }

  /// Eine Stufe kürzer, aber nicht unter [floor] der Meter des Originals; `null`, wenn es nicht weiter geht.
  /// Strecken um 50 bzw. 100 m; Blöcke um eine Wiederholung oder – wenn das mehr Meter erhält – mit kürzerer
  /// Teilstrecke (3×400 m → 3×300 m statt 2×400 m). Technikserien ([count]) nur um Wiederholungen.
  static SwimStep? _shorter(SwimStep original, SwimStep current, {double floor = 0, int? count}) {
    final minimum = _meters(original) * floor - 1e-9;
    if (original.t != 'rep') {
      final unit = _unit(original.m ?? 0);
      final m = (current.m ?? 0) - unit;
      return m >= unit && m >= minimum ? _copy(current, m: m) : null;
    }
    final n = (current.n ?? 1) - 1;
    final fewer = n >= (count ?? 2) ? _copy(current, n: n) : null;
    SwimStep? shorterParts;
    final index = count == null ? _single(current) : null;
    if (index != null) {
      final inner = current.steps![index];
      final unit = _unit(original.steps![index].m ?? 0);
      final m = (inner.m ?? 0) - unit;
      if (m >= 100) {
        shorterParts = _copy(
          current,
          steps: [for (final (position, step) in current.steps!.indexed) position == index ? _copy(step, m: m) : step],
        );
      }
    }
    final candidates = [
      for (final candidate in [fewer, shorterParts])
        if (candidate != null && _meters(candidate) >= minimum) candidate,
    ];
    if (candidates.isEmpty) return null;
    // Bei Gleichstand eine Wiederholung weniger (die Teilstrecke bleibt wie geplant).
    return candidates.reduce((best, candidate) => _meters(candidate) > _meters(best) ? candidate : best);
  }

  /// Kürzt [steps] auf höchstens [budgetMinutes] bei der CSS [css], immer um eine Stufe ([_shorter]) und
  /// gleichmäßig über die Schritte verteilt: Hauptteil bis 75 %, Technikserie bis 6, Hauptteil bis 50 %,
  /// Technikserie bis 4. Gelingt es nicht ganz, bleibt die kürzeste Fassung.
  static SwimFit fit(List<SwimStep> steps, {required int css, required int budgetMinutes}) {
    final before = SwimEstimate.seconds(steps, css: css);
    bool fits(List<SwimStep> candidate) => SwimEstimate.minutes(candidate, css: css) <= budgetMinutes;
    SwimFit result(List<SwimStep> fitted) => SwimFit(
      steps: fitted,
      minutesBefore: (before / 60).round(),
      minutesAfter: SwimEstimate.minutes(fitted, css: css),
      budgetMinutes: budgetMinutes,
      changes: describe(steps, fitted),
    );
    if (steps.isEmpty || css <= 0 || fits(steps) || isTest(steps)) return result(steps);
    final hasMain = steps.any(_isMain);
    final main = [
      for (var index = 0; index < steps.length; index++)
        if (hasMain
            ? _isMain(steps[index])
            : (steps[index].t == 'int' || steps[index].t == 'rep') && !_isDrill(steps[index]))
          index,
    ];
    final drills = [
      for (var index = 0; index < steps.length; index++)
        if (_isDrill(steps[index])) index,
    ];
    final current = [...steps];
    final stages = <(List<int>, double, int?)>[(main, 0.75, null), (drills, 0, 6), (main, 0.5, null), (drills, 0, 4)];
    for (final (indices, floor, count) in stages) {
      while (true) {
        // Den Schritt mit dem größten Rest kürzen, damit die Kürzung gleichmäßig verteilt ist.
        (int, SwimStep)? next;
        var best = -1.0;
        for (final index in indices) {
          final shorter = _shorter(steps[index], current[index], floor: floor, count: count);
          final ratio = _ratio(steps[index], current[index]);
          if (shorter != null && ratio > best) (next, best) = ((index, shorter), ratio);
        }
        if (next == null) break;
        current[next.$1] = next.$2;
        if (fits(current)) return result(List.unmodifiable(current));
      }
    }
    return result(List.unmodifiable(current));
  }

  /// Unterschiede für die Anzeige („16×100 m → 10×100 m“, „400 m → 300 m (3×)“).
  static List<String> describe(List<SwimStep> before, List<SwimStep> after) {
    final counts = <String, int>{};
    for (var index = 0; index < before.length && index < after.length; index++) {
      final (old, now) = (before[index], after[index]);
      if (old == now) continue;
      final text = old.t == 'rep'
          ? '${old.n}×${SwimStepText.repeatSize(old)} → ${now.n}×${SwimStepText.repeatSize(now)}'
          : '${old.m} m → ${now.m} m';
      counts[text] = (counts[text] ?? 0) + 1;
    }
    return [for (final MapEntry(:key, :value) in counts.entries) value == 1 ? key : '$key ($value×)'];
  }
}
