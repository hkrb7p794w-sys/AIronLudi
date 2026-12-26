/// Wie weit eine Strecke gefahren wird (Auftrag vom 13.12.2026): ganz, eine Wunschdistanz ab einem Startpunkt oder
/// eine Wunschdauer. Die Fahrt endet am Ziel der Strecke, nach der Distanz bzw. nach Ablauf der Zeit – je nachdem, was
/// zuerst kommt – und wird wie jede andere Fahrt gewertet. Auf Wunsch geht es nach Distanz oder Zeit weiter
/// ([RideGoal.onward], Wunsch vom 15.12.2026).
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'indoor_route.dart';

enum RideGoalKind {
  /// Die ganze Strecke von Anfang bis Ende (auf Rundkursen ohne Ende).
  whole,

  /// Eine Distanz ab einem Startpunkt.
  distance,

  /// Eine Dauer ab einem Startpunkt.
  time,
}

/// Was die Fahrt begrenzt: gefahrene Meter bzw. Sekunden; `null` = nur das Ziel der Strecke.
typedef RideLimit = ({double? meters, int? seconds});

/// Gefahrene Strecke (ab dem Startpunkt, ggf. gekürzt) mit ihrer Grenze.
typedef RidePlan = ({IndoorRoute route, RideLimit limit});

final class RideGoal {
  const RideGoal.whole() : kind = RideGoalKind.whole, start = 0, meters = 0, minutes = 0;

  const RideGoal.distance({this.start = 0, required this.meters}) : kind = RideGoalKind.distance, minutes = 0;

  const RideGoal.time({this.start = 0, required this.minutes}) : kind = RideGoalKind.time, meters = 0;

  final RideGoalKind kind;

  /// Startpunkt in Metern ab dem Anfang der Strecke.
  final double start;

  /// Wunschdistanz in Metern (nur [RideGoalKind.distance]).
  final double meters;

  /// Wunschdauer in Minuten (nur [RideGoalKind.time]).
  final int minutes;

  /// Kürzeste und längste Wunschdauer in Minuten.
  static const minMinutes = 5;
  static const maxMinutes = 300;

  /// Längste Wunschdistanz auf Rundkursen (Meter).
  static const maxLoopMeters = 300000.0;

  /// Spätester Startpunkt: auf Rundkursen irgendwo in der Runde, sonst so, dass noch ein Teilstück bleibt.
  static double latestStart(IndoorRoute route) =>
      route.isLoop ? route.length : math.max(0, route.length - IndoorRoute.minPartLength);

  /// Weiteste Distanz ab [start]: auf Rundkursen beliebig viele Runden (bis [maxLoopMeters]), sonst bis zum Ziel.
  static double longest(IndoorRoute route, double start) =>
      route.isLoop ? maxLoopMeters : math.max(0, route.length - start.clamp(0, route.length));

  /// Gleiche Wahl mit anderem Startpunkt.
  RideGoal withStart(double start) => switch (kind) {
    RideGoalKind.whole => this,
    RideGoalKind.distance => RideGoal.distance(start: start, meters: meters),
    RideGoalKind.time => RideGoal.time(start: start, minutes: minutes),
  };

  /// Startpunkt innerhalb der Strecke.
  double startOn(IndoorRoute route) => start.clamp(0, latestStart(route)).toDouble();

  /// Strecke und Grenze für die Fahrt. Distanzen über das Ziel hinaus enden am Ziel (außer auf Rundkursen).
  RidePlan plan(IndoorRoute route) {
    const open = (meters: null, seconds: null);
    final from = startOn(route);
    final atKm = tr('ab km {0}', [_km(from)]);
    switch (kind) {
      case RideGoalKind.whole:
        return (route: route, limit: open);
      case RideGoalKind.distance:
        final wanted = math.max(IndoorRoute.minPartLength, meters);
        if (!route.isLoop) {
          final end = math.min(route.length, from + wanted);
          if (from <= 0 && end >= route.length) return (route: route, limit: open);
          return (route: route.part(from, end) ?? route, limit: open);
        }
        final rotated = route.startingAt(from);
        final title = '${route.title} (${Units.text('${_km(wanted)} km')}${from > 0 ? ' $atKm' : ''})';
        if (wanted < rotated.length) {
          final part = rotated.part(0, wanted);
          if (part != null) return (route: part.withTitle(title), limit: open);
        }
        return (route: rotated.withTitle(title), limit: (meters: wanted, seconds: null));
      case RideGoalKind.time:
        final duration = minutes.clamp(minMinutes, maxMinutes);
        final ridden = route.startingAt(from);
        final title = '${route.title} ($duration min${from > 0 ? ' $atKm' : ''})';
        return (route: ridden.withTitle(title), limit: (meters: null, seconds: duration * 60));
    }
  }

  /// Strecke zum Weiterfahren, wenn Distanz oder Zeit um sind (Wunsch vom 15.12.2026): ab dem Startpunkt bis zum Ende
  /// der Strecke, auf Rundkursen ohne Ende. Sie beginnt wie die Strecke aus [plan], die gefahrenen Meter gelten also
  /// weiter. `null`, wenn nach dem Ziel nichts mehr kommt: ganze Strecke oder Distanz bis zum Ende der Strecke.
  IndoorRoute? onward(IndoorRoute route) {
    if (kind == RideGoalKind.whole) return null;
    final from = startOn(route);
    if (!route.isLoop && kind == RideGoalKind.distance) {
      if (from + math.max(IndoorRoute.minPartLength, meters) >= route.length) return null;
    }
    return route
        .startingAt(from)
        .withTitle(from > 0 ? '${route.title} (${tr('ab km {0}', [_km(from)])})' : route.title);
  }

  /// Kurz für die Vorschau, z. B. „km 12,0–37,0 · 25 km“, „45 min ab km 12,0“.
  String describe(IndoorRoute route) {
    final from = startOn(route);
    switch (kind) {
      case RideGoalKind.whole:
        return route.isLoop
            ? tr('Ganze Runde, danach weiter in die nächste')
            : tr('Ganze Strecke · {0} km', [_km(route.length)]);
      case RideGoalKind.distance:
        final wanted = math.max(IndoorRoute.minPartLength, meters);
        if (!route.isLoop) {
          final end = math.min(route.length, from + wanted);
          return Units.text('km ${_km(from)}–${_km(end)} · ${_km(end - from)} km');
        }
        final laps = wanted / route.length;
        final lapText = laps > 1 ? ' · ${tr('{0} Runden', [_decimal(laps)])}' : '';
        return '${Units.text('${_km(wanted)} km')}${from > 0 ? ' ${tr('ab km {0}', [_km(from)])}' : ''}$lapText';
      case RideGoalKind.time:
        final duration = minutes.clamp(minMinutes, maxMinutes);
        return '$duration min${from > 0 ? ' ${tr('ab km {0}', [_km(from)])}' : ''}';
    }
  }

  static String _km(double meters) => _decimal(meters / 1000);

  static String _decimal(double value) => GermanFormat.mark(value.toStringAsFixed(1));

  @override
  bool operator ==(Object other) =>
      other is RideGoal &&
      other.kind == kind &&
      other.start == start &&
      other.meters == meters &&
      other.minutes == minutes;

  @override
  int get hashCode => Object.hash(kind, start, meters, minutes);
}
