import 'dart:typed_data';

import '../app/app_terms.dart';
import '../calendar/calendar_day.dart';
import '../fit/fit_encoder.dart';
import '../garmin/garmin_activity.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import '../util/swift_date.dart';
import 'geo.dart';
import 'route_planning.dart';

/// Geplante (vorgeschlagene oder gespeicherte) Route. Gehört genau einem Benutzer ([username]).
final class PlannedRoute {
  PlannedRoute({
    required this.id,
    required this.username,
    required this.name,
    required this.request,
    required this.variant,
    required this.points,
    required this.engine,
    required this.createdAt,
    this.plannedDay,
    this.slotID,
    this.slotTitle,
    this.preferenceShare,
    this.completedAt,
    this.activityID,
    this.garminCourseID,
    Duration? duration,
    int? runThresholdPace,
    this.heightsRefined = false,
    this.laps,
  }) : stats = RouteStats.of(points),
       duration =
           duration ??
           RouteDuration.estimate(
             discipline: request.discipline,
             distanceMeters: Geo.length(points),
             ascentMeters: RouteStats.of(points).ascentMeters,
             runThresholdPace: runThresholdPace,
           );

  final String id;
  final String username;
  String name;
  final RouteRequest request;
  final RouteVariant variant;
  final List<GeoPoint> points;
  final RouteStats stats;
  final Duration duration;

  /// Quelle der Strecke (Router) für die Quellenangabe.
  final String engine;
  final DateTime createdAt;

  /// Übernommen in eine Einheit: Tag und optional die Einheit des Ausdauerplans.
  CalendarDay? plannedDay;
  String? slotID;
  String? slotTitle;

  /// Abgeschlossen (Archiv): wann und – falls erkannt – mit welcher Aktivität.
  DateTime? completedAt;
  int? activityID;

  /// Kurs in Garmin Connect (nach „Direkt an Garmin senden“); erneutes Senden ersetzt ihn.
  int? garminCourseID;

  /// Höhen nach dem Speichern neu berechnet ([withHeights]).
  final bool heightsRefined;

  /// Nur bei [RouteShape.laps]: Anzahl und Länge der Runden.
  final RouteLaps? laps;

  bool get isCompleted => completedAt != null;

  /// Anteil der Strecke auf den gewählten Wegearten (0…1), soweit messbar.
  final double? preferenceShare;

  RouteDiscipline get discipline => request.discipline;

  /// Was die Route von anderen Vorschlägen unterscheidet: Runden, Wendepunkt oder der Charakter der Variante.
  String get headline => switch (request.shape) {
    RouteShape.laps when laps != null => laps!.label,
    RouteShape.outAndBack => _turnLabel(points),
    _ => variant.label,
  };

  /// „Wende nach 7,5 km im Westen“.
  static String _turnLabel(List<GeoPoint> points) {
    final cumulative = Geo.cumulative(points);
    final turn = points[cumulative.indexWhere((meters) => meters >= cumulative.last / 2 - 1)];
    final direction = CompassDirection.nearest(Geo.bearing(points.first, turn));
    return tr('Wende nach {0} im {1}', [RouteFormat.distance(cumulative.last / 2), tr(direction.region)]);
  }

  /// Endet am Start: automatisch erzeugt oder frei gezeichnet mit Ende am Start.
  bool get isLoop =>
      request.shape.returnsToStart ||
      (request.shape == RouteShape.drawn && Geo.distance(points.first, points.last) <= 60);

  /// Höchstzahl gespeicherter Punkte (vereinfacht auf ~3 m genau, sonst gleichmäßig ausgedünnt).
  static const maxStoredPoints = 2500;

  /// Höhen dürfen beim Vereinfachen höchstens so weit abweichen, sonst verschwänden Hügel auf geraden Straßen.
  static const elevationTolerance = 1.5;

  static List<GeoPoint> storable(List<GeoPoint> points) {
    final simplified = Geo.simplify(points, 3, elevationTolerance: elevationTolerance);
    return Geo.thin(simplified, maxStoredPoints);
  }

  /// Bis zu diesem Tag gespeicherte Routen verloren beim Vereinfachen Hügel auf geraden Straßen.
  static final refinedSince = DateTime.utc(2026, 12, 23);

  bool get isFromGpx => request.shape == RouteShape.drawn && engine.isEmpty && heightsRefined;

  String get originLabel => isFromGpx ? 'GPX' : request.shape.label;

  /// Höhenmeter womöglich zu niedrig, weil früher gespeichert und noch nicht neu berechnet ([withHeights]).
  bool get hasCoarseHeights => !heightsRefined && createdAt.isBefore(refinedSince);

  /// Dieselbe Route mit neu bestimmten Höhen in [points]; die Dauer ändert sich im selben Verhältnis wie die Schätzung
  /// aus Distanz und Höhenmetern.
  PlannedRoute withHeights(List<GeoPoint> points) {
    final stored = storable(points);
    double estimate(RouteStats stats) => RouteDuration.estimate(
      discipline: discipline,
      distanceMeters: stats.distanceMeters,
      ascentMeters: stats.ascentMeters,
    ).inSeconds.toDouble();
    final before = estimate(stats);
    final after = estimate(RouteStats.of(stored));
    return PlannedRoute(
      id: id,
      username: username,
      name: name,
      request: request,
      variant: variant,
      points: stored,
      engine: engine,
      createdAt: createdAt,
      plannedDay: plannedDay,
      slotID: slotID,
      slotTitle: slotTitle,
      preferenceShare: preferenceShare,
      completedAt: completedAt,
      activityID: activityID,
      garminCourseID: garminCourseID,
      duration: before <= 0 ? duration : Duration(seconds: (duration.inSeconds * after / before).round()),
      heightsRefined: true,
      laps: laps,
    );
  }

  /// Dieselbe Route andersherum (z. B. wegen des Winds). Ein Kurs in Garmin Connect passt dann nicht mehr.
  PlannedRoute reversed() => PlannedRoute(
    id: id,
    username: username,
    name: name,
    request: request,
    variant: variant,
    points: points.reversed.toList(),
    engine: engine,
    createdAt: createdAt,
    plannedDay: plannedDay,
    slotID: slotID,
    slotTitle: slotTitle,
    preferenceShare: preferenceShare,
    completedAt: completedAt,
    activityID: activityID,
    duration: duration,
    heightsRefined: heightsRefined,
    laps: laps,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'username': username,
    'name': name,
    'request': request.toJson(),
    'variant': variant.rawValue,
    'shape': Geo.encodePolyline(points),
    if (points.any((point) => point.elevation != null))
      'elevation': [for (final point in points) point.elevation == null ? null : (point.elevation! * 10).round()],
    'durationSeconds': duration.inSeconds,
    'engine': engine,
    'createdAt': swiftDateToJson(createdAt),
    'plannedDay': ?plannedDay?.iso,
    'slotID': ?slotID,
    'slotTitle': ?slotTitle,
    if (completedAt case final completed?) 'completedAt': swiftDateToJson(completed),
    'activityID': ?activityID,
    'garminCourseID': ?garminCourseID,
    if (heightsRefined) 'heightsRefined': true,
    'laps': ?laps?.toJson(),
    if (preferenceShare case final share?) 'preferenceShare': (share * 100).round() / 100,
  };

  /// Nur Routen von [username]; fremde oder kaputte Einträge: `null`.
  static PlannedRoute? fromJson(Object? json, {required String username}) {
    if (json is! Map) return null;
    final id = json['id'];
    final owner = json['username'];
    final name = json['name'];
    final request = RouteRequest.fromJson(json['request']);
    final variant = enumFromRaw(RouteVariant.values, json['variant']);
    final shape = json['shape'];
    final created = swiftDateFromJson(json['createdAt']);
    if (id is! String || owner != username || name is! String || request == null || variant == null) return null;
    if (shape is! String || created == null) return null;
    var points = Geo.decodePolyline(shape);
    final elevation = json['elevation'];
    if (elevation is List && elevation.length == points.length) {
      points = [
        for (final (index, point) in points.indexed)
          point.withElevation(elevation[index] is num ? (elevation[index] as num) / 10 : null),
      ];
    }
    if (points.length < 2) return null;
    final seconds = json['durationSeconds'];
    final day = json['plannedDay'];
    return PlannedRoute(
      id: id,
      username: owner as String,
      name: name,
      request: request,
      variant: variant,
      points: points,
      engine: '${json['engine'] ?? ''}',
      createdAt: created,
      duration: seconds is num ? Duration(seconds: seconds.toInt()) : null,
      plannedDay: day is String ? CalendarDay.tryParse(day) : null,
      slotID: json['slotID'] is String ? json['slotID'] as String : null,
      slotTitle: json['slotTitle'] is String ? json['slotTitle'] as String : null,
      preferenceShare: json['preferenceShare'] is num ? (json['preferenceShare'] as num).toDouble() : null,
      completedAt: swiftDateFromJson(json['completedAt']),
      activityID: json['activityID'] is num ? (json['activityID'] as num).toInt() : null,
      garminCourseID: json['garminCourseID'] is num ? (json['garminCourseID'] as num).toInt() : null,
      heightsRefined: json['heightsRefined'] == true,
      laps: RouteLaps.fromJson(json['laps']),
    );
  }

  /// Vorschlag für den Namen: „Rundweg 10,2 km · Grün & verkehrsarm“.
  static String suggestedName(RouteRequest request, RouteVariant variant, double meters, {RouteLaps? laps}) {
    final kilometers = (meters / 100).round() / 10;
    final distance = '${GermanFormat.mark(kilometers.toStringAsFixed(1))} km';
    if (request.shape == RouteShape.drawn) return tr('Eigene Route {0}', [distance]);
    if (request.shape == RouteShape.laps && laps != null) {
      return '$distance · ${laps.label}';
    }
    if (request.shape == RouteShape.outAndBack) {
      final where = request.preferences.isEmpty ? '' : ' · ${RoutePreference.describe(request.preferences)}';
      return '${request.shape.label} $distance$where';
    }
    return '${request.shape.label} $distance · ${variant.label}';
  }
}

/// Alle gespeicherten Routen eines Benutzers (Schlüssel `coach.routes`).
final class RouteLibrary {
  RouteLibrary({required this.username, List<PlannedRoute>? routes}) : routes = routes ?? [];

  final String username;
  final List<PlannedRoute> routes;

  /// Offene Routen höchstens 60; das Archiv zusätzlich höchstens 200 (älteste fallen weg).
  static const maxRoutes = 60;
  static const maxArchived = 200;

  /// Neue Route vorn; bei gleicher ID ersetzt. Ältere über [maxRoutes] fallen weg.
  void save(PlannedRoute route) {
    if (route.username != username) throw StateError('Die Route gehört einem anderen Benutzer.');
    routes
      ..removeWhere((item) => item.id == route.id)
      ..insert(0, route);
    final open = routes.where((item) => !item.isCompleted).toList();
    if (open.length > maxRoutes) routes.removeWhere(open.sublist(maxRoutes).contains);
    final archived = archive;
    if (archived.length > maxArchived) routes.removeWhere(archived.sublist(maxArchived).contains);
  }

  void delete(String id) => routes.removeWhere((route) => route.id == id);

  PlannedRoute? route(String id) => routes.where((route) => route.id == id).firstOrNull;

  /// Routen, die für [day] in eine Einheit übernommen wurden.
  List<PlannedRoute> plannedOn(CalendarDay day) => [
    for (final route in routes)
      if (route.plannedDay == day && !route.isCompleted) route,
  ];

  /// Offene (nicht abgeschlossene) Routen.
  List<PlannedRoute> get open => [
    for (final route in routes)
      if (!route.isCompleted) route,
  ];

  /// Archiv: abgeschlossene Routen, zuletzt abgeschlossene zuerst.
  List<PlannedRoute> get archive => [
    for (final route in routes)
      if (route.isCompleted) route,
  ]..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));

  Map<String, Object?> toJson() => {
    'username': username,
    'routes': [for (final route in routes) route.toJson()],
  };

  /// Gehört die Ablage einem anderen Benutzer, `null` (wird nicht geladen und nicht überschrieben).
  static RouteLibrary? fromJson(Object? json, {required String username}) {
    if (json is! Map || json['username'] != username) return null;
    final list = json['routes'];
    return RouteLibrary(
      username: username,
      routes: [
        if (list is List)
          for (final item in list) ?PlannedRoute.fromJson(item, username: username),
      ],
    );
  }
}

/// Erkennt, ob eine vorab geplante Route gelaufen bzw. gefahren wurde: Aktivität am geplanten Tag mit passender
/// Sportart und ähnlicher Distanz (50–150 %). Ohne Distanz der Aktivität genügt die Sportart.
abstract final class RouteCompletion {
  static bool sportMatches(RouteDiscipline discipline, GarminActivity activity) {
    final key = activity.typeKey?.toLowerCase() ?? '';
    return switch (discipline) {
      RouteDiscipline.run => activity.sport == ActivitySport.run,
      RouteDiscipline.roadBike || RouteDiscipline.gravel => activity.sport == ActivitySport.bike,
      RouteDiscipline.walk => key.contains('walk') || key.contains('hik'),
    };
  }

  /// Passende Aktivität (die mit der ähnlichsten Distanz), sonst `null`.
  static GarminActivity? match(PlannedRoute route, List<GarminActivity> activities, {Set<int> taken = const {}}) {
    final day = route.plannedDay;
    if (day == null || route.isCompleted) return null;
    final planned = route.stats.distanceMeters;
    GarminActivity? best;
    var bestError = double.infinity;
    for (final activity in activities) {
      if (activity.day != day || taken.contains(activity.id) || !sportMatches(route.discipline, activity)) continue;
      final distance = activity.distanceMeters;
      final error = distance == null || planned <= 0 ? 0.5 : (distance - planned).abs() / planned;
      if (distance != null && (distance < planned * 0.5 || distance > planned * 1.5)) continue;
      if (error < bestError) {
        best = activity;
        bestError = error;
      }
    }
    return best;
  }
}

/// GPX 1.1 für Sportuhren, Radcomputer und Karten-Apps.
abstract final class GpxExport {
  static String xml(PlannedRoute route, {String? creator}) {
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<gpx version="1.1" creator="${_escape(creator ?? AppTerms.appName)}" xmlns="http://www.topografix.com/GPX/1/1" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">',
      )
      ..writeln('  <metadata>')
      ..writeln('    <name>${_escape(route.name)}</name>')
      ..writeln(
        '    <copyright author="OpenStreetMap-Mitwirkende"><license>https://opendatacommons.org/licenses/odbl/</license></copyright>',
      )
      ..writeln('    <time>${route.createdAt.toUtc().toIso8601String().split('.').first}Z</time>')
      ..writeln('  </metadata>')
      ..writeln('  <trk>')
      ..writeln('    <name>${_escape(route.name)}</name>')
      ..writeln(
        '    <type>${switch (route.discipline) {
          RouteDiscipline.run => 'running',
          RouteDiscipline.walk => 'walking',
          _ => 'cycling',
        }}</type>',
      )
      ..writeln('    <trkseg>');
    for (final point in route.points) {
      final position = 'lat="${point.latitude.toStringAsFixed(6)}" lon="${point.longitude.toStringAsFixed(6)}"';
      if (point.elevation case final elevation?) {
        buffer.writeln('      <trkpt $position><ele>${elevation.toStringAsFixed(1)}</ele></trkpt>');
      } else {
        buffer.writeln('      <trkpt $position/>');
      }
    }
    buffer
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buffer.toString();
  }

  /// Dateiname ohne Sonderzeichen: `route-2026-11-21-rundweg-10-2-km.gpx`.
  static String fileName(PlannedRoute route, {String extension = 'gpx'}) {
    final day = CalendarDay.fromDate(route.createdAt.toLocal()).iso;
    final slug = route.name
        .toLowerCase()
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss')
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    final short = slug.length > 40 ? slug.substring(0, 40).replaceAll(RegExp(r'-+$'), '') : slug;
    return 'route-$day${short.isEmpty ? '' : '-$short'}.$extension';
  }

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// FIT-Kurs (Dateityp „course“) für Garmin-Uhren und Radcomputer: Kurs, Runde, Punkte mit Strecke und Höhe.
abstract final class FitCourseFile {
  static const fileTypeCourse = 6;

  /// Halbkreise (FIT-Einheit für Koordinaten).
  static int semicircles(double degrees) => (degrees * 2147483648 / 180).round();

  static Uint8List bytes(PlannedRoute route, {required DateTime created}) {
    final encoder = FitEncoder();
    final stamp = FitEncoder.timestamp(created);
    // FIT-Sportarten: 1 Laufen, 2 Rad, 11 Gehen.
    final sport = switch (route.discipline) {
      RouteDiscipline.run => 1,
      RouteDiscipline.walk => 11,
      _ => 2,
    };
    encoder
      ..add(
        global: 0,
        fields: [
          const FitField(0, FitBaseType.enumeration, fileTypeCourse),
          const FitField(1, FitBaseType.uint16, 255), // Hersteller: development
          const FitField(2, FitBaseType.uint16, 1),
          FitField(3, FitBaseType.uint32z, stamp == 0 ? 1 : stamp),
          FitField(4, FitBaseType.uint32, stamp),
        ],
      )
      ..add(
        global: 31, // course
        fields: [FitField(4, FitBaseType.enumeration, sport), FitField.text(5, route.name, size: 32)],
      );
    final points = route.points;
    final cumulative = Geo.cumulative(points);
    // Zeitstempel aus der geschätzten Dauer (gleichmäßig über die Strecke), damit Uhren ein virtuelles Tempo haben.
    final total = cumulative.last <= 0 ? 1.0 : cumulative.last;
    int timeAt(int index) => stamp + (route.duration.inSeconds * cumulative[index] / total).round();
    final first = points.first;
    final last = points.last;
    encoder
      ..add(
        global: 19, // lap
        fields: [
          FitField(253, FitBaseType.uint32, stamp),
          FitField(2, FitBaseType.uint32, stamp),
          FitField(3, FitBaseType.sint32, semicircles(first.latitude)),
          FitField(4, FitBaseType.sint32, semicircles(first.longitude)),
          FitField(5, FitBaseType.sint32, semicircles(last.latitude)),
          FitField(6, FitBaseType.sint32, semicircles(last.longitude)),
          FitField(7, FitBaseType.uint32, route.duration.inSeconds * 1000),
          FitField(8, FitBaseType.uint32, route.duration.inSeconds * 1000),
          FitField(9, FitBaseType.uint32, (total * 100).round()),
          FitField(21, FitBaseType.uint16, route.stats.ascentMeters.round()),
          FitField(22, FitBaseType.uint16, route.stats.descentMeters.round()),
        ],
      )
      ..add(
        global: 21, // event: Timer Start
        fields: [
          FitField(253, FitBaseType.uint32, stamp),
          const FitField(0, FitBaseType.enumeration, 0),
          const FitField(1, FitBaseType.enumeration, 0),
        ],
      );
    for (final (index, point) in points.indexed) {
      encoder.add(
        global: 20, // record
        fields: [
          FitField(253, FitBaseType.uint32, timeAt(index)),
          FitField(0, FitBaseType.sint32, semicircles(point.latitude)),
          FitField(1, FitBaseType.sint32, semicircles(point.longitude)),
          FitField(5, FitBaseType.uint32, (cumulative[index] * 100).round()),
          if (point.elevation case final elevation?)
            FitField(2, FitBaseType.uint16, ((elevation + 500) * 5).round().clamp(0, 0xFFFE)),
        ],
      );
    }
    encoder.add(
      global: 21, // event: Timer Stop (alle)
      fields: [
        FitField(253, FitBaseType.uint32, timeAt(points.length - 1)),
        const FitField(0, FitBaseType.enumeration, 0),
        const FitField(1, FitBaseType.enumeration, 9),
      ],
    );
    return encoder.data();
  }
}

/// Kurs für Garmin Connect (inoffizieller Zugang wie bei den Workouts): Anfrage an den Kurs-Dienst
/// (`/course-service/course`) im Format, das Garmin Connect beim Anlegen eines Kurses selbst schickt. Das Format ist
/// nicht offiziell dokumentiert – lehnt Garmin ab, teilt die App die FIT-Datei wie bisher.
abstract final class GarminCourse {
  static const createPath = '/course-service/course';

  static String coursePath(int courseID) => '/course-service/course/$courseID';

  /// Höchstzahl der Punkte (Garmin Connect verarbeitet große Kurse langsam; Uhren speichern ohnehin vereinfacht).
  static const maxPoints = 1000;

  /// Aktivitätstyp in Garmin Connect: Laufen 1, Radfahren 2, Gehen 9.
  static int activityType(RouteDiscipline discipline) => switch (discipline) {
    RouteDiscipline.run => 1,
    RouteDiscipline.walk => 9,
    RouteDiscipline.roadBike || RouteDiscipline.gravel => 2,
  };

  static Map<String, Object?> payload(PlannedRoute route) {
    final points = Geo.thin(route.points, maxPoints);
    final cumulative = Geo.cumulative(points);
    final bounds = Geo.bounds(points);
    Map<String, Object?> position(GeoPoint point) => {'latitude': point.latitude, 'longitude': point.longitude};
    return {
      'activityTypePk': activityType(route.discipline),
      'courseName': route.name.length > 60 ? route.name.substring(0, 60) : route.name,
      'description': tr('Geplant mit AIronLudi'),
      'coordinateSystem': 'WGS84',
      'rulePK': 2,
      'sourceTypeId': 3,
      'hasTurnDetectionDisabled': false,
      'favorite': false,
      'geoPoints': [
        for (final (index, point) in points.indexed)
          {
            'latitude': point.latitude,
            'longitude': point.longitude,
            'elevation': point.elevation,
            'distance': (cumulative[index] * 10).round() / 10,
            'timestamp': null,
          },
      ],
      'courseLines': [
        {'sortOrder': 1, 'numberOfPoints': points.length, 'bearing': 0, 'coordinateSystem': 'WGS84'},
      ],
      'coursePoints': const <Object?>[],
      'boundingBox': {
        'lowerLeft': position(GeoPoint(bounds.south, bounds.west)),
        'upperRight': position(GeoPoint(bounds.north, bounds.east)),
        'lowerLeftLatIsSet': true,
        'lowerLeftLongIsSet': true,
        'upperRightLatIsSet': true,
        'upperRightLongIsSet': true,
      },
      'startPoint': position(points.first),
      'distanceMeter': (cumulative.last * 10).round() / 10,
      'elevationGainMeter': route.stats.ascentMeters.round(),
      'elevationLossMeter': route.stats.descentMeters.round(),
    };
  }

  /// Kurs-ID aus der Antwort (`courseId`), sonst `null`.
  static int? courseID(Object? json) => switch (json) {
    {'courseId': final num id} => id.toInt(),
    _ => null,
  };

  /// Link auf den Kurs in Garmin Connect.
  static Uri link(int courseID) => Uri.https('connect.garmin.com', '/modern/course/$courseID');
}
