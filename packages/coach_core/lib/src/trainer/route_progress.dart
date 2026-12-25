/// Angefangene Strecken in AIronQuads (Wunsch vom 23.12.2026): wo die letzte Fahrt aufgehört hat, damit es dort
/// weitergehen kann.
library;

import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import 'indoor_route.dart';
import 'ride_goal.dart';

/// Woher eine Fahrt kommt: gespeicherte Strecke in voller Länge, Startpunkt darauf und was davor schon gefahren war.
final class RouteOrigin {
  const RouteOrigin({required this.id, required this.title, required this.route, this.start = 0, this.covered = 0});

  /// Startpunkt [wanted] auf [route]; schließt die Fahrt an [progress] an, zählen die Meter davor mit.
  factory RouteOrigin.at(
    IndoorRoute route, {
    required String id,
    required String title,
    required double wanted,
    RouteProgress? progress,
  }) => RouteOrigin(
    id: id,
    title: title,
    route: route,
    start: route.snapped(wanted),
    covered: progress != null && progress.id == id && (progress.at - wanted).abs() <= RouteProgress.tolerance
        ? progress.covered
        : 0,
  );

  final String id;
  final String title;
  final IndoorRoute route;

  /// Meter ab dem Anfang der Strecke, an denen die Fahrt beginnt.
  final double start;

  /// Meter, die frühere Fahrten bis [start] zurückgelegt haben.
  final double covered;

  /// Stand nach [distance] gefahrenen Metern.
  RouteProgress progress(double distance, {required DateTime date}) {
    final length = route.length;
    final done = covered + distance;
    final at = route.isLoop ? (start + distance) % length : (start + distance).clamp(0, length).toDouble();
    final remaining = (route.isLoop ? length - done : length - at).clamp(0, length).toDouble();
    return RouteProgress(
      id: id,
      title: title,
      at: at,
      covered: done,
      remaining: remaining,
      gain: route.at(at + remaining).gain - route.at(at).gain,
      date: date,
    );
  }
}

final class RouteProgress {
  const RouteProgress({
    required this.id,
    required this.title,
    required this.at,
    required this.covered,
    required this.remaining,
    required this.gain,
    required this.date,
  });

  /// Kennung der gespeicherten Strecke.
  final String id;
  final String title;

  /// Stelle auf der Strecke (Meter ab ihrem Anfang), an der es weitergeht.
  final double at;

  /// Gefahrene Meter bis hierher (über mehrere Fahrten).
  final double covered;

  /// Meter bis zum Ende der Strecke bzw. der Runde.
  final double remaining;

  /// Höhenmeter bergauf auf dem Rest.
  final double gain;
  final DateTime date;

  /// Bis zu diesem Abstand (Meter) schließt eine Fahrt an die vorige an.
  static const tolerance = 100.0;

  /// Lohnt sich das Weiterfahren? Nicht nach den ersten Metern und nicht kurz vor dem Ende.
  bool get started => covered >= IndoorRoute.minPartLength;
  bool get open => started && remaining >= IndoorRoute.minPartLength;

  /// Ziel für die Vorschau der Strecke: ab hier bis zum Ende.
  RideGoal get goal => RideGoal.distance(start: at, meters: remaining);

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'at': at.round(),
    'covered': covered.round(),
    'remaining': remaining.round(),
    'gain': gain.round(),
    'date': date.toIso8601String(),
  };

  static RouteProgress? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final at = jsonDouble(json['at']);
    final covered = jsonDouble(json['covered']);
    final remaining = jsonDouble(json['remaining']);
    final date = DateTime.tryParse(json['date']?.toString() ?? '');
    if (id is! String || at == null || covered == null || remaining == null || date == null) return null;
    return RouteProgress(
      id: id,
      title: json['title']?.toString() ?? L10n.pick(german: 'Strecke', english: 'Route'),
      at: at,
      covered: covered,
      remaining: remaining,
      gain: jsonDouble(json['gain']) ?? 0,
      date: date,
    );
  }

  /// So viele angefangene Strecken bleiben höchstens gemerkt.
  static const maxEntries = 5;

  static List<RouteProgress> listFromJson(Object? json) => [
    if (json is List)
      for (final item in json) ?fromJson(item),
  ];

  /// [list] mit dem neuen Stand [next] vorn: zu Ende gefahrene Strecken fallen weg, nach wenigen Metern bleibt der
  /// alte Stand.
  static List<RouteProgress> updated(List<RouteProgress> list, RouteProgress next) {
    if (!next.started) return list;
    return [
      if (next.open) next,
      for (final entry in list)
        if (entry.id != next.id) entry,
    ].take(maxEntries).toList();
  }
}
