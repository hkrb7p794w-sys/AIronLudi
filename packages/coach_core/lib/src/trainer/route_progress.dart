/// Strecke später weiterfahren (Wunsch vom 23.12.2026): merkt sich je Strecke, wo zuletzt aufgehört wurde.
library;

import 'dart:math' as math;

import 'grade_profile.dart';
import 'indoor_route.dart';
import 'ride_goal.dart';

/// Woher eine Fahrt kommt: gespeicherte Strecke (Kennung) in voller Länge und der Startpunkt in Metern.
typedef RouteOrigin = ({String id, IndoorRoute route, double start});

/// Stand auf einer angefangenen Strecke.
final class RouteProgress {
  const RouteProgress({required this.meters, required this.length, required this.date, this.rest});

  /// Bis hierhin gefahren (Meter ab dem Anfang der Strecke).
  final double meters;
  final double length;
  final DateTime date;

  /// Steigungen des restlichen Stücks, für die voraussichtliche Zeit.
  final GradeProfile? rest;

  /// Kürzer Gefahrenes zählt nicht als angefangen.
  static const minMeters = 1000.0;

  /// So weit darf der Startpunkt hinter dem Stand liegen und die Fahrt ihn trotzdem fortsetzen.
  static const startTolerance = 100.0;

  double get remaining => math.max(0, length - meters);

  double get share => length <= 0 ? 0 : (meters / length).clamp(0, 1).toDouble();

  /// Ziel zum Weiterfahren: ab dem Stand bis zum Ende der Strecke (bei Rundkursen bis zum Ende der Runde).
  RideGoal get goal => RideGoal.distance(start: meters, meters: remaining);

  /// Neuer Stand nach [distance] gefahrenen Metern ab [origin]. Es zählt der weiteste Stand, der ohne Lücke gefahren
  /// wurde: Wer nur einen Anstieg mitten auf der Strecke fährt, fängt sie nicht an, und eine kurze Fahrt vom Anfang
  /// setzt den Stand nicht zurück. `null`, wenn die Strecke geschafft oder nicht angefangen ist.
  static RouteProgress? after(
    RouteProgress? previous, {
    required RouteOrigin origin,
    required double distance,
    required DateTime date,
  }) {
    if (origin.start > (previous?.meters ?? 0) + startTolerance) return previous;
    final route = origin.route;
    final position = origin.start + distance;
    if (route.length - position < IndoorRoute.minPartLength) return null;
    if (position < minMeters || position <= (previous?.meters ?? 0)) return previous;
    return RouteProgress(
      meters: position,
      length: route.length,
      date: date,
      rest: GradeProfile.of(route, from: position),
    );
  }

  Map<String, Object?> toJson() => {
    'meters': meters.round(),
    'length': length.round(),
    'date': date.toUtc().toIso8601String(),
    if (rest case final rest?) 'rest': rest.toJson(),
  };

  static RouteProgress? fromJson(Object? json) {
    if (json is! Map) return null;
    final (meters, length, date) = (json['meters'], json['length'], json['date']);
    if (meters is! num || length is! num || meters <= 0 || meters >= length) return null;
    return RouteProgress(
      meters: meters.toDouble(),
      length: length.toDouble(),
      date: (date is String ? DateTime.tryParse(date) : null) ?? DateTime.utc(2026),
      rest: GradeProfile.fromJson(json['rest']),
    );
  }

  /// Stände je Strecke aus den Einstellungen; Unlesbares fällt weg.
  static Map<String, RouteProgress> mapFromJson(Object? json) => {
    if (json is Map)
      for (final MapEntry(:key, :value) in json.entries)
        if (key is String) key: ?fromJson(value),
  };

  static Map<String, Object?> mapToJson(Map<String, RouteProgress> progress) => {
    for (final MapEntry(:key, :value) in progress.entries) key: value.toJson(),
  };
}
