// Werkzeuge des Routenplaners (neu in AIronLudi): Wegarten aus OpenStreetMap (Overpass), Wegpunkte auf passende
// Wege ziehen, Richtungspfeile, Strecke kürzen und frei gezeichnete Routen.
import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../units/units.dart';
import 'geo.dart';
import 'route_planning.dart';
import 'routing_formats.dart';

/// Punkte auf Wegen der gewünschten Art und – bei „Am Wasser“ – die Gewässer selbst.
final class RouteFeatures {
  const RouteFeatures(this.attractors, {this.water = const [], this.forest = const []});

  static const empty = RouteFeatures([]);

  /// Knoten auf passenden Wegen (ausgedünnt).
  final List<GeoPoint> attractors;

  /// Mittellinien von Kanälen und Flüssen, Uferlinien von Seen und Flüssen (für „nicht übers Wasser springen“).
  final List<List<GeoPoint>> water;

  /// Waldflächen, je Fläche alle Linien ihres Randes (Außen- und Innenringe, auch in Stücken).
  final List<List<List<GeoPoint>>> forest;
}

/// Liefert Punkte auf Wegen der gewünschten Art (Wald, Wasser, Radwege) rund um einen Ort.
abstract interface class RouteFeatureSource {
  /// Leer, wenn nichts gefunden wurde; wirft [RoutingUnavailable], wenn der Dienst gestört ist (dann routet der
  /// Planer ohne).
  Future<RouteFeatures> features(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  });
}

/// Overpass-API (`overpass-api.de`, ohne Schlüssel): Abfrage und Antwort.
abstract final class OverpassFormat {
  /// Hauptserver und öffentliche Spiegel (gleiche Abfragesprache); fällt einer aus, fragt die App den nächsten.
  static final uris = [
    Uri.parse('https://overpass-api.de/api/interpreter'),
    Uri.parse('https://overpass.kumi.systems/api/interpreter'),
    Uri.parse('https://overpass.private.coffee/api/interpreter'),
  ];
  static Uri get uri => uris.first;
  static const engineName = 'Overpass';

  /// Größter Suchradius (größere Abfragen dauern auf dem öffentlichen Server zu lange).
  static const maxRadius = 12000.0;

  /// Höchstzahl gelieferter Wegpunkte (Knoten) je Abfrage. Ohne `qt`: Overpass sortiert dann nach Kennung, die
  /// Auswahl ist über das Gebiet verstreut (mit `qt` wären es die ersten Kacheln – eine Ecke des Gebiets).
  static const maxResults = 16000;

  /// Höchstzahl der Anziehungspunkte nach dem Ausdünnen (einer je [spreadMeters]).
  static const maxAttractors = 4000;
  static const spreadMeters = 80.0;

  /// Wege am Wasser ([shoreQuery]).
  static const waterPaths =
      'path|track|footway|cycleway|bridleway|pedestrian|service|living_street|residential|unclassified';

  /// Kleine Gewässer zählen nicht als „am Wasser“ (Teiche, Becken, Brunnen, Gräben).
  static const smallWater = 'pond|basin|wastewater|reflecting_pool|fountain|swimming_pool|ditch|drain|moat';

  /// Braucht die Auswahl überhaupt Punkte aus OSM? Asphalt beim Laufen regelt allein die Wegbewertung.
  static bool needed(Set<RoutePreference> preferences, RouteDiscipline discipline) =>
      preferences.contains(RoutePreference.nature) ||
      preferences.contains(RoutePreference.water) ||
      (preferences.contains(RoutePreference.dogPark) && discipline == RouteDiscipline.walk) ||
      (preferences.contains(RoutePreference.paved) && discipline.isBike);

  /// Overpass-QL: Knoten **auf** passenden Wegen im Umkreis. Bewusst nicht `out center`: Der Mittelpunkt des
  /// umgebenden Rechtecks eines gebogenen Uferwegs liegt oft im Wasser – ein Wegpunkt dort hieße „durch den Kanal“.
  ///
  /// Am Wasser ist das der erste von zwei Schritten ([load]): nur die Gewässer als Linien (`out geom`) –
  /// Kanäle und Flüsse (Mittellinie), Seen und breite Flüsse (Uferlinie, auch als Multipolygon). Die Wege daneben holt
  /// [shoreQuery].
  static String query(
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) {
    final radius = radiusMeters.clamp(500, maxRadius).round();
    final around = '(around:$radius,${center.latitude.toStringAsFixed(5)},${center.longitude.toStringAsFixed(5)})';
    final parts = <String>[];
    var sets = 0;
    final water = preferences.contains(RoutePreference.water);
    if (water) {
      parts.add(
        '(way["waterway"~"^(canal|river)\$"]$around;'
        'way["natural"="water"]["water"!~"^($smallWater)\$"]$around;)->.wa;'
        'relation["natural"="water"]["water"!~"^($smallWater)\$"]$around->.wr;'
        'way(r.wr)$around->.wm;(.wa;.wm;)->.w;',
      );
    }
    if (preferences.contains(RoutePreference.nature)) {
      // Waldflächen (für Runden im Wald, [ForestCourse]); dazu unbefestigte Wald- und Feldwege, Pfade und Parks.
      parts.add(
        '(way["landuse"="forest"]$around;way["natural"="wood"]$around;'
        'relation["landuse"="forest"]$around;relation["natural"="wood"]$around;)->.f;',
      );
      parts.add(
        '(way["highway"~"^(path|track|bridleway)\$"]["surface"!~"^(asphalt|paved|concrete)\$"]$around;'
        'way["leisure"="park"]$around;)->.x$sets;node(w.x$sets)->.n$sets;',
      );
      sets++;
    }
    if (preferences.contains(RoutePreference.paved) && discipline.isBike) {
      parts.add('way["highway"="cycleway"]$around->.x$sets;node(w.x$sets)->.n$sets;');
      sets++;
    }
    if (preferences.contains(RoutePreference.dogPark)) {
      parts.add('way["leisure"="dog_park"]$around->.x$sets;node(w.x$sets)->.n$sets;');
      sets++;
    }
    final union = [for (var index = 0; index < sets; index++) '.n$index;'].join();
    return '$settings${parts.join()}'
        '${sets > 0 ? '($union);out skel $maxResults;' : ''}'
        '${preferences.contains(RoutePreference.nature) ? '.f out geom;' : ''}${water ? '.w out geom;' : ''}';
  }

  /// Kopf jeder Abfrage. Wenig Speicher angemeldet (64 MB statt 512 MB): Unter Last nimmt der Server solche Abfragen
  /// eher an („at capacity“); beide Schritte brauchen auch bei 12 km Umkreis unter 32 MB (gemessen am 5.12.2026).
  static const settings = '[out:json][timeout:25][maxsize:67108864];';

  /// Wie weit ein Knoten höchstens neben einer (vereinfachten) Gewässerlinie liegen darf.
  static const shoreReach = 70;

  /// Gewässerlinien für [shoreQuery] auf diese Genauigkeit vereinfacht (Meter) …
  static const shoreTolerance = 15.0;

  /// … und höchstens so viele Punkte bzw. so viel Uferlinie (die nächste zuerst) – die Dauer wächst mit der Länge.
  static const maxShorePoints = 1000;
  static const maxShoreMeters = 60000.0;

  /// Am Wasser, zweiter Schritt: Knoten begehbarer Wege (ohne Brücken – sonst zöge ein Wegpunkt quer übers Wasser;
  /// Betriebswege an Kanälen sind oft `service`, Uferstraßen `residential`) bis [shoreReach] neben den Gewässern aus
  /// dem ersten Schritt. Die Gewässer gehen als Linienzüge in die Abfrage (`around` mit Koordinaten): Der Abstand zu
  /// einer Menge von Wegen (`around.w`) rechnet der Server so langsam, dass die Abfrage abbricht (gemessen am
  /// 5.12.2026: über 90 s statt 6 s). Null, wenn im Umkreis kein Gewässer liegt.
  static String? shoreQuery(List<List<GeoPoint>> water, GeoPoint center, double radiusMeters) {
    final lines = shoreLines(water, center, radiusMeters);
    if (lines.isEmpty) return null;
    String coordinates(List<GeoPoint> line) =>
        [for (final point in line) '${point.latitude.toStringAsFixed(5)},${point.longitude.toStringAsFixed(5)}']
            .join(',');
    final near = [for (final line in lines) 'node(around:$shoreReach,${coordinates(line)});'].join();
    return '$settings($near)->.s;'
        'way["highway"~"^($waterPaths)\$"][!"bridge"]["service"!~"^(parking_aisle|driveway)\$"](bn.s)->.ws;'
        'node.s(w.ws);out skel $maxResults;';
  }

  static List<List<GeoPoint>> shoreLines(List<List<GeoPoint>> water, GeoPoint center, double radiusMeters) {
    final radius = radiusMeters.clamp(500, maxRadius) + 150;
    // Nur die Teile im Umkreis, das nächste Ufer zuerst. Vorher verdichtet: Ein gerader Kanal hat nach dem
    // Vereinfachen oft nur Punkte kilometerweit links und rechts – er läuft trotzdem am Start vorbei.
    final runs = <(double, List<GeoPoint>)>[];
    for (final line in water.map(_densify)) {
      var run = <GeoPoint>[];
      void close() {
        if (run.length >= 2) {
          runs.add((run.map((point) => Geo.distance(center, point)).reduce(math.min), run));
        }
        run = <GeoPoint>[];
      }

      for (final point in line) {
        if (Geo.distance(center, point) <= radius) {
          run.add(point);
        } else {
          close();
        }
      }
      close();
    }
    runs.sort((a, b) => a.$1.compareTo(b.$1));
    final lines = <List<GeoPoint>>[];
    var meters = 0.0;
    var points = 0;
    for (final (_, run) in runs) {
      final line = Geo.simplify(run, shoreTolerance);
      if (lines.isNotEmpty && (meters > maxShoreMeters || points + line.length > maxShorePoints)) break;
      lines.add(line);
      meters += Geo.length(line);
      points += line.length;
    }
    return lines;
  }

  /// Zwischenpunkte, sodass kein Abschnitt länger als [maxGap] Meter ist.
  static List<GeoPoint> _densify(List<GeoPoint> line, {double maxGap = 200}) {
    if (line.length < 2) return line;
    final result = [line.first];
    for (var index = 1; index < line.length; index++) {
      final (a, b) = (line[index - 1], line[index]);
      final steps = (Geo.distance(a, b) / maxGap).ceil();
      for (var step = 1; step < steps; step++) {
        final share = step / steps;
        result.add(
          GeoPoint(a.latitude + (b.latitude - a.latitude) * share, a.longitude + (b.longitude - a.longitude) * share),
        );
      }
      result.add(b);
    }
    return result;
  }

  /// Lädt die Punkte für [preferences]; [ask] schickt eine Abfrage an Overpass und liest die Antwort ([parse]).
  /// Am Wasser in zwei Schritten: erst die Gewässer (mit allen anderen Wegarten), dann die Wege an deren Ufern.
  static Future<RouteFeatures> load(
    Future<RouteFeatures> Function(String query) ask,
    GeoPoint center,
    double radiusMeters,
    Set<RoutePreference> preferences, {
    RouteDiscipline discipline = RouteDiscipline.run,
  }) async {
    final first = await ask(query(center, radiusMeters, preferences, discipline: discipline));
    if (!preferences.contains(RoutePreference.water)) return first;
    final shore = shoreQuery(first.water, center, radiusMeters);
    if (shore == null) return first;
    return withShore(first, await ask(shore));
  }

  static RouteFeatures withShore(RouteFeatures first, RouteFeatures shore) =>
      RouteFeatures([...shore.attractors, ...first.attractors], water: first.water, forest: first.forest);

  /// Seen und Teiche zählen erst ab dieser Uferlänge als „am Wasser“ – die meisten Teiche sind in OSM nicht als solche
  /// gekennzeichnet, und an einem Teich vorbei ist kein Lauf am Wasser.
  static const minLakeShore = 1200.0;

  /// Kürzere Uferstücke ohne Merkmale (Teile eines Multipolygons) zählen nicht.
  static const minShorePiece = 300.0;

  static List<GeoPoint> _line(Object? geometry) => [
    if (geometry is List<Object?>)
      for (final point in geometry)
        if (point case {'lat': final num latitude, 'lon': final num longitude})
          GeoPoint(latitude.toDouble(), longitude.toDouble()),
  ];

  /// Knoten aus der Antwort, räumlich ausgedünnt (höchstens einer je [spreadMeters]); Gewässer als Linien, Wald als
  /// Flächen.
  static RouteFeatures parse(Object? json) {
    if (json is! Map) throw RoutingUnavailable(tr('Antwort von Overpass unlesbar.'));
    // Abbruch auf dem Server (Zeit oder Speicher überschritten) kommt mit Status 200 und leerer oder halber Liste –
    // das ist kein „hier gibt es nichts“, sondern ein Fehler (nächster Server, nicht zwischenspeichern).
    if (json['remark'] case final String remark when remark.contains('runtime error')) {
      throw RoutingUnavailable(tr('Overpass hat die Abfrage abgebrochen.'), detail: remark);
    }
    final elements = json['elements'];
    if (elements is! List) return RouteFeatures.empty;
    final points = <GeoPoint>[];
    final water = <List<GeoPoint>>[];
    final forest = <List<List<GeoPoint>>>[];
    for (final element in elements) {
      if (element case {'center': {'lat': final num latitude, 'lon': final num longitude}}) {
        points.add(GeoPoint(latitude.toDouble(), longitude.toDouble()));
      } else if (element case {'lat': final num latitude, 'lon': final num longitude}) {
        points.add(GeoPoint(latitude.toDouble(), longitude.toDouble()));
      } else if (element is Map) {
        final tags = element['tags'] is Map ? element['tags'] as Map : const <String, Object?>{};
        final isForest = tags['landuse'] == 'forest' || tags['natural'] == 'wood';
        final members = element['members'];
        final lines = [
          _line(element['geometry']),
          if (members is List<Object?>)
            for (final member in members)
              if (member is Map) _line(member['geometry']),
        ].where((line) => line.length >= 2);
        if (isForest) {
          if (lines.isNotEmpty) forest.add([for (final line in lines) Geo.simplify(line, 10)]);
          continue;
        }
        for (final line in lines) {
          final shortest = tags['waterway'] != null
              ? 0
              : tags['natural'] == 'water'
              ? minLakeShore
              : minShorePiece;
          if (Geo.length(line) < shortest) continue;
          // Auf 10 m vereinfacht: genau genug für „überquert das Wasser?“, deutlich weniger Punkte.
          water.add(Geo.simplify(line, 10));
        }
      }
    }
    return RouteFeatures(spread(points), water: water, forest: forest);
  }

  /// Ein Punkt je Rasterzelle von [cellMeters], höchstens [max] (gleichmäßig über die Liste).
  static List<GeoPoint> spread(List<GeoPoint> points, {double cellMeters = spreadMeters, int max = maxAttractors}) {
    if (points.isEmpty) return const [];
    final origin = points.first;
    final cosLat = math.cos(origin.latitude * math.pi / 180);
    final seen = <(int, int)>{};
    final result = <GeoPoint>[];
    for (final point in points) {
      final cell = (
        ((point.longitude - origin.longitude) * math.pi / 180 * Geo.earthRadius * cosLat / cellMeters).floor(),
        ((point.latitude - origin.latitude) * math.pi / 180 * Geo.earthRadius / cellMeters).floor(),
      );
      if (seen.add(cell)) result.add(point);
    }
    return Geo.thin(result, max);
  }
}

/// Zieht Wegpunkte auf Wege der gewünschten Art und misst, wie viel der Strecke dort verläuft.
abstract final class PreferenceSnapper {
  /// Ersetzt jeden Zwischenpunkt durch den nächsten Anziehungspunkt, wenn dieser höchstens [maxShift] entfernt
  /// liegt; jeder Anziehungspunkt wird nur einmal verwendet. Start und Ende bleiben.
  static List<GeoPoint> snap(List<GeoPoint> waypoints, List<GeoPoint> attractors, {required double maxShift}) {
    if (attractors.isEmpty || waypoints.length < 3) return waypoints;
    final used = <int>{};
    final result = [waypoints.first];
    for (var index = 1; index < waypoints.length - 1; index++) {
      final point = waypoints[index];
      var best = -1;
      var bestDistance = maxShift;
      for (final (candidate, attractor) in attractors.indexed) {
        if (used.contains(candidate)) continue;
        final distance = Geo.distance(point, attractor);
        if (distance <= bestDistance) {
          best = candidate;
          bestDistance = distance;
        }
      }
      if (best >= 0) {
        used.add(best);
        result.add(attractors[best]);
      } else {
        result.add(point);
      }
    }
    return result..add(waypoints.last);
  }

  /// Den Zwischenpunkt, der einem der [targets] am nächsten liegt, durch diesen ersetzen (z. B. Hundewiese als fester
  /// Wegpunkt). Ohne Zwischenpunkt wird einer eingefügt.
  static List<GeoPoint> force(List<GeoPoint> waypoints, List<GeoPoint> targets) {
    if (targets.isEmpty || waypoints.length < 2) return waypoints;
    if (waypoints.length == 2) {
      final middle = Geo.midpoint(waypoints.first, waypoints.last);
      final target = targets.reduce((a, b) => Geo.distance(a, middle) <= Geo.distance(b, middle) ? a : b);
      return [waypoints.first, target, waypoints.last];
    }
    var bestIndex = 1;
    var bestTarget = targets.first;
    var bestDistance = double.infinity;
    for (var index = 1; index < waypoints.length - 1; index++) {
      for (final target in targets) {
        final distance = Geo.distance(waypoints[index], target);
        if (distance < bestDistance) {
          bestDistance = distance;
          bestIndex = index;
          bestTarget = target;
        }
      }
    }
    return [...waypoints]..[bestIndex] = bestTarget;
  }

  /// Anteil der Strecke (0…1), der höchstens [radius] neben einem Anziehungspunkt liegt (alle 100 m gemessen).
  static double coverage(List<GeoPoint> route, List<GeoPoint> attractors, {double radius = 150}) {
    if (route.length < 2 || attractors.isEmpty) return 0;
    // Raster mit Zellen von [radius] für schnelle Nachbarsuche.
    final origin = route.first;
    final cosLat = math.cos(origin.latitude * math.pi / 180);
    (int, int) cell(GeoPoint point) => (
      ((point.longitude - origin.longitude) * math.pi / 180 * Geo.earthRadius * cosLat / radius).floor(),
      ((point.latitude - origin.latitude) * math.pi / 180 * Geo.earthRadius / radius).floor(),
    );
    final grid = <(int, int), List<GeoPoint>>{};
    for (final attractor in attractors) {
      (grid[cell(attractor)] ??= []).add(attractor);
    }
    final cumulative = Geo.cumulative(route);
    var next = 0.0;
    var samples = 0;
    var near = 0;
    for (var index = 0; index < route.length; index++) {
      // Halber Meter Spielraum gegen Rundungsfehler der Streckensumme.
      if (cumulative[index] < next - 0.5) continue;
      next = cumulative[index] + 100;
      samples++;
      final (x, y) = cell(route[index]);
      var found = false;
      for (var dx = -1; dx <= 1 && !found; dx++) {
        for (var dy = -1; dy <= 1 && !found; dy++) {
          for (final attractor in grid[(x + dx, y + dy)] ?? const <GeoPoint>[]) {
            if (Geo.distance(route[index], attractor) <= radius) {
              found = true;
              break;
            }
          }
        }
      }
      if (found) near++;
    }
    return samples == 0 ? 0 : near / samples;
  }
}

/// Anteil der Strecke, auf den eine Bedingung zutrifft (alle 50 m gemessen, auch auf langen geraden Stücken).
abstract final class RouteShare {
  static double where(List<GeoPoint> route, bool Function(GeoPoint point) test) {
    if (route.length < 2) return 0;
    final samples = OverpassFormat._densify(route, maxGap: 50);
    var total = 0.0;
    var matched = 0.0;
    for (var index = 1; index < samples.length; index++) {
      final length = Geo.distance(samples[index - 1], samples[index]);
      total += length;
      if (test(Geo.midpoint(samples[index - 1], samples[index]))) matched += length;
    }
    return total <= 0 ? 0 : matched / total;
  }
}

/// Richtungspfeil auf der Strecke: Ort und Richtung (Grad, 0 = Nord).
typedef DirectionArrow = ({GeoPoint point, double bearing});

/// Pfeile in gleichen Abständen entlang der Strecke, damit die Laufrichtung erkennbar ist.
abstract final class RouteArrows {
  /// Pfeile alle [spacingMeters], beginnend nach einem halben Abstand; höchstens [maxArrows] (sonst weiter auseinander).
  static List<DirectionArrow> along(List<GeoPoint> points, double spacingMeters, {int maxArrows = 80}) {
    if (points.length < 2 || spacingMeters <= 0) return const [];
    final total = Geo.length(points);
    if (total <= 0) return const [];
    var spacing = spacingMeters;
    if (total / spacing > maxArrows) spacing = total / maxArrows;
    final result = <DirectionArrow>[];
    var target = spacing / 2;
    var walked = 0.0;
    for (var index = 1; index < points.length && target < total; index++) {
      final a = points[index - 1];
      final b = points[index];
      final segment = Geo.distance(a, b);
      while (segment > 0 && target <= walked + segment && target < total) {
        final t = (target - walked) / segment;
        result.add((
          point: GeoPoint(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t),
          bearing: Geo.bearing(a, b),
        ));
        target += spacing;
      }
      walked += segment;
    }
    return result;
  }

  /// Meter je Bildpunkt in Web-Mercator bei [zoom] und Breite [latitude].
  static double metersPerPixel(double latitude, double zoom) =>
      156543.03392 * math.cos(latitude * math.pi / 180) / math.pow(2, zoom);
}

/// Kilometermarke auf der Strecke („3“ bei 3 km).
typedef KilometerMark = ({int kilometer, GeoPoint point});

/// Kilometermarken entlang der Strecke, je nach Zoom in Schritten von 1, 2, 5, 10 … km.
abstract final class KilometerMarks {
  static const steps = [1, 2, 5, 10, 20, 50];

  /// Kleinster Schritt (km), bei dem Marken mindestens [minSpacingMeters] auseinander liegen.
  static int step(double minSpacingMeters) =>
      steps.firstWhere((step) => step * Units.splitMeters >= minSpacingMeters, orElse: () => steps.last);

  /// Marken alle [stepKm] Kilometer bzw. Meilen (ohne Start; das Ziel bekommt keine eigene Marke, wenn es zu nah liegt).
  static List<KilometerMark> along(List<GeoPoint> points, {int stepKm = 1}) {
    if (points.length < 2 || stepKm <= 0) return const [];
    final result = <KilometerMark>[];
    final spacing = stepKm * Units.splitMeters;
    var target = spacing;
    var walked = 0.0;
    for (var index = 1; index < points.length; index++) {
      final a = points[index - 1];
      final b = points[index];
      final segment = Geo.distance(a, b);
      while (segment > 0 && target <= walked + segment) {
        final t = (target - walked) / segment;
        result.add((
          kilometer: (target / Units.splitMeters).round(),
          point: GeoPoint(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t),
        ));
        target += spacing;
      }
      walked += segment;
    }
    // Marke direkt am Ziel (weniger als 10 % eines Schritts davor) weglassen: dort steht die Zielflagge.
    if (result.isNotEmpty && walked - result.last.kilometer * Units.splitMeters < spacing * 0.1) result.removeLast();
    return result;
  }
}

/// Strecke auf eine Länge kürzen (für offene Ziele: exakt die Wunschdistanz).
abstract final class RouteTrim {
  static List<GeoPoint> truncate(List<GeoPoint> points, double meters) {
    if (points.length < 2 || meters <= 0) return [...points];
    final result = [points.first];
    var walked = 0.0;
    for (var index = 1; index < points.length; index++) {
      final a = points[index - 1];
      final b = points[index];
      final segment = Geo.distance(a, b);
      if (walked + segment >= meters) {
        final t = segment <= 0 ? 0.0 : (meters - walked) / segment;
        final elevation = switch ((a.elevation, b.elevation)) {
          (final first?, final second?) => first + (second - first) * t,
          _ => null,
        };
        result.add(
          GeoPoint(
            a.latitude + (b.latitude - a.latitude) * t,
            a.longitude + (b.longitude - a.longitude) * t,
            elevation: elevation,
          ),
        );
        return result;
      }
      walked += segment;
      result.add(b);
    }
    return result;
  }
}

/// Grob gezeichnete Linie → Wegpunkte für den Router (der die Linie auf echte Wege legt).
abstract final class FreehandStroke {
  /// Höchstzahl Wegpunkte je Strich (öffentliche Router begrenzen die Anzahl der Orte je Anfrage).
  static const maxWaypoints = 16;

  /// Vereinfacht den Strich und verteilt höchstens [maxWaypoints] Punkte mit mindestens [minSpacing] Abstand.
  static List<GeoPoint> waypoints(List<GeoPoint> stroke, {double minSpacing = 120}) {
    if (stroke.length < 2) return [...stroke];
    final length = Geo.length(stroke);
    if (length < minSpacing) return [stroke.first, stroke.last];
    final spacing = math.max(minSpacing, length / (maxWaypoints - 1));
    final simplified = Geo.simplify(stroke, spacing / 6);
    final result = [simplified.first];
    var sinceLast = 0.0;
    for (var index = 1; index < simplified.length; index++) {
      sinceLast += Geo.distance(simplified[index - 1], simplified[index]);
      if (sinceLast >= spacing && index < simplified.length - 1) {
        result.add(simplified[index]);
        sinceLast = 0;
      }
    }
    if (Geo.distance(result.last, simplified.last) < spacing / 3 && result.length > 1) result.removeLast();
    result.add(simplified.last);
    return Geo.thin(result, maxWaypoints);
  }
}

/// Abschnitt einer frei geplanten Route: Ziel (vom Nutzer gesetzter Punkt), Zwischenpunkte eines gezeichneten Strichs
/// und die geroutete Linie (leer, solange der Abschnitt noch neu geroutet werden muss).
final class DrawnSegment {
  const DrawnSegment({required this.target, this.vias = const [], this.points = const [], this.direct = false});

  final GeoPoint target;
  final List<GeoPoint> vias;
  final List<GeoPoint> points;

  /// Luftlinie statt Wegen: für Stellen, die OSM (noch) nicht als begehbar kennt, z. B. eine Brücke nach einer
  /// Baustelle. Wird nie geroutet.
  final bool direct;

  bool get isRouted => direct || points.length >= 2;

  DrawnSegment withPoints(List<GeoPoint> value) =>
      DrawnSegment(target: target, vias: vias, points: value, direct: direct);

  /// Gleiches Ziel, neu zu routen (bzw. weiter als Luftlinie).
  DrawnSegment retarget(GeoPoint value) => DrawnSegment(target: value, direct: direct);
}

/// Frei geplante Route: Wegpunkte mit Abschnitten dazwischen (je angetipptem Punkt bzw. gezeichnetem Strich).
/// Wegpunkte lassen sich verschieben, löschen und einfügen; betroffene Abschnitte meldet die jeweilige Methode zum
/// Neu-Routen. „Rückgängig“ nimmt die letzte Aktion zurück.
final class DrawnRoute {
  DrawnRoute();

  GeoPoint? _start;
  List<DrawnSegment> _segments = [];
  final List<(GeoPoint?, List<DrawnSegment>)> _history = [];

  /// Höchstzahl gemerkter Schritte für „Rückgängig“.
  static const maxHistory = 50;

  GeoPoint? get start => _start;

  /// Geroutete Linie je Abschnitt (unroutete und Luftlinien als gerade Verbindung).
  List<List<GeoPoint>> get segments => [
    for (final (index, segment) in _segments.indexed)
      segment.points.length >= 2 && !segment.direct
          ? segment.points
          : [waypoint(index), ...segment.vias, segment.target],
  ];

  /// Abschnitte als Luftlinie.
  List<int> get directSegments => [
    for (final (index, segment) in _segments.indexed)
      if (segment.direct) index,
  ];

  /// Länge aller Luftlinien-Abschnitte (Meter).
  double get directMeters =>
      [for (final index in directSegments) Geo.length(segments[index])].fold(0, (sum, value) => sum + value);

  List<DrawnSegment> get parts => List.unmodifiable(_segments);
  bool get isEmpty => _start == null;
  bool get hasSegments => _segments.isNotEmpty;
  bool get canUndo => _history.isNotEmpty;

  /// Wegpunkte: Start und das Ziel jedes Abschnitts.
  List<GeoPoint> get waypoints => [?_start, for (final segment in _segments) segment.target];

  /// Anfang des Abschnitts [index] (Start bzw. Ziel des vorigen Abschnitts).
  GeoPoint waypoint(int index) => index == 0 ? _start! : _segments[index - 1].target;

  /// Letzter Punkt (Anschluss für den nächsten Abschnitt).
  GeoPoint? get end => _segments.isEmpty ? _start : _segments.last.target;

  /// Ganze Strecke ohne doppelte Anschlusspunkte.
  List<GeoPoint> get points => [
    if (_start case final start? when _segments.isEmpty) start,
    for (final (index, segment) in segments.indexed) ...(index == 0 ? segment : segment.skip(1)),
  ];

  /// Geschlossen, wenn das Ende höchstens 60 m vom Start liegt.
  bool get isClosed => _segments.isNotEmpty && _start != null && Geo.distance(_segments.last.target, _start!) <= 60;

  /// Rundweg schließen lohnt sich, sobald das Ende mehr als 60 m vom Start entfernt ist.
  bool get canClose => _segments.isNotEmpty && !isClosed && Geo.distance(end!, _start!) > 60;

  /// Abschnitte, die noch geroutet werden müssen.
  List<int> get unrouted => [
    for (final (index, segment) in _segments.indexed)
      if (!segment.isRouted) index,
  ];

  /// Wegpunkte für das Routen von Abschnitt [index]: Anfang, Zwischenpunkte, Ziel.
  List<GeoPoint> request(int index) => [waypoint(index), ..._segments[index].vias, _segments[index].target];

  void _remember() {
    _history.add((_start, [..._segments]));
    if (_history.length > maxHistory) _history.removeAt(0);
  }

  void setStart(GeoPoint point) {
    _remember();
    _start = point;
    _segments = [];
  }

  /// Fertig gerouteten Abschnitt anhängen (Ziel = letzter Punkt bzw. [target]).
  void add(List<GeoPoint> segment, {GeoPoint? target, List<GeoPoint> vias = const []}) {
    if (_start == null || segment.length < 2) return;
    _remember();
    _segments = [..._segments, DrawnSegment(target: target ?? segment.last, vias: vias, points: segment)];
  }

  /// Abschnitt als Luftlinie bis [target] anhängen (ohne Router).
  void addDirect(GeoPoint target) {
    if (_start == null) return;
    _remember();
    _segments = [..._segments, DrawnSegment(target: target, direct: true)];
  }

  /// Abschnitt [index] auf Luftlinie bzw. wieder auf Wege umstellen; liefert die neu zu routenden Abschnitte.
  List<int> setDirect(int index, {required bool direct}) {
    if (index < 0 || index >= _segments.length || _segments[index].direct == direct) return const [];
    _remember();
    final old = _segments[index];
    _segments = [..._segments]..[index] = DrawnSegment(target: old.target, vias: old.vias, direct: direct);
    return direct ? const [] : [index];
  }

  /// Geroutete Linie für Abschnitt [index] eintragen (nach einer Änderung; kein eigener Schritt für „Rückgängig“).
  void setRouted(int index, List<GeoPoint> points) {
    if (index < 0 || index >= _segments.length || points.length < 2) return;
    _segments = [..._segments]..[index] = _segments[index].withPoints(points);
  }

  /// Wegpunkt [index] (0 = Start) verschieben; liefert die neu zu routenden Abschnitte.
  List<int> moveWaypoint(int index, GeoPoint point) {
    if (index < 0 || index > _segments.length || _start == null) return const [];
    _remember();
    final next = [..._segments];
    final dirty = <int>[];
    if (index == 0) {
      _start = point;
    } else {
      next[index - 1] = next[index - 1].retarget(point);
      if (!next[index - 1].direct) dirty.add(index - 1);
    }
    if (index < next.length) {
      next[index] = next[index].retarget(next[index].target);
      if (!next[index].direct) dirty.add(index);
    }
    _segments = next;
    return dirty;
  }

  /// Wegpunkt [index] löschen; die Nachbarn werden direkt verbunden. Liefert die neu zu routenden Abschnitte.
  List<int> removeWaypoint(int index) {
    if (index < 0 || index > _segments.length || _start == null) return const [];
    _remember();
    if (_segments.isEmpty) {
      _start = null;
      return const [];
    }
    if (index == 0) {
      // Erstes Ziel wird zum Start, der erste Abschnitt entfällt.
      _start = _segments.first.target;
      _segments = _segments.sublist(1);
      return const [];
    }
    if (index == _segments.length) {
      _segments = _segments.sublist(0, _segments.length - 1);
      return const [];
    }
    final next = [..._segments];
    // Zwei Luftlinien bleiben eine Luftlinie, sonst wird der zusammengelegte Abschnitt geroutet.
    final direct = next[index - 1].direct && next[index].direct;
    next[index - 1] = DrawnSegment(target: next[index].target, direct: direct);
    next.removeAt(index);
    _segments = next;
    return direct ? const [] : [index - 1];
  }

  /// Neuen Wegpunkt [point] in Abschnitt [segment] einfügen; liefert die beiden neu zu routenden Abschnitte.
  List<int> insertWaypoint(int segment, GeoPoint point) {
    if (segment < 0 || segment >= _segments.length) return const [];
    _remember();
    final next = [..._segments];
    final old = next[segment];
    next
      ..[segment] = DrawnSegment(target: point, direct: old.direct)
      ..insert(segment + 1, DrawnSegment(target: old.target, direct: old.direct));
    _segments = next;
    return old.direct ? const [] : [segment, segment + 1];
  }

  /// Abschnitt, dessen Linie höchstens [maxDistance] neben [point] verläuft (zum Einfügen), sonst `null`.
  int? nearestSegment(GeoPoint point, {double maxDistance = 80}) {
    int? best;
    var bestDistance = maxDistance;
    for (final (index, line) in segments.indexed) {
      for (var step = 1; step < line.length; step++) {
        final distance = Geo.distanceToSegment(point, line[step - 1], line[step]);
        if (distance <= bestDistance) {
          best = index;
          bestDistance = distance;
        }
      }
    }
    return best;
  }

  /// Wegpunkt höchstens [maxDistance] neben [point] (zum Auswählen), sonst `null`.
  int? nearestWaypoint(GeoPoint point, {double maxDistance = 40}) {
    int? best;
    var bestDistance = maxDistance;
    for (final (index, waypoint) in waypoints.indexed) {
      final distance = Geo.distance(point, waypoint);
      if (distance <= bestDistance) {
        best = index;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Letzte Aktion zurücknehmen.
  void undo() {
    if (_history.isEmpty) {
      _start = null;
      _segments = [];
      return;
    }
    final (start, segments) = _history.removeLast();
    _start = start;
    _segments = segments;
  }

  void reset() {
    _remember();
    _start = null;
    _segments = [];
  }

  RouteStats get stats => RouteStats.of(points);
}

/// Stand beim Folgen einer Route.
final class FollowState {
  const FollowState({
    required this.progressMeters,
    required this.totalMeters,
    required this.offRouteMeters,
    required this.isOffRoute,
    required this.arrived,
  });

  /// Zurückgelegt entlang der Route (Projektion der Position auf die Linie).
  final double progressMeters;
  final double totalMeters;

  /// Abstand der Position zur Route.
  final double offRouteMeters;
  final bool isOffRoute;
  final bool arrived;

  double get remainingMeters => (totalMeters - progressMeters).clamp(0, totalMeters).toDouble();
  double get fraction => totalMeters <= 0 ? 0 : (progressMeters / totalMeters).clamp(0, 1).toDouble();
}

/// Eine mögliche Lage auf der Linie: Fortschritt, letzte Position nahe der Linie und bisherige Kosten.
typedef _Track = ({double progress, GeoPoint anchor, double cost, bool onRoute, double distance});

/// Folgt einer Route mit Positionen vom Gerät: Fortschritt entlang der Linie, Abweichung und Ankunft.
///
/// Wo die Linie mehrfach vorbeiführt (Start und Ziel am selben Ort, Hin- und Rückweg, Kreuzung mit sich selbst), reicht
/// der nächste Punkt nicht. Darum laufen mehrere Lagen mit; es zählt die, deren Fortschritt am besten zur
/// zurückgelegten Strecke passt. Ein einzelner GPS-Ausreißer verwirft die bisherige Lage nicht.
final class RouteFollower {
  RouteFollower(List<GeoPoint> route, {this.offRouteDistance = 50, this.confirmations = 2})
    : _points = route,
      _cumulative = Geo.cumulative(route);

  final List<GeoPoint> _points;
  final List<double> _cumulative;

  /// Ab dieser Entfernung zur Linie gilt man als abseits …
  final double offRouteDistance;

  /// … und zwar erst nach so vielen Messungen in Folge (GPS springt gelegentlich).
  final int confirmations;

  double _progress = 0;
  int _offCount = 0;
  int _backCount = 0;
  List<_Track> _tracks = const [];

  double get totalMeters => _cumulative.isEmpty ? 0 : _cumulative.last;

  /// Kosten: Sprung auf der Linie (höchstens), eine Messung abseits (zwei davon wiegen einen Sprung auf), Abstand zur
  /// Linie ([_noise] m sind normal) und Meter, um die Fortschritt und zurückgelegte Strecke auseinanderliegen.
  static const _jumpCost = 15.0, _offCost = 12.5, _noise = 10.0, _metersPerCost = 10.0;

  /// So weit zurück muss die Lage dreimal in Folge liegen, bevor auch der angezeigte Fortschritt zurückgeht.
  static const _backMeters = 60.0;

  FollowState update(GeoPoint position) {
    if (_points.length < 2) {
      return const FollowState(progressMeters: 0, totalMeters: 0, offRouteMeters: 0, isOffRoute: false, arrived: false);
    }
    final (candidates, nearest) = _candidates(position);
    final next = <_Track>[];
    for (final (progress, distance) in candidates) {
      final emission = distance * distance / (2 * _noise * _noise);
      // Am Anfang ist der Beginn der Route wahrscheinlicher als ihr Ende am selben Ort.
      var cost = _tracks.isEmpty ? math.min(10, progress / 100) : double.infinity;
      for (final track in _tracks) {
        final moved = Geo.distance(track.anchor, position);
        final difference = progress - track.progress - moved;
        final gap = difference.abs();
        // Um eine Ecke ist der Weg länger als die Luftlinie seit der letzten Messung: bis zur Hälfte mehr kostet wenig.
        final scale = difference > 0 && difference <= moved / 2 ? _metersPerCost * 3 : _metersPerCost;
        cost = math.min(cost, track.cost + math.min(_jumpCost, gap / scale) + gap / 2000);
      }
      next.add((
        progress: progress,
        anchor: position,
        cost: cost.toDouble() + emission,
        onRoute: true,
        distance: distance,
      ));
    }
    for (final track in _tracks) {
      next.add((
        progress: track.progress,
        anchor: track.anchor,
        cost: track.cost + _offCost,
        onRoute: false,
        distance: nearest,
      ));
    }
    next.sort((a, b) => a.cost.compareTo(b.cost));
    final best = next.firstOrNull;
    if (best != null) {
      _tracks = [
        for (final track in next.take(24))
          if (track.cost - best.cost < 60)
            (
              progress: track.progress,
              anchor: track.anchor,
              cost: track.cost - best.cost,
              onRoute: track.onRoute,
              distance: track.distance,
            ),
      ];
    }
    if (best != null && best.onRoute) {
      _offCount = 0;
      _backCount = best.progress < _progress - _backMeters ? _backCount + 1 : 0;
      // Kleine Rücksprünge des GPS ignorieren.
      if (best.progress > _progress || _backCount >= 3) _progress = best.progress;
    } else {
      _offCount++;
    }
    final arrived =
        _progress >= totalMeters - 30 || (totalMeters - _progress < 60 && Geo.distance(position, _points.last) < 30);
    return FollowState(
      progressMeters: _progress,
      totalMeters: totalMeters,
      offRouteMeters: best != null && best.onRoute ? best.distance : nearest,
      isOffRoute: _offCount >= confirmations,
      arrived: arrived,
    );
  }

  /// Stellen der Linie, an denen man sein könnte (Fortschritt, Abstand): örtlich nächste Punkte innerhalb von
  /// [offRouteDistance]. Dazu der kleinste Abstand zur ganzen Linie.
  (List<(double, double)>, double) _candidates(GeoPoint position) {
    final cosLat = math.cos(position.latitude * math.pi / 180);
    const meters = Geo.earthRadius * math.pi / 180;
    double x(GeoPoint p) => (p.longitude - position.longitude) * meters * cosLat;
    double y(GeoPoint p) => (p.latitude - position.latitude) * meters;
    // Je Abschnitt der nächste Punkt: Fortschritt, Abstand und Lage auf dem Abschnitt (0…1).
    final feet = <(double, double, double)>[];
    var nearest = double.infinity;
    for (var index = 1; index < _points.length; index++) {
      final a = _points[index - 1];
      final b = _points[index];
      final dx = x(b) - x(a);
      final dy = y(b) - y(a);
      final length = dx * dx + dy * dy;
      if (length == 0 && _points.length > 2) continue;
      final t = length == 0 ? 0.0 : (-(x(a) * dx + y(a) * dy) / length).clamp(0.0, 1.0);
      final px = x(a) + t * dx;
      final py = y(a) + t * dy;
      final distance = math.sqrt(px * px + py * py);
      nearest = math.min(nearest, distance);
      feet.add((_cumulative[index - 1] + t * (_cumulative[index] - _cumulative[index - 1]), distance, t));
    }
    final result = <(double, double)>[];
    for (var index = 0; index < feet.length; index++) {
      final (progress, distance, t) = feet[index];
      if (distance > offRouteDistance) continue;
      // Ein Endpunkt ist nur dann örtlich am nächsten, wenn er es auch für den Nachbarabschnitt ist (einmal gezählt).
      if (t == 0 && index > 0) continue;
      if (t == 1 && index + 1 < feet.length && feet[index + 1].$3 > 0) continue;
      result.add((progress, distance));
    }
    return (result, nearest);
  }
}
