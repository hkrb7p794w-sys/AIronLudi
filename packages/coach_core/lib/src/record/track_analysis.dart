/// Auswertung einer Aufzeichnung: schnellste Abschnitte und Pace, als wäre die Strecke flach gewesen.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../trainer/ride_summary.dart';
import 'track_sport.dart';

/// Schnellster Abschnitt einer Länge innerhalb der Aktivität.
typedef TrackBest = ({String label, double meters, double seconds});

abstract final class TrackAnalysis {
  static const _onFoot = [
    ('1 km', 1000.0),
    ('5 km', 5000.0),
    ('10 km', 10000.0),
    ('Halbmarathon', 21097.5),
    ('Marathon', 42195.0),
  ];
  static const _bike = [('5 km', 5000.0), ('20 km', 20000.0), ('40 km', 40000.0), ('100 km', 100000.0)];

  /// Schnellste Abschnitte, die in die Strecke passen. Pausen zählen mit: Eine Bestzeit mit Verschnaufen ist keine.
  static List<TrackBest> bests(List<RideSample> samples, TrackSport sport) => [
    for (final (label, meters) in sport.isBike ? _bike : _onFoot)
      if (fastest(samples, meters) case final seconds?) (label: tr(label), meters: meters, seconds: seconds),
  ];

  /// Kürzeste Zeit in Sekunden für [meters]; `null`, wenn die Strecke kürzer ist.
  static double? fastest(List<RideSample> samples, double meters) {
    if (samples.length < 2 || samples.last.distance - samples.first.distance < meters) return null;
    double at(int index) => samples[index].time!.millisecondsSinceEpoch / 1000;
    double? best;
    var from = 0;
    for (var to = 1; to < samples.length; to++) {
      final start = samples[to].distance - meters;
      if (start < samples.first.distance) continue;
      while (samples[from + 1].distance <= start) {
        from++;
      }
      // Beginn auf Bruchteile genau zwischen zwei Messwerten.
      final span = samples[from + 1].distance - samples[from].distance;
      final share = span <= 0 ? 0.0 : (start - samples[from].distance) / span;
      final seconds = at(to) - (at(from) + (at(from + 1) - at(from)) * share);
      if (best == null || seconds < best) best = seconds;
    }
    return best;
  }

  /// Unter so vielen Höhenmetern je Kilometer lohnt der Vergleich nicht.
  static const _hilly = 10.0;

  /// So lange Stücke (m) glätten die schwankende Höhe des Telefons.
  static const _piece = 100.0;

  /// Durchschnittstempo in m/s, umgerechnet auf flache Strecke (Energiebedarf je Meter nach Steigung, Minetti 2002);
  /// `null` auf dem Rad, ohne Höhen oder auf flacher Strecke.
  static double? flatSpeed(List<RideSample> samples, TrackSport sport, {required double ascent}) {
    if (sport.isBike || samples.isEmpty) return null;
    final meters = samples.last.distance;
    if (meters < 1000 || ascent / (meters / 1000) < _hilly) return null;
    var equivalent = 0.0;
    var from = samples.first;
    var counted = from.distance;
    equivalent += counted;
    for (final sample in samples) {
      final run = sample.distance - from.distance;
      if (run < _piece) continue;
      final (low, high) = (from.altitude, sample.altitude);
      final grade = low == null || high == null ? 0.0 : ((high - low) / run).clamp(-0.3, 0.3);
      equivalent += run * _cost(grade) / _cost(0);
      counted = sample.distance;
      from = sample;
    }
    equivalent += math.max(0, meters - counted);
    return equivalent / samples.length;
  }

  static double _cost(double i) =>
      155.4 * math.pow(i, 5) - 30.4 * math.pow(i, 4) - 43.3 * math.pow(i, 3) + 46.3 * i * i + 19.5 * i + 3.6;
}
