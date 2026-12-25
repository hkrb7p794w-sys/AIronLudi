import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import 'forest_course.dart';
import 'geo.dart';
import 'planned_route.dart';
import 'route_planning.dart';
import 'route_repeats.dart';
import 'route_spurs.dart';
import 'route_tools.dart';
import 'routing_formats.dart';
import 'water_course.dart';

/// Router und Höhendaten hinter dem Planer (in der App: Valhalla mit BRouter als Ausweich, Rate-Limit).
abstract interface class RoutingBackend {
  /// Wirft [NoRouteFound] oder [RoutingUnavailable].
  Future<RoutedPath> route(
    List<GeoPoint> waypoints, {
    required RouteDiscipline discipline,
    required RouteVariant variant,
    double? elevationGain,
    double? distanceMeters,
    Set<RoutePreference> preferences = const {},
  });

  /// Höhen zu den Punkten (gleiche Länge); wirft [RoutingUnavailable].
  Future<List<double?>> elevations(List<GeoPoint> points);
}

/// Erzeugt 2–3 Vorschläge zu den Vorgaben. Je Variante höchstens [maxAttempts] Router-Anfragen: Die Größe der
/// Wegpunkte wird nach jeder Antwort nachgeführt (erst proportional, dann zwischen der besten zu kurzen und der besten
/// zu langen Strecke interpoliert), bis die Distanz in ±2,5 % liegt. Offene Ziele werden exakt gekürzt. Mit
/// gewählten Wegearten (Wald, Wasser, Radwege) zieht der Planer die Wegpunkte auf passende OSM-Wege; Rundwege „Am
/// Wasser“ laufen am Ufer hin und zurück ([WaterLoop]), „Wald & Natur“ dreht die Runde im Wald ([ForestLoop]).
/// Stichwege („hinein und denselben Weg zurück“) schneidet er heraus ([RouteSpurs]). „Runden“ und „Hin & zurück“
/// setzt [RouteRepeater] aus Schleife bzw. Hinweg zusammen.
final class RoutePlanner {
  RoutePlanner(this.backend, {this.features, this.roundTrips, String Function()? newID, DateTime Function()? now})
    : _newID = newID ?? const Uuid().v4,
      _now = now ?? DateTime.now;

  final RoutingBackend backend;
  final RouteFeatureSource? features;

  /// Ausweich für Rundwege (openrouteservice über den Worker), falls eingerichtet.
  final RoundTripSource? roundTrips;
  final String Function() _newID;
  final DateTime Function() _now;

  static const maxAttempts = 6;

  /// Höchstzahl der Punkte für eine Höhenanfrage; dazwischen wird über die Strecke interpoliert.
  static const elevationSamples = ValhallaFormat.maxHeightPoints;

  Future<List<PlannedRoute>> generate(
    RouteRequest request, {
    required String username,
    int seed = 0,
    List<RouteVariant> variants = RouteVariant.values,
    int? runThresholdPace,
    void Function(String message)? onProgress,
    void Function(PlannedRoute route)? onRoute,
    void Function(String notice)? onNotice,
    bool Function()? isCancelled,
  }) async {
    if (request.problem case final problem?) throw ArgumentError(problem);
    if (request.shape == RouteShape.drawn) throw ArgumentError('Frei geplante Routen erzeugt der Planer nicht.');
    var attractors = const <GeoPoint>[];
    var dogParks = const <GeoPoint>[];
    WaterCourse? course;
    ForestCourse? forest;
    var shores = const <WaterLoop>[];
    var woods = const <ForestLoop>[];
    var rings = const <LapRing>[];
    var lines = const <OutwardLine>[];
    final wayPreferences = {...request.preferences}..remove(RoutePreference.dogPark);
    final area = searchArea(request);
    if (features != null && OverpassFormat.needed(wayPreferences, request.discipline)) {
      onProgress?.call(tr('Passende Wege werden gesucht …'));
      final wanted = RoutePreference.describe({
        for (final preference in wayPreferences)
          if (preference != RoutePreference.paved || request.discipline.isBike) preference,
      });
      try {
        final found = await features!.features(
          area.center,
          area.radius,
          wayPreferences,
          discipline: request.discipline,
        );
        attractors = found.attractors;
        if (attractors.isEmpty) {
          onNotice?.call(
            tr('In der Nähe gibt es kaum passende Wege für „{0}“ – geplant mit der Wegbewertung des Routers.', [
              wanted,
            ]),
          );
        } else {
          final kilometers = GermanFormat.decimal(request.distanceMeters / 1000);
          if (wayPreferences.contains(RoutePreference.water)) {
            course = WaterCourse.of(found, request.start);
            if (course != null && request.shape == RouteShape.loop) {
              shores = WaterLoop.candidates(
                course,
                start: request.start,
                distanceMeters: request.distanceMeters,
                bearingDegrees: request.bearingDegrees,
              );
              if (shores.isEmpty) {
                onNotice?.call(
                  tr(
                    'In der Nähe liegt kein Ufer, das für {0} km lang und nah genug ist – '
                    'geplant mit Wegen am Wasser, soweit sie auf der Runde liegen.',
                    [kilometers],
                  ),
                );
              }
            }
          }
          if (wayPreferences.contains(RoutePreference.nature)) {
            forest = ForestCourse.of(found, request.start, radius: area.radius * 2);
            if (forest != null && request.shape == RouteShape.loop) {
              woods = ForestLoop.candidates(
                forest,
                distanceMeters: request.distanceMeters,
                bearingDegrees: request.bearingDegrees,
              );
            }
            if (request.shape == RouteShape.loop && woods.isEmpty && shores.isEmpty) {
              onNotice?.call(
                tr(
                  'Für eine Waldrunde über {0} km liegt kein Wald nah genug – '
                  'geplant über Parks und Feldwege.',
                  [kilometers],
                ),
              );
            }
            // Ohne Wasser-Wunsch: Wegpunkte in den Wald statt auf irgendeinen Pfad.
            if (forest != null && course == null) attractors = forest.points;
          }
          if (request.shape.repeats) {
            if (request.shape == RouteShape.laps) {
              rings = _alternate(
                course == null
                    ? const []
                    : WaterLaps.candidates(course, start: request.start, distanceMeters: request.distanceMeters),
                forest == null
                    ? const []
                    : ForestLaps.candidates(
                        forest,
                        distanceMeters: request.distanceMeters,
                        bearingDegrees: request.bearingDegrees,
                      ),
              );
            } else {
              lines = _alternate(
                course == null
                    ? const []
                    : WaterOutward.candidates(
                        course,
                        start: request.start,
                        meters: request.distanceMeters / 2,
                        bearingDegrees: request.bearingDegrees,
                      ),
                forest == null
                    ? const []
                    : ForestOutward.candidates(
                        forest,
                        meters: request.distanceMeters / 2,
                        bearingDegrees: request.bearingDegrees,
                      ),
              );
            }
            if (rings.isEmpty && lines.isEmpty && wayPreferences.any(_needsPlace)) {
              onNotice?.call(
                request.shape == RouteShape.laps
                    ? tr(
                        'In der Nähe gibt es für „{0}“ keine passende Schleife – die Runden beginnen am Start. '
                        'Für Kanal, Fluss und längere Wege passt „{1}“ besser.',
                        [wanted, RouteShape.outAndBack.label],
                      )
                    : tr(
                        'In der Nähe gibt es für „{0}“ keinen Weg, der für {1} km hin und zurück reicht – '
                        'geplant über andere Wege.',
                        [wanted, kilometers],
                      ),
              );
            }
          }
        }
      } on Object {
        // Ohne Overpass: nur die Wegbewertung des Routers – aber nicht still.
        onNotice?.call(
          tr(
            'Die Wegdaten für „{0}“ sind gerade nicht erreichbar – geplant nur mit der Wegbewertung des Routers. '
            '„Neu würfeln“ versucht es später noch einmal.',
            [wanted],
          ),
        );
      }
    }
    // Hundewiese (Spazieren): eine Wiese in der Nähe wird fester Wegpunkt der Runde.
    if (features != null &&
        request.preferences.contains(RoutePreference.dogPark) &&
        request.discipline == RouteDiscipline.walk &&
        request.shape.repeats) {
      onNotice?.call(tr('Die Hundewiese berücksichtigt der Planer bei „{0}“ nicht.', [request.shape.label]));
    } else if (features != null &&
        request.preferences.contains(RoutePreference.dogPark) &&
        request.discipline == RouteDiscipline.walk) {
      onProgress?.call(tr('Hundewiesen werden gesucht …'));
      try {
        dogParks = (await features!.features(area.center, area.radius, {
          RoutePreference.dogPark,
        }, discipline: request.discipline)).attractors;
        if (dogParks.isEmpty) onNotice?.call(tr('In der Nähe ist keine Hundewiese eingetragen – geplant ohne.'));
      } on Object {
        onNotice?.call(tr('Hundewiesen sind gerade nicht abrufbar – geplant ohne.'));
      }
    }
    // Anteil der Strecke, der wirklich am Wasser bzw. im Wald verläuft; ohne Flächen und Linien: nahe passenden Wegen.
    double? wishShare(List<GeoPoint> points) {
      if (attractors.isEmpty) return null;
      if ((course == null || !course.hasWater) && forest == null) {
        return PreferenceSnapper.coverage(points, attractors);
      }
      return RouteShare.where(
        points,
        (point) => (course?.isNear(point) ?? false) || (forest?.contains(point) ?? false),
      );
    }

    final result = <PlannedRoute>[];
    Object? lastError;
    final repeater = RouteRepeater(backend);
    for (final variant in variants) {
      if (isCancelled?.call() ?? false) break;
      onProgress?.call(
        tr('{0} wird berechnet …', [
          request.shape.repeats ? tr('Vorschlag {0}', [variant.index + 1]) : variant.label,
        ]),
      );
      try {
        RoutedPath? found;
        RouteLaps? laps;
        Object? failure;
        try {
          if (request.shape.repeats) {
            final repeated = await _repeated(
              repeater,
              request,
              variant,
              seed: seed,
              rings: rings,
              lines: lines,
              attractors: attractors,
              wishShare: wishShare,
              onProgress: onProgress,
            );
            found = repeated?.path;
            laps = repeated?.laps;
          } else {
            found = await _variant(
              request,
              variant,
              seed: seed,
              attractors: attractors,
              dogParks: dogParks,
              plans: _plans(shores, woods, variant: variant, seed: seed),
              wishShare: wishShare,
              onProgress: onProgress,
            );
          }
        } on RoutingUnavailable catch (error) {
          failure = error;
        } on NoRouteFound catch (error) {
          failure = error;
        }
        // Rundweg: Liefern Valhalla und BRouter nichts, hilft openrouteservice (falls im Worker eingerichtet).
        if (found == null && roundTrips != null && request.shape == RouteShape.loop) {
          onProgress?.call(tr('{0}: Ausweich über openrouteservice …', [variant.label]));
          found = await _roundTrip(request, variant, seed: seed);
        } else if (failure != null) {
          throw failure;
        }
        if (found == null) continue;
        var withElevation = found;
        if (!found.hasElevation) {
          try {
            withElevation = await _fillElevation(found);
          } on RoutingUnavailable {
            // Höhendienst gestört: Vorschlag ohne Höhenprofil zeigen statt gar keinen.
          }
        }
        // Nahezu gleiche Strecke wie ein schon gefundener Vorschlag: weglassen.
        if (result.any((other) => _similar(other.points, withElevation.points))) continue;
        final route = PlannedRoute(
          id: _newID(),
          username: username,
          name: PlannedRoute.suggestedName(request, variant, withElevation.distanceMeters, laps: laps),
          request: request,
          variant: variant,
          points: PlannedRoute.storable(withElevation.points),
          engine: withElevation.engine,
          createdAt: _now(),
          runThresholdPace: runThresholdPace,
          preferenceShare: wishShare(withElevation.points),
          laps: laps,
        );
        result.add(route);
        // Jeder Vorschlag sofort, nicht erst wenn alle fertig sind.
        onRoute?.call(route);
      } on RoutingUnavailable catch (error) {
        lastError = error;
      } on NoRouteFound catch (error) {
        lastError = error;
      }
    }
    if (result.isEmpty) {
      if (lastError is RoutingUnavailable) throw lastError;
      throw NoRouteFound(
        lastError == null
            ? tr('Keine Route gefunden.')
            : tr('Keine Route gefunden. Versuche einen anderen Startpunkt oder eine andere Distanz.'),
      );
    }
    return result;
  }

  /// Wo nach passenden Wegen gesucht wird: um die erwartete Strecke herum.
  static ({GeoPoint center, double radius}) searchArea(RouteRequest request) {
    final distance = request.distanceMeters;
    final (center, radius) = switch (request.shape) {
      // Am Kanal hin und zurück reicht fast bis zur halben Distanz.
      RouteShape.loop when request.preferences.contains(RoutePreference.water) => (request.start, distance * 0.42),
      RouteShape.loop => (request.start, distance / (2 * math.pi) * 2.3),
      RouteShape.laps => (request.start, distance * 0.35),
      RouteShape.outAndBack => (request.start, distance * 0.47),
      RouteShape.toDestination => (
        Geo.midpoint(request.start, request.destination!),
        math.max(Geo.distance(request.start, request.destination!) / 2, distance / 3) * 1.2,
      ),
      RouteShape.direction => (
        Geo.destination(request.start, request.bearingDegrees ?? 0, distance / 2.5),
        distance / 2.5,
      ),
      RouteShape.drawn => (request.start, distance / 2),
    };
    return (center: center, radius: radius.clamp(800.0, OverpassFormat.maxRadius));
  }

  /// Ufer- bzw. Waldrunden für [variant], die erste zuerst, danach Ersatz: Jede Variante und jedes „Neu würfeln“
  /// beginnt mit der nächsten der gefundenen. Mit beiden Wünschen wechseln sich Wasser und Wald ab.
  static List<_NatureLoop> _plans(
    List<WaterLoop> shores,
    List<ForestLoop> woods, {
    required RouteVariant variant,
    required int seed,
  }) {
    final options = [
      for (var index = 0; index < math.max(shores.length, woods.length); index++) ...[
        if (index < shores.length) _NatureLoop.water(shores[index]),
        if (index < woods.length) _NatureLoop.forest(woods[index]),
      ],
    ];
    if (options.isEmpty) return options;
    final count = RouteVariant.values.length;
    final turn = variant.index + seed * count;
    return [
      for (var step = 0; step < math.min(2, options.length); step++)
        // Der Ersatz ist eine Runde, mit der keine andere Variante beginnt; sind alle durch, dieselbe andersherum.
        options[(turn + step * count) % options.length]..reversed = (turn ~/ options.length).isOdd,
    ];
  }

  static bool _needsPlace(RoutePreference preference) =>
      preference == RoutePreference.nature || preference == RoutePreference.water;

  /// Abwechselnd aus beiden Listen, die erste zuerst.
  static List<T> _alternate<T>(List<T> first, List<T> second) => [
    for (var index = 0; index < math.max(first.length, second.length); index++) ...[
      if (index < first.length) first[index],
      if (index < second.length) second[index],
    ],
  ];

  /// „Runden“ und „Hin & zurück“. Jede Variante und jedes „Neu würfeln“ beginnt mit der nächsten Schleife bzw. dem
  /// nächsten Hinweg; ohne Wald und Wasser geht es ab dem Start in eine gewürfelte oder die gewählte Richtung.
  Future<RepeatedPath?> _repeated(
    RouteRepeater repeater,
    RouteRequest request,
    RouteVariant variant, {
    required int seed,
    required List<LapRing> rings,
    required List<OutwardLine> lines,
    required List<GeoPoint> attractors,
    double? Function(List<GeoPoint> points)? wishShare,
    void Function(String message)? onProgress,
  }) async {
    // Hügel sucht hier niemand: Die Vorschläge unterscheiden sich im Ort, nicht im Charakter.
    const character = RouteVariant.balanced;
    final turn = variant.index + seed * RouteVariant.values.length;
    final bearing = RouteWaypointPlanner.bearingFor(seed: seed, variant: variant, preferred: request.bearingDegrees);
    List<T> from<T>(List<T> options) => [
      for (var step = 0; step < math.min(3, options.length); step++) options[(turn + step) % options.length],
    ];
    if (request.shape == RouteShape.laps) {
      // Ohne Vorlage: je Variante eine Runde mehr (kürzere Runden).
      final count = (request.distanceMeters / (request.discipline.isBike ? 12000 : 5000)).round().clamp(2, 6);
      return repeater.laps(
        request,
        character,
        rings.isNotEmpty
            ? from(rings)
            : [
                LapRing.around(
                  request.start,
                  lapMeters: request.distanceMeters / (count + variant.index),
                  bearingDegrees: bearing,
                  seed: turn,
                ),
              ],
        wishShare: wishShare,
        onAttempt: (attempt) => onProgress?.call(tr('Runden werden angepasst ({0}) …', [attempt])),
      );
    }
    final straight = request.distanceMeters / 2 / RouteWaypointPlanner.roadFactor * 1.1;
    OutwardLine ahead(double degrees) => OutwardLine(
      PreferenceSnapper.snap(
        RouteWaypointPlanner.direction(
          start: request.start,
          geometricLength: straight,
          bearingDegrees: degrees % 360,
          seed: turn,
        ),
        attractors,
        maxShift: straight * 0.12,
      ),
      expectedShare: 0,
    );
    return repeater.outAndBack(
      request,
      character,
      lines.isNotEmpty ? from(lines) : [ahead(bearing), ahead(bearing + 40)],
      wishShare: wishShare,
    );
  }

  Future<RoutedPath?> _variant(
    RouteRequest request,
    RouteVariant variant, {
    required int seed,
    required List<GeoPoint> attractors,
    List<GeoPoint> dogParks = const [],
    List<_NatureLoop> plans = const [],
    double? Function(List<GeoPoint> points)? wishShare,
    void Function(String message)? onProgress,
  }) async {
    if (request.isDirect) {
      return _direct(request, variant, attractors: attractors, dogParks: dogParks);
    }
    final variantSeed = seed * 31 + variant.index;
    var bearing = RouteWaypointPlanner.bearingFor(
      seed: seed,
      variant: variant,
      preferred: request.shape == RouteShape.loop ? request.bearingDegrees : null,
    );
    if (request.shape == RouteShape.direction) {
      bearing = (request.bearingDegrees! + (variant.index - 1) * 12 + 360) % 360;
    }
    final target = request.distanceMeters;
    var plan = plans.firstOrNull;
    final initial = RouteWaypointPlanner.initialLength(request);
    var length = initial;
    RoutedPath? best;
    var bestScore = double.infinity;
    // Klammer für die Interpolation: beste zu kurze und beste zu lange Antwort (Größe, Länge).
    (double, double)? below;
    (double, double)? above;
    final wantsElevation = request.elevationGainMeters != null;
    final nature = BRouterFormat.prefersNature(variant, request.preferences);
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (plan != null && attempt == planAttempts && plans.length > 1 && !_close(best, target)) plan = plans[1];
      if (attempt > 0) {
        onProgress?.call(tr('{0}: Distanz wird angepasst ({1}/{2}) …', [variant.label, attempt, maxAttempts - 1]));
      }
      var waypoints = switch (request.shape) {
        _ when plan != null => plan.next(target),
        RouteShape.loop => RouteWaypointPlanner.loop(
          start: request.start,
          geometricLength: length,
          bearingDegrees: bearing,
          seed: variantSeed + attempt,
          points: attractors.isEmpty ? 3 : 4,
        ),
        RouteShape.toDestination => RouteWaypointPlanner.toDestination(
          start: request.start,
          destination: request.destination!,
          geometricLength: length,
          side: variant == RouteVariant.hilly ? -1 : 1,
        ),
        // Runden und Hin & zurück baut [_repeated].
        RouteShape.direction ||
        RouteShape.drawn ||
        RouteShape.laps ||
        RouteShape.outAndBack => RouteWaypointPlanner.direction(
          start: request.start,
          geometricLength: length,
          bearingDegrees: bearing,
          seed: variantSeed + attempt,
        ),
      };
      if (attractors.isNotEmpty && plan == null) {
        // Wegpunkte auf passende Wege ziehen; nicht zu weit, sonst stimmt die Form nicht mehr.
        final shift = switch (request.shape) {
          RouteShape.loop => length / (2 * math.pi) * 0.45,
          _ => length * 0.12,
        };
        waypoints = PreferenceSnapper.snap(waypoints, attractors, maxShift: shift);
      }
      if (dogParks.isNotEmpty) waypoints = PreferenceSnapper.force(waypoints, dogParks);
      RoutedPath path;
      try {
        path = await backend.route(
          waypoints,
          discipline: request.discipline,
          variant: variant,
          elevationGain: request.elevationGainMeters,
          distanceMeters: target,
          preferences: request.preferences,
        );
      } on NoRouteFound {
        // Wegpunkt lag z. B. im Wasser: etwas gedreht (am Ufer: selbes Ufer oder etwas kürzer) noch einmal.
        bearing = (bearing + 35) % 360;
        plan?.stayOnBank();
        continue;
      }
      // Das andere Ufer war nur mit großem Umweg zu erreichen: beim nächsten Versuch am selben Ufer zurück.
      final detoured = plan != null && path.distanceMeters > Geo.length(waypoints) * 1.6;
      path = _withoutSpurs(path, maxArm: plan?.maxSpur ?? double.infinity, keep: dogParks);
      // Offenes Ziel: Endpunkt ist frei – lange Strecken exakt auf die Wunschdistanz kürzen.
      final open = request.shape == RouteShape.direction;
      if (open && path.distanceMeters >= target) {
        final trimmed = RouteTrim.truncate(path.points, target * path.distanceMeters / Geo.length(path.points));
        path = RoutedPath(points: trimmed, distanceMeters: target, engine: path.engine);
      }
      // Bei Höhen-Vorgabe zählt die Höhe schon bei der Auswahl.
      if (wantsElevation && !path.hasElevation) {
        try {
          path = await _fillElevation(path);
        } on RoutingUnavailable {
          // Ohne Höhen weiter; bewertet wird dann nur die Distanz.
        }
      }
      final stats = RouteStats.of(path.points);
      var score = RouteScore.of(
        request: request,
        variant: variant,
        stats: RouteStats(
          distanceMeters: path.distanceMeters,
          ascentMeters: stats.ascentMeters,
          descentMeters: stats.descentMeters,
          minElevation: stats.minElevation,
          maxElevation: stats.maxElevation,
        ),
        // Am Kanal hin und zurück ist gewollt.
        overlap: RouteScore.overlap(path.points) * (plan?.overlapWeight ?? 1),
      );
      final share = wishShare?.call(path.points);
      // Wald und Wasser sind der Wunsch: 20 % mehr davon wiegen gut 4 % Distanz auf.
      if (share != null) score -= share * 0.35;
      // Deutlich weniger Wald oder Wasser als geplant: weitersuchen, auch wenn die Distanz stimmt.
      final wishMissed = plan != null && share != null && share < plan.expectedShare * 0.6;
      // Natur-Wunsch, aber die Antwort kam von Valhalla (BRouter gerade gebremst): Valhalla kennt Wald und Wasser nicht
      // und führt oft über Straßen daneben. So zählt sie wie 5 % Distanzfehler und beendet die Suche nicht sofort –
      // spätestens nach drei Versuchen genügt sie, damit ein gestörter BRouter die Planung nicht ausbremst.
      final natureMissed = nature && path.engine == ValhallaFormat.engineName;
      if (natureMissed) score += 0.05;
      if (score < bestScore) {
        best = path;
        bestScore = score;
      }
      final elevationOK = switch (request.elevationGainMeters) {
        final targetGain? when stats.hasElevation && variant == RouteVariant.hilly =>
          (stats.ascentMeters - targetGain).abs() <= math.max(targetGain * 0.25, 30),
        _ => true,
      };
      if (request.withinTolerance(path.distanceMeters) &&
          elevationOK &&
          !wishMissed &&
          (!natureMissed || attempt >= 2)) {
        break;
      }
      // Direkt zum Ziel ist schon zu lang: kürzer geht nicht.
      if (waypoints.length == 2 && path.distanceMeters > target) break;
      if (plan != null) {
        plan.learn(waypoints, path.distanceMeters);
        if (detoured || wishMissed) plan.stayOnBank();
        // Ein guter Treffer genügt: Jede weitere Anfrage dauert bei ausgelastetem Router mehrere Sekunden.
        if (attempt >= planAttempts && _close(best, target)) break;
        continue;
      }
      final routed = path.distanceMeters;
      if (routed < target) {
        if (below == null || routed > below.$2) below = (length, routed);
      } else if (above == null || routed < above.$2) {
        above = (length, routed);
      }
      length = RouteSizing.next(
        length: length,
        routed: routed,
        target: target,
        below: below,
        above: above,
        // Offene Ziele lieber etwas zu lang planen: der Rest wird gekürzt.
        overshoot: open ? 1.06 : 1,
      ).clamp(initial * 0.3, initial * 3);
    }
    return best;
  }

  /// Versuche mit der ersten Ufer- oder Waldrunde, bevor die zweite an die Reihe kommt.
  static const planAttempts = 3;

  /// Bis auf 4 % an der Wunschdistanz.
  static bool _close(RoutedPath? path, double target) =>
      path != null && (path.distanceMeters - target).abs() <= target * 0.04;

  /// Strecke ohne Stichwege; die Länge schrumpft im gleichen Verhältnis wie die Linie.
  static RoutedPath _withoutSpurs(RoutedPath path, {double maxArm = double.infinity, List<GeoPoint> keep = const []}) {
    final points = RouteSpurs.remove(path.points, maxArm: maxArm, keep: keep);
    if (points.length == path.points.length) return path;
    return RoutedPath(
      points: points,
      distanceMeters: path.distanceMeters * Geo.length(points) / Geo.length(path.points),
      engine: path.engine,
    );
  }

  /// Zum Ziel ohne Wunschdistanz: eine Anfrage je Variante; die Varianten unterscheiden sich nur in der Gewichtung
  /// des Routers (lauffreundlich, hügelig, im Grünen). Mit gewählten Wegarten führt ein Zwischenpunkt über einen
  /// passenden Weg nahe der Mitte, sofern der höchstens 20 % der Luftlinie abseits liegt.
  Future<RoutedPath?> _direct(
    RouteRequest request,
    RouteVariant variant, {
    required List<GeoPoint> attractors,
    required List<GeoPoint> dogParks,
  }) async {
    final start = request.start;
    final destination = request.destination!;
    var waypoints = [start, destination];
    if (attractors.isNotEmpty) {
      final middle = Geo.midpoint(start, destination);
      final snapped = PreferenceSnapper.snap(
        [start, middle, destination],
        attractors,
        maxShift: Geo.distance(start, destination) * 0.2,
      );
      if (snapped[1] != middle) waypoints = snapped;
    }
    if (dogParks.isNotEmpty) waypoints = PreferenceSnapper.force(waypoints, dogParks);
    try {
      final path = await backend.route(
        waypoints,
        discipline: request.discipline,
        variant: variant,
        elevationGain: request.elevationGainMeters,
        preferences: request.preferences,
      );
      return _withoutSpurs(path, keep: dogParks);
    } on NoRouteFound {
      // Zwischenpunkt lag ungünstig: direkt versuchen.
      if (waypoints.length == 2) rethrow;
      return backend.route(
        [start, destination],
        discipline: request.discipline,
        variant: variant,
        elevationGain: request.elevationGainMeters,
        preferences: request.preferences,
      );
    }
  }

  /// Rundweg vom Ausweich-Dienst; dessen Länge wird bis zu dreimal proportional nachgeführt.
  Future<RoutedPath?> _roundTrip(RouteRequest request, RouteVariant variant, {required int seed}) async {
    final target = request.distanceMeters;
    var length = target;
    RoutedPath? best;
    for (var attempt = 0; attempt < 3; attempt++) {
      final path = await roundTrips!.roundTrip(
        request.start,
        discipline: request.discipline,
        lengthMeters: length,
        seed: seed * 31 + variant.index * 7 + attempt,
      );
      if (best == null || (path.distanceMeters - target).abs() < (best.distanceMeters - target).abs()) best = path;
      if (request.withinTolerance(path.distanceMeters) || path.distanceMeters <= 0) break;
      length = (length * target / path.distanceMeters).clamp(target * 0.5, target * 1.5);
    }
    return best;
  }

  /// Höhen für höchstens [elevationSamples] Punkte holen und dazwischen über die Strecke interpolieren.
  Future<RoutedPath> _fillElevation(RoutedPath path) async {
    final points = path.points;
    final indices = _sampleIndices(points.length, elevationSamples);
    final heights = await backend.elevations([for (final index in indices) points[index]]);
    return RoutedPath(
      points: ElevationFill.interpolate(points, indices, heights),
      distanceMeters: path.distanceMeters,
      engine: path.engine,
    );
  }

  static List<int> _sampleIndices(int count, int max) {
    if (count <= max) return [for (var index = 0; index < count; index++) index];
    final step = (count - 1) / (max - 1);
    return {for (var index = 0; index < max; index++) (index * step).round()}.toList();
  }

  /// Gleich, wenn sich die Strecken zu über 85 % decken (Raster wie [RouteScore.overlap]).
  static bool _similar(List<GeoPoint> a, List<GeoPoint> b) {
    Set<(int, int)> cells(List<GeoPoint> points) => {
      for (final point in Geo.thin(points, 600)) ((point.latitude * 2000).floor(), (point.longitude * 1300).floor()),
    };
    final first = cells(a);
    final second = cells(b);
    if (first.isEmpty || second.isEmpty) return false;
    final shared = first.intersection(second).length;
    return shared / math.min(first.length, second.length) > 0.85;
  }
}

/// Geplante Ufer- oder Waldrunde für eine Variante. Die Wegpunkte rasten auf Wege im Wald bzw. am Ufer ein, ihre Länge
/// springt deshalb: Statt die Größe nachzuführen, wählt [next] unter allen Größen die, deren Luftlinie mal gemessenem
/// Umweg am nächsten an der Wunschdistanz liegt.
final class _NatureLoop {
  _NatureLoop.water(WaterLoop loop) : _water = loop, _forest = null;
  _NatureLoop.forest(ForestLoop loop) : _water = null, _forest = loop;

  final WaterLoop? _water;
  final ForestLoop? _forest;
  bool reversed = false;
  final Set<String> _tried = {};
  final List<(double straight, double factor)> _measured = [];
  Map<String, List<GeoPoint>>? _sizes;
  double? _sizedFor;

  double get expectedShare => _water?.expectedShare ?? _forest!.expectedShare;

  /// Am Ufer hin und zurück: nur kurze Stiche entfernen, nicht den Rückweg.
  double get maxSpur => _water == null ? double.infinity : 400;
  double get overlapWeight => _water == null ? 1 : 0.1;

  /// Umweg gegenüber der Luftlinie bei [straight] Metern: von der Messung mit der ähnlichsten Größe, sonst geschätzt.
  double _factor(double straight) => _measured.isEmpty
      ? (_water == null ? ForestLoop.roadFactor : WaterLoop.roadFactor)
      : _measured.reduce((a, b) => (a.$1 - straight).abs() < (b.$1 - straight).abs() ? a : b).$2;

  /// Wegpunkte für den nächsten Versuch, jede Auswahl höchstens einmal (solange es noch andere gibt).
  List<GeoPoint> next(double target) {
    if (_sizes == null || _sizedFor != target) {
      _sizedFor = target;
      _sizes = {
        for (var share = 0.4; share <= 1.5; share += 0.02)
          if (_water?.waypoints(target * share) ?? _forest!.waypoints(target * share) case final points
              when points.length >= 3)
            Geo.encodePolyline(points): points,
      };
    }
    double error(List<GeoPoint> points) {
      final straight = Geo.length(points);
      return (straight * _factor(straight) - target).abs();
    }

    final open = _sizes!.entries.where((entry) => !_tried.contains(entry.key)).toList();
    final choice = (open.isEmpty ? _sizes!.entries : open).reduce((a, b) => error(a.value) <= error(b.value) ? a : b);
    _tried.add(choice.key);
    return reversed ? choice.value.reversed.toList() : choice.value;
  }

  void learn(List<GeoPoint> waypoints, double routedMeters) {
    final straight = Geo.length(waypoints);
    if (straight > 0) _measured.add((straight, (routedMeters / straight).clamp(0.6, 2.5)));
  }

  /// Am Ufer: auf derselben Seite zurück.
  void stayOnBank() {
    final water = _water;
    if (water == null || !water.returnsOnOtherBank) return;
    water.stayOnBank();
    _sizes = null;
    _measured.clear();
  }
}

/// Nächste Größe der Wegpunkte: Liegen schon eine zu kurze und eine zu lange Antwort vor, linear dazwischen
/// interpoliert (Sekantenverfahren), sonst proportional nachgeführt.
abstract final class RouteSizing {
  static double next({
    required double length,
    required double routed,
    required double target,
    (double, double)? below,
    (double, double)? above,
    double overshoot = 1,
  }) {
    final goal = target * overshoot;
    if (below != null && above != null && above.$2 > below.$2) {
      final t = (goal - below.$2) / (above.$2 - below.$2);
      return below.$1 + (above.$1 - below.$1) * t.clamp(0.05, 0.95);
    }
    return RouteWaypointPlanner.rescale(geometricLength: length, routedMeters: routed, targetMeters: goal);
  }
}

/// Höhen von Stützpunkten linear über die Strecke auf alle Punkte verteilen.
abstract final class ElevationFill {
  static List<GeoPoint> interpolate(List<GeoPoint> points, List<int> indices, List<double?> heights) {
    final known = <(int, double)>[
      for (final (position, index) in indices.indexed)
        if (position < heights.length && heights[position] != null) (index, heights[position]!),
    ];
    if (known.isEmpty) return points;
    final cumulative = Geo.cumulative(points);
    final result = <GeoPoint>[];
    var cursor = 0;
    for (var index = 0; index < points.length; index++) {
      while (cursor + 1 < known.length && known[cursor + 1].$1 <= index) {
        cursor++;
      }
      final (leftIndex, leftHeight) = known[cursor];
      double elevation;
      if (index <= leftIndex || cursor + 1 >= known.length) {
        elevation = leftHeight;
      } else {
        final (rightIndex, rightHeight) = known[cursor + 1];
        final span = cumulative[rightIndex] - cumulative[leftIndex];
        final t = span <= 0 ? 0.0 : (cumulative[index] - cumulative[leftIndex]) / span;
        elevation = leftHeight + (rightHeight - leftHeight) * t;
      }
      result.add(points[index].withElevation(elevation));
    }
    return result;
  }
}

/// Einstellungen des Routenplaners (Schlüssel `coach.routePlanner`): letzte Vorgaben und das optionale Gebiete-Modul.
final class RoutePlannerSettings {
  RoutePlannerSettings({
    this.explorationEnabled = false,
    this.discipline = RouteDiscipline.run,
    this.shape = RouteShape.loop,
    this.distanceKilometers = 10,
    this.elevationGain,
    Set<RoutePreference>? preferences,
    this.directToDestination = false,
    this.classicMap = false,
  }) : preferences = preferences ?? {};

  /// Gebiete und Erkundungskarte (standardmäßig aus, wie ausblendbare Bereiche).
  bool explorationEnabled;
  RouteDiscipline discipline;
  RouteShape shape;
  double distanceKilometers;
  int? elevationGain;
  Set<RoutePreference> preferences;

  /// „Zum Ziel“ ohne Wunschdistanz (direkt).
  bool directToDestination;

  /// Bisherige Karte statt der hellen Straßenkarte (Planer, freies Planen, Routendetails).
  bool classicMap;

  Map<String, Object?> toJson() => {
    'explorationEnabled': explorationEnabled,
    'discipline': discipline.rawValue,
    'shape': shape.rawValue,
    'distanceKilometers': distanceKilometers,
    'elevationGain': ?elevationGain,
    'preferences': [
      for (final preference in RoutePreference.values)
        if (preferences.contains(preference)) preference.rawValue,
    ],
    if (directToDestination) 'directToDestination': true,
    if (classicMap) 'classicMap': true,
  };

  static RoutePlannerSettings? fromJson(Object? json) {
    if (json is! Map) return null;
    final distance = json['distanceKilometers'];
    final gain = json['elevationGain'];
    return RoutePlannerSettings(
      explorationEnabled: json['explorationEnabled'] == true,
      discipline: enumFromRaw(RouteDiscipline.values, json['discipline']) ?? RouteDiscipline.run,
      shape: enumFromRaw(RouteShape.generated, json['shape']) ?? RouteShape.loop,
      distanceKilometers: distance is num && distance > 0 ? distance.toDouble() : 10,
      elevationGain: gain is num ? gain.toInt() : null,
      preferences: {...enumListFromRaw(RoutePreference.values, json['preferences'])},
      directToDestination: json['directToDestination'] == true,
      classicMap: json['classicMap'] == true,
    );
  }
}
