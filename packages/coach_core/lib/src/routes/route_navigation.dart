import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import 'geo.dart';
import 'route_planning.dart';
import 'route_surface.dart';
import 'routing_formats.dart';

/// Art eines Abbiegehinweises.
enum ManeuverType {
  depart,
  straight,
  slightLeft,
  left,
  sharpLeft,
  slightRight,
  right,
  sharpRight,
  uTurn,
  roundabout,
  arrive;

  /// Gesprochen und angezeigt (ohne Straßenname).
  String phrase({int? roundaboutExit}) => switch (this) {
    depart => tr('Los geht’s'),
    straight => tr('Geradeaus weiter'),
    slightLeft => tr('Leicht links halten'),
    left => tr('Links abbiegen'),
    sharpLeft => tr('Scharf links abbiegen'),
    slightRight => tr('Leicht rechts halten'),
    right => tr('Rechts abbiegen'),
    sharpRight => tr('Scharf rechts abbiegen'),
    uTurn => tr('Wenden'),
    roundabout =>
      roundaboutExit == null || roundaboutExit < 1
          ? tr('In den Kreisverkehr')
          : tr('Im Kreisverkehr die {0}. Ausfahrt nehmen', [roundaboutExit]),
    arrive => tr('Ziel erreicht'),
  };

  /// Kommt eine Ansage? Geradeaus, Start und Ziel nicht (Start und Ankunft sagt die Navigation selbst an).
  bool get isAnnounced => this != straight && this != depart && this != arrive;

  /// Aus dem Valhalla-Typ (`DirectionsLeg.Maneuver.Type`); `null` = kein Hinweis (z. B. Namenswechsel).
  static ManeuverType? fromValhalla(int type) => switch (type) {
    1 || 2 || 3 => depart,
    4 || 5 || 6 => arrive,
    9 || 23 || 37 || 18 || 20 => slightRight,
    10 => right,
    11 => sharpRight,
    12 || 13 => uTurn,
    14 => sharpLeft,
    15 => left,
    16 || 24 || 38 || 19 || 21 => slightLeft,
    26 => roundabout,
    8 || 17 || 22 || 25 => straight,
    _ => null,
  };

  /// Aus der Richtungsänderung in Grad (positiv = rechts) an einem Knick der Linie.
  static ManeuverType? fromTurn(double degrees) {
    final size = degrees.abs();
    if (size < ManeuverDetector.minTurnDegrees) return null;
    final right = degrees > 0;
    if (size >= 160) return uTurn;
    if (size >= 120) return right ? sharpRight : sharpLeft;
    if (size >= 60) return right ? ManeuverType.right : left;
    return right ? slightRight : slightLeft;
  }
}

/// Ein Abbiegehinweis an einer Stelle der Route (Meter ab dem Start).
final class RouteManeuver {
  const RouteManeuver({required this.type, required this.atMeters, this.street, this.roundaboutExit});

  final ManeuverType type;
  final double atMeters;

  /// Straße nach dem Abbiegen, falls bekannt.
  final String? street;
  final int? roundaboutExit;

  /// „Links abbiegen auf Hauptstraße“.
  String get instruction {
    final phrase = type.phrase(roundaboutExit: roundaboutExit);
    final name = street;
    if (name == null || name.isEmpty || type == ManeuverType.arrive || type == ManeuverType.roundabout) return phrase;
    return tr('{0} auf {1}', [phrase, name]);
  }

  @override
  String toString() => 'RouteManeuver(${atMeters.round()} m, $instruction)';
}

/// Abbiegehinweise einer Route und woher sie stammen.
final class RouteDirections {
  const RouteDirections(this.maneuvers, {required this.fromStreetData});

  static const empty = RouteDirections([], fromStreetData: false);

  /// Nach [RouteManeuver.atMeters] sortiert.
  final List<RouteManeuver> maneuvers;

  /// `true`: aus dem Straßennetz (mit Straßennamen und Kreisverkehren), `false`: aus der Form der Linie geschätzt.
  final bool fromStreetData;
}

/// Liefert Abbiegehinweise aus dem Straßennetz (wirft [RoutingUnavailable] oder [NoRouteFound]).
abstract interface class RouteDirectionsSource {
  Future<RouteDirections> directions(List<GeoPoint> points, {required RouteDiscipline discipline});
}

/// Valhalla `trace_route` (Map-Matching wie bei Untergrund und Wegtypen, dazu Hinweise auf Deutsch).
abstract final class ValhallaDirectionsFormat {
  static final uri = Uri.parse('https://valhalla1.openstreetmap.de/trace_route');

  static Map<String, Object?> body(List<GeoPoint> points, {required RouteDiscipline discipline}) => {
    'encoded_polyline': Geo.encodePolyline(ManeuverDetector.densified(points)),
    'shape_format': 'polyline6',
    'costing': discipline.isBike ? 'bicycle' : 'pedestrian',
    'shape_match': 'map_snap',
    if (discipline.onFoot)
      'costing_options': {
        'pedestrian': {'max_hiking_difficulty': 6},
      },
    'language': L10n.language.locale.replaceAll('_', '-'),
    'units': 'kilometers',
  };

  /// Hinweise ab [offsetMeters]; Längen auf [lengthMeters] gestreckt (wie bei den Wegdaten).
  static List<RouteManeuver> parse(Object? json, {required double lengthMeters, double offsetMeters = 0}) {
    if (json is! Map) throw RoutingUnavailable(tr('Abbiegehinweise unlesbar.'));
    if (json['error'] != null || json['error_code'] != null) {
      final code = json['error_code'];
      final detail = '${json['error'] ?? ''}';
      if (code is num && code >= 400 && code < 500) throw NoRouteFound(tr('Keine Abbiegehinweise.'), detail: detail);
      throw RoutingUnavailable(tr('Die Abbiegehinweise sind gerade nicht abrufbar.'), detail: detail);
    }
    final legs = json['trip'] is Map ? (json['trip'] as Map)['legs'] : null;
    if (legs is! List) throw RoutingUnavailable(tr('Abbiegehinweise ohne Strecke.'));
    final raw = <({double length, int type, String? street, int? exit})>[
      for (final leg in legs)
        if (leg is Map && leg['maneuvers'] is List)
          for (final maneuver in leg['maneuvers'] as List)
            if (maneuver case {'type': final num type})
              (
                length: maneuver['length'] is num ? (maneuver['length'] as num) * 1000.0 : 0.0,
                type: type.toInt(),
                street: switch (maneuver['street_names']) {
                  [final String first, ...] => first,
                  _ => null,
                },
                exit: maneuver['roundabout_exit_count'] is num
                    ? (maneuver['roundabout_exit_count'] as num).toInt()
                    : null,
              ),
    ];
    final total = raw.fold(0.0, (sum, item) => sum + item.length);
    final scale = total > 0 && lengthMeters > 0 ? lengthMeters / total : 1.0;
    final result = <RouteManeuver>[];
    var position = offsetMeters;
    for (final item in raw) {
      final type = ManeuverType.fromValhalla(item.type);
      if (type != null) {
        result.add(RouteManeuver(type: type, atMeters: position, street: item.street, roundaboutExit: item.exit));
      }
      position += item.length * scale;
    }
    return result;
  }

  /// Hinweise mehrerer Stücke zu einem: Start nur am Anfang, Ziel nur am Ende.
  static List<RouteManeuver> joined(List<List<RouteManeuver>> chunks) => [
    for (final (index, chunk) in chunks.indexed)
      for (final maneuver in chunk)
        if (!(maneuver.type == ManeuverType.depart && index > 0) &&
            !(maneuver.type == ManeuverType.arrive && index < chunks.length - 1))
          maneuver,
  ];
}

/// Abbiegehinweise aus der Form der Linie, wenn das Straßennetz nicht erreichbar ist (ohne Netz, Dienst gestört):
/// an Knicken ab [minTurnDegrees] Richtungsänderung, gemessen über [armMeters] davor und danach.
abstract final class ManeuverDetector {
  static const minTurnDegrees = 35.0;
  static const armMeters = 25.0;

  /// Knicke näher beieinander gelten als ein Hinweis (der stärkere zählt).
  static const mergeMeters = 30.0;

  /// Punktabstand fürs Map-Matching (siehe [ValhallaTraceFormat]).
  static List<GeoPoint> densified(List<GeoPoint> points) => ValhallaTraceFormat.densified(points);

  static RouteDirections fromGeometry(List<GeoPoint> points) {
    if (points.length < 2) return RouteDirections.empty;
    final line = Geo.simplify(points, 5);
    final cumulative = Geo.cumulative(line);
    final total = cumulative.last;
    final scale = total > 0 ? Geo.length(points) / total : 1.0;
    final found = <({double at, double turn})>[];
    for (var index = 1; index < line.length - 1; index++) {
      final at = cumulative[index];
      if (at < armMeters || total - at < armMeters) continue;
      final before = NavigationMath.pointAt(line, cumulative, at - armMeters);
      final after = NavigationMath.pointAt(line, cumulative, at + armMeters);
      final turn = NavigationMath.turnDegrees(Geo.bearing(before, line[index]), Geo.bearing(line[index], after));
      if (turn.abs() < minTurnDegrees) continue;
      if (found.isNotEmpty && at - found.last.at < mergeMeters) {
        if (turn.abs() > found.last.turn.abs()) found[found.length - 1] = (at: at, turn: turn);
        continue;
      }
      found.add((at: at, turn: turn));
    }
    return RouteDirections([
      const RouteManeuver(type: ManeuverType.depart, atMeters: 0),
      for (final item in found)
        if (ManeuverType.fromTurn(item.turn) case final type?) RouteManeuver(type: type, atMeters: item.at * scale),
      RouteManeuver(type: ManeuverType.arrive, atMeters: Geo.length(points)),
    ], fromStreetData: false);
  }
}

abstract final class NavigationMath {
  /// Richtungsänderung von [from] nach [to] (Grad, −180…180, positiv = rechts).
  static double turnDegrees(double from, double to) {
    var delta = (to - from) % 360;
    if (delta > 180) delta -= 360;
    if (delta < -180) delta += 360;
    return delta;
  }

  /// Punkt auf der Linie nach [meters] (zwischen zwei Punkten eingesetzt).
  static GeoPoint pointAt(List<GeoPoint> points, List<double> cumulative, double meters) {
    if (meters <= 0) return points.first;
    for (var index = 1; index < points.length; index++) {
      if (cumulative[index] >= meters) {
        final span = cumulative[index] - cumulative[index - 1];
        final fraction = span <= 0 ? 0.0 : (meters - cumulative[index - 1]) / span;
        final a = points[index - 1];
        final b = points[index];
        return GeoPoint(
          a.latitude + (b.latitude - a.latitude) * fraction,
          a.longitude + (b.longitude - a.longitude) * fraction,
        );
      }
    }
    return points.last;
  }

  /// Entfernung zum Sprechen: unter 1 km auf 50 m (unter 100 m auf 10 m) gerundet, sonst Kilometer mit Komma.
  static String spokenDistance(double meters) {
    if (Units.isImperial) return Units.spokenDistance(meters, dative: true);
    if (meters >= 950) {
      final km = (meters / 100).round() / 10;
      final text = km == km.roundToDouble() ? '${km.round()}' : GermanFormat.mark(km.toStringAsFixed(1));
      return km == 1 ? tr('1 Kilometer') : tr('{0} Kilometern', [text]);
    }
    final rounded = meters >= 100 ? (meters / 50).round() * 50 : math.max(10, (meters / 10).round() * 10);
    return tr('{0} Metern', [rounded]);
  }

  /// Entfernung zur Anzeige im Hinweis („350 m“, „1,2 km“).
  static String shownDistance(double meters) {
    if (Units.isImperial) return Units.distance(meters);
    if (meters >= 1000) return '${GermanFormat.mark((meters / 1000).toStringAsFixed(1))} km';
    final rounded = meters >= 100 ? (meters / 10).round() * 10 : math.max(0, meters.round());
    return '$rounded m';
  }
}

/// Stand der Navigation nach einer Position.
final class NavigationUpdate {
  const NavigationUpdate({this.next, this.distanceToNext, this.then, this.speech = const []});

  /// Nächster angesagter Hinweis (ohne: nur noch geradeaus bis zum Ziel).
  final RouteManeuver? next;
  final double? distanceToNext;

  /// Folgt kurz danach (Anzeige „danach …“).
  final RouteManeuver? then;

  /// Neu zu sprechende Sätze (meist keiner).
  final List<String> speech;
}

/// Sprachnavigation entlang der Route: wählt den nächsten Hinweis nach dem Fortschritt (aus [RouteFollower]) und sagt
/// ihn in Stufen an, jede Stufe je Hinweis höchstens einmal – mit dem Rad früher als zu Fuß. Regeln in
/// `docs/decisions.md` („Sprachnavigation“).
final class TurnByTurn {
  TurnByTurn(RouteDirections directions, {required RouteDiscipline discipline})
    : _maneuvers = announced(directions),
      stages = discipline.isBike ? bikeStages : footStages;

  final List<RouteManeuver> _maneuvers;

  /// Ansage-Entfernungen absteigend; die letzte ist „Jetzt …“.
  final List<double> stages;

  static const bikeStages = [400.0, 120.0, 25.0];
  static const footStages = [150.0, 15.0];

  /// Hinweise mit Ansage. Aus dem Straßennetz entfallen leichte Knicke ohne Straßenname (zu Fuß sonst an jedem
  /// Gehwegübergang: im Echttest am 22.12.2026 81 Hinweise auf 10 km) und eng aufeinanderfolgende gleiche Hinweise.
  static List<RouteManeuver> announced(RouteDirections directions) {
    final result = <RouteManeuver>[];
    for (final maneuver in directions.maneuvers) {
      if (!maneuver.type.isAnnounced) continue;
      final slight = maneuver.type == ManeuverType.slightLeft || maneuver.type == ManeuverType.slightRight;
      if (directions.fromStreetData && slight && (maneuver.street == null || maneuver.street!.isEmpty)) continue;
      final last = result.lastOrNull;
      if (last != null && last.type == maneuver.type && maneuver.atMeters - last.atMeters < 15) continue;
      result.add(maneuver);
    }
    return result;
  }

  /// Folgt ein Hinweis höchstens so weit nach dem nächsten, wird er mit „danach“ angehängt.
  static const thenMeters = 60.0;

  /// Bereits gesprochene Stufen je Hinweis (Index in [_maneuvers]).
  final Map<int, int> _spoken = {};
  bool _started = false;
  bool _offRoute = false;
  bool _arrived = false;

  List<RouteManeuver> get maneuvers => List.unmodifiable(_maneuvers);

  /// Übernimmt den Stand einer vorigen Navigation (z. B. nach dem Nachladen der Hinweise aus dem Straßennetz): „Navigation
  /// gestartet“ und eine laufende Abweichung nicht noch einmal ansagen.
  void continueFrom(TurnByTurn previous) {
    _started = previous._started;
    _offRoute = previous._offRoute;
    _arrived = previous._arrived;
  }

  NavigationUpdate update({required double progressMeters, bool offRoute = false, bool arrived = false}) {
    final speech = <String>[];
    if (!_started) {
      _started = true;
      speech.add(tr('Navigation gestartet.'));
    }
    if (arrived) {
      if (!_arrived) speech.add(tr('Du hast dein Ziel erreicht.'));
      _arrived = true;
      return NavigationUpdate(speech: speech);
    }
    if (offRoute != _offRoute) {
      _offRoute = offRoute;
      speech.add(offRoute ? tr('Du hast die Route verlassen.') : tr('Zurück auf der Route.'));
    }
    // Nächster Hinweis vor uns (ein paar Meter Toleranz, damit „Jetzt“ noch am Knick kommt).
    final index = _maneuvers.indexWhere((maneuver) => maneuver.atMeters > progressMeters - 5);
    if (index < 0) return NavigationUpdate(speech: speech);
    final next = _maneuvers[index];
    final distance = math.max(0.0, next.atMeters - progressMeters);
    final after = index + 1 < _maneuvers.length ? _maneuvers[index + 1] : null;
    final then = after != null && after.atMeters - next.atMeters <= thenMeters ? after : null;
    if (!offRoute) {
      // Höchste Stufe, in der wir stehen; übersprungene Stufen werden nicht nachgeholt.
      var stage = -1;
      for (var candidate = 0; candidate < stages.length; candidate++) {
        if (distance <= stages[candidate]) stage = candidate;
      }
      final spoken = _spoken[index] ?? -1;
      if (stage > spoken) {
        _spoken[index] = stage;
        final last = stage == stages.length - 1;
        final text = last
            ? tr('Jetzt {0}', [_lower(next.instruction)])
            : tr('In {0} {1}', [spokenDistance(distance), _lower(next.instruction)]);
        speech.add(then == null ? '$text.' : tr('{0}, danach {1}.', [text, _lower(then.instruction)]));
      }
    }
    return NavigationUpdate(next: next, distanceToNext: distance, then: then, speech: speech);
  }

  static String spokenDistance(double meters) => NavigationMath.spokenDistance(meters);

  static String _lower(String text) => text.isEmpty ? text : '${text[0].toLowerCase()}${text.substring(1)}';
}
