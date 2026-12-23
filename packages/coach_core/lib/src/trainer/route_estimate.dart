/// Geschätzte Fahrzeit einer Strecke in AIronQuads (Wunsch vom 23.12.2026): mit gleichmäßiger Leistung und der
/// Fahrphysik der Fahrt. Genau mit geladenem Höhenprofil ([ofRoute]); für Listen reichen Länge und Höhenmeter ([ofFacts]).
library;

import 'dart:math' as math;

import 'indoor_route.dart';
import 'virtual_shifting.dart';

abstract final class RouteEstimate {
  /// Anteil der FTP, mit dem geschätzt wird (zügige Ausdauerfahrt).
  static const ftpShare = 0.75;

  /// Schritt entlang des Höhenprofils in Metern.
  static const step = 100.0;

  /// Angenommene Steigung bergauf (Anteil), wenn nur Länge und Höhenmeter bekannt sind.
  static const climbGrade = 0.05;

  /// Bergab rollt niemand beliebig schnell (m/s, etwa 58 km/h).
  static const maxSpeed = 16.0;

  /// Watt für die Schätzung.
  static double watts(int ftp) => ftp * ftpShare;

  /// Sekunden für [route] von [from] über [meters] Meter (ohne Angabe bis zum Ende bzw. eine Runde).
  static int ofRoute(IndoorRoute route, {required int ftp, required RideSetup setup, double from = 0, double? meters}) {
    final end = from + (meters ?? (route.isLoop ? route.length : route.length - from));
    var seconds = 0.0;
    for (var at = from; at < end; at += step) {
      final span = math.min(step, end - at);
      seconds += span / _speed(route.at(at + span / 2).slope / 100, ftp, setup);
    }
    return seconds.round();
  }

  /// Sekunden aus Länge und Höhenmetern bergauf: Die Höhenmeter liegen auf Anstiegen mit [climbGrade] (sind es dafür zu
  /// viele, steiler), bergab geht es ebenso weit, der Rest ist flach.
  static int ofFacts({required double length, required double gain, required int ftp, required RideSetup setup}) {
    if (length <= 0) return 0;
    final climb = math.min(math.max(0.0, gain) / climbGrade, length * 0.45);
    final grade = climb <= 0 ? 0.0 : gain / climb;
    final flat = length - 2 * climb;
    return (climb / _speed(grade, ftp, setup) + climb / _speed(-grade, ftp, setup) + flat / _speed(0, ftp, setup))
        .round();
  }

  static double _speed(double grade, int ftp, RideSetup setup) =>
      CyclingPhysics.steadySpeed(watts(ftp), grade, setup).clamp(1.0, maxSpeed).toDouble();

  /// Auf 5 Minuten gerundet (unter 20 Minuten auf eine): „≈ 1:25 h“, „≈ 12 min“.
  static String label(int seconds) {
    final minutes = seconds / 60;
    final rounded = minutes < 20 ? math.max(1, minutes.round()) : (minutes / 5).round() * 5;
    if (rounded < 60) return '≈ $rounded min';
    return '≈ ${rounded ~/ 60}:${(rounded % 60).toString().padLeft(2, '0')} h';
  }
}
