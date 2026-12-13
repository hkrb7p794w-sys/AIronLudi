/// Glättung des Höhenprofils einer Strecke.
///
/// Port von Incyclist (`services/src/routes/base/utils/smoothing.ts`, MIT, © Incyclist; siehe
/// THIRD_PARTY_NOTICES.md). Vier Schritte in dieser Reihenfolge:
/// 1. Ausreißer entfernen (Median aus drei Punkten) – zuerst, sonst verschmiert der Mittelwert einen Ausreißer.
/// 2. Gleitender Mittelwert über eine Strecke in Metern (nicht über Punkte), damit eine Stufe unabhängig vom
///    Punktabstand gleich stark glättet; bei zwei Durchgängen ein Dreiecksfenster.
/// 3. Verzug ausgleichen: der zweite Durchgang verschiebt Steigungswechsel spürbar nach hinten (an echten Anstiegen
///    gemessen), deshalb wird bei zwei Durchgängen um 15 % des Fensters nach vorn gelesen.
/// 4. Steigung und Höhenmeter rechnet der Aufrufer aus den neuen Höhen (`IndoorRoute`).
///
/// Die Stufen sind wie bei Incyclist festgeschrieben: eine gespeicherte Stufe bedeutet immer dasselbe.
library;

import 'dart:math' as math;

/// Einstellung einer Glättungsstufe.
final class SmoothingProfile {
  const SmoothingProfile({required this.windowLength, required this.passes, required this.spikeThreshold});

  /// Länge des Mittelungsfensters in Metern.
  final double windowLength;

  /// Durchgänge des gleitenden Mittelwerts (2 = Dreiecksfenster).
  final int passes;

  /// Abweichung in Metern, ab der ein Punkt als Ausreißer gilt.
  final double spikeThreshold;
}

abstract final class RouteSmoothing {
  static const maxLevel = 5;

  /// Voreinstellung in AIronLudi (Incyclist: aus). GPX-Dateien der Veranstalter haben oft unruhige GPS-Höhen.
  static const defaultLevel = 3;

  static const _profiles = {
    1: SmoothingProfile(windowLength: 30, passes: 1, spikeThreshold: 5),
    2: SmoothingProfile(windowLength: 60, passes: 1, spikeThreshold: 4),
    3: SmoothingProfile(windowLength: 120, passes: 2, spikeThreshold: 3),
    4: SmoothingProfile(windowLength: 250, passes: 2, spikeThreshold: 3),
    5: SmoothingProfile(windowLength: 500, passes: 2, spikeThreshold: 2),
  };

  static const _off = SmoothingProfile(windowLength: 0, passes: 1, spikeThreshold: double.infinity);

  /// Anteil des Fensters, um den der zweite Durchgang Steigungswechsel verzögert (festgeschrieben wie die Stufen).
  static const lagShiftRatio = 0.15;

  /// Polster für Runden: so viel Strecke wird vor den Start und hinter das Ziel gehängt (großzügig, Incyclist).
  static const loopPadding = 800.0;

  /// Stufe 1–5; 0 und kleiner = aus, größer = 5.
  static SmoothingProfile profile(int level) {
    if (level < 1) return _off;
    return _profiles[math.min(level, maxLevel)]!;
  }

  /// Neue Höhen zu [distances] (Meter ab Start, aufsteigend); die Eingabe bleibt unverändert. Bei einer Runde sieht
  /// der Filter an beiden Enden die Fortsetzung der Runde statt eines harten Randes.
  static List<double> smooth(
    List<double> distances,
    List<double> elevations,
    SmoothingProfile profile, {
    bool isLoop = false,
  }) {
    final n = elevations.length;
    if (n == 0) return const [];
    if (!distances.every((value) => value.isFinite) || !elevations.every((value) => value.isFinite)) {
      return [...elevations];
    }
    if (isLoop && distances.last > 0) {
      final total = distances.last;
      final tail = [
        for (var i = 0; i < n; i++)
          if (total - distances[i] <= loopPadding) i,
      ];
      final head = [
        for (var i = 0; i < n; i++)
          if (distances[i] <= loopPadding) i,
      ];
      final paddedDistances = [
        for (final i in tail) distances[i] - total,
        ...distances,
        for (final i in head) distances[i] + total,
      ];
      final paddedElevations = [
        for (final i in tail) elevations[i],
        ...elevations,
        for (final i in head) elevations[i],
      ];
      final result = _smoothRun(paddedDistances, paddedElevations, profile);
      return result.sublist(tail.length, tail.length + n);
    }
    return _smoothRun(distances, elevations, profile);
  }

  static List<double> _smoothRun(List<double> distances, List<double> elevations, SmoothingProfile profile) {
    final n = elevations.length;
    final origin = distances.first;
    final d = [for (final value in distances) value - origin];
    var e = [...elevations];
    e = _despike(e, profile.spikeThreshold);
    final passes = profile.passes == 2 ? 2 : 1;
    for (var pass = 0; pass < passes; pass++) {
      e = _boxFilter(d, e, profile.windowLength);
    }
    final shift = passes == 2 ? profile.windowLength * lagShiftRatio : 0.0;
    if (n >= 2 && shift > 0 && d.last > 0) e = _lagShift(d, e, shift);
    return e;
  }

  static double _median3(double a, double b, double c) => math.max(math.min(a, b), math.min(math.max(a, b), c));

  /// Schritt 1: Ausreißer gegen den Median der Nachbarn tauschen (Rand bleibt).
  static List<double> _despike(List<double> e, double threshold) {
    if (e.length < 3 || !threshold.isFinite) return e;
    final result = [...e];
    for (var i = 1; i < e.length - 1; i++) {
      final median = _median3(e[i - 1], e[i], e[i + 1]);
      if ((e[i] - median).abs() > threshold) result[i] = median;
    }
    return result;
  }

  /// Schritt 2, ein Durchgang: Mittelwert über ±W/2 Meter, Höhe zwischen Punkten linear; Integral über
  /// Trapez-Präfixsummen (O(n)). Das Fenster schrumpft an den Enden symmetrisch, Anfang und Ende bleiben gleich.
  static List<double> _boxFilter(List<double> d, List<double> e, double windowLength) {
    final n = e.length;
    if (n < 3 || windowLength <= 0) return e;
    final total = d[n - 1];
    if (total <= 0) return e;
    final cumulative = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      cumulative[i] = cumulative[i - 1] + (e[i - 1] + e[i]) / 2 * (d[i] - d[i - 1]);
    }
    final cursors = [0, 0];
    double integral(double x, int which) {
      var j = cursors[which];
      while (j < n - 2 && d[j + 1] < x) {
        j += 1;
      }
      cursors[which] = j;
      if (x <= d[j]) return cumulative[j];
      if (x >= d[j + 1]) return cumulative[j + 1];
      final span = d[j + 1] - d[j];
      final t = span > 0 ? (x - d[j]) / span : 0.0;
      final ex = e[j] + (e[j + 1] - e[j]) * t;
      return cumulative[j] + (e[j] + ex) / 2 * (x - d[j]);
    }

    final smoothed = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final w = math.min(windowLength, math.min(2 * d[i], 2 * (total - d[i])));
      if (w <= 0) {
        smoothed[i] = e[i];
        continue;
      }
      final value = (integral(d[i] + w / 2, 1) - integral(d[i] - w / 2, 0)) / w;
      smoothed[i] = value.isFinite ? value : e[i];
    }
    return smoothed;
  }

  /// Schritt 3: jede Höhe [shift] Meter weiter vorn ablesen, bezogen auf die Höhe bei [shift] – eine gleichmäßige
  /// Steigung bleibt so unverändert, nur Wechsel rücken an ihre Stelle. Hinter dem Ende wird mit der letzten
  /// Steigung weitergerechnet.
  static List<double> _lagShift(List<double> d, List<double> e, double shift) {
    final n = e.length;
    var cursor = 0;
    double at(double x) {
      if (x >= d[n - 1]) {
        final span = d[n - 1] - d[n - 2];
        final slope = span > 0 ? (e[n - 1] - e[n - 2]) / span : 0.0;
        return e[n - 1] + slope * (x - d[n - 1]);
      }
      while (cursor < n - 2 && d[cursor + 1] < x) {
        cursor += 1;
      }
      if (x <= d[cursor]) return e[cursor];
      final span = d[cursor + 1] - d[cursor];
      final t = span > 0 ? (x - d[cursor]) / span : 0.0;
      return e[cursor] + (e[cursor + 1] - e[cursor]) * t;
    }

    final reference = at(shift);
    return [for (var i = 0; i < n; i++) e[0] + at(d[i] + shift) - reference];
  }
}
