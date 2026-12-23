/// Voraussichtliche Fahrzeit einer Strecke (Wunsch vom 23.12.2026): Wie viele Meter wie steil sind, reicht, um die Zeit
/// für jede FTP und jedes Gewicht zu rechnen. So steht sie auch in Listen, ohne die Datei zu lesen.
library;

import 'dart:math' as math;

import 'indoor_route.dart';
import 'race_pacing.dart';
import 'virtual_shifting.dart';

/// Meter je Prozent Steigung.
final class GradeProfile {
  const GradeProfile._(this._meters);

  /// Meter ab [min] % in Schritten von 1 %.
  final List<double> _meters;

  static const min = -15;
  static const max = 20;

  /// Angenommene Leistung: 75 % der FTP in der Ebene, bergauf etwas mehr und bergab weniger ([RacePacing.factor]).
  static const intensity = 0.75;

  /// Angenommene Steigung, wenn nur Länge und Höhenmeter bekannt sind ([GradeProfile.approximate]).
  static const _assumedGrade = 4.0;

  /// Profil von [route] zwischen [from] und [to] Metern (Vorgabe: die ganze Strecke bzw. eine Runde).
  factory GradeProfile.of(IndoorRoute route, {double from = 0, double? to}) {
    final meters = List<double>.filled(max - min + 1, 0);
    final end = math.min(to ?? route.length, route.length);
    final points = route.points;
    for (var index = 0; index < points.length - 1; index++) {
      final start = math.max(points[index].distance, from);
      final stop = math.min(points[index + 1].distance, end);
      if (stop > start) meters[_bin(points[index].slope)] += stop - start;
    }
    return GradeProfile._(meters);
  }

  /// Nur Länge und Höhenmeter bekannt (geteilte Strecke, ältere Einträge): so viel bergauf wie bergab mit
  /// [_assumedGrade] %, der Rest flach. Ungenauer als [GradeProfile.of].
  factory GradeProfile.approximate({required double length, required double gain}) {
    final meters = List<double>.filled(max - min + 1, 0);
    final uphill = gain <= 0 ? 0.0 : math.min(gain / (_assumedGrade / 100), length * 0.45);
    if (uphill > 0) {
      final grade = gain / uphill * 100;
      meters[_bin(grade)] += uphill;
      meters[_bin(-grade)] += uphill;
    }
    meters[_bin(0)] += math.max(0, length - 2 * uphill);
    return GradeProfile._(meters);
  }

  static int _bin(double grade) => grade.round().clamp(min, max) - min;

  double get length => _meters.fold(0, (sum, meters) => sum + meters);

  /// Voraussichtliche Fahrzeit in Sekunden mit [share] der [ftp], ohne Wind und Pausen.
  int seconds({required int ftp, required RideSetup setup, double share = intensity}) {
    var time = 0.0;
    for (final (index, meters) in _meters.indexed) {
      if (meters <= 0) continue;
      final grade = (index + min).toDouble();
      final speed = CyclingPhysics.steadySpeed(ftp * share * RacePacing.factor(grade), grade / 100, setup);
      time += meters / math.max(1, speed);
    }
    return time.round();
  }

  List<int> toJson() => [for (final meters in _meters) meters.round()];

  /// `null` bei unlesbaren Daten.
  static GradeProfile? fromJson(Object? json) {
    if (json is! List || json.length != max - min + 1) return null;
    final meters = [
      for (final value in json)
        if (value is num && value >= 0) value.toDouble(),
    ];
    return meters.length == json.length ? GradeProfile._(meters) : null;
  }
}
