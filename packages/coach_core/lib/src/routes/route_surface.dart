import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../util/german_format.dart';
import 'geo.dart';
import 'route_planning.dart';
import 'routing_formats.dart';

/// Untergrund eines Wegstücks (aus OSM `surface`, über Valhalla zusammengefasst). Einteilung wie in gängigen
/// Outdoor-Planern (z. B. komoot): Asphalt, Pflaster, befestigt, Schotter, Naturbelag.
enum SurfaceKind {
  /// `paved_smooth`, `paved`: Asphalt, Beton.
  asphalt('Asphalt'),

  /// `paved_rough`: Pflaster, Kopfsteinpflaster, rauer Belag.
  cobbles('Pflaster'),

  /// `compacted`: verdichtete Deckschicht (wassergebundene Wege, Forstautobahn).
  compacted('Befestigt'),

  /// `gravel`: loser Schotter, Splitt.
  gravel('Schotter'),

  /// `dirt`, `path`, `impassable`: Erde, Gras, Waldboden.
  natural('Naturbelag'),

  /// Ohne Angabe in OSM.
  unknown('Unbekannt');

  const SurfaceKind(this._label);

  final String _label;
  String get label => tr(_label);

  static SurfaceKind fromValhalla(Object? value) => switch (value) {
    'paved_smooth' || 'paved' => asphalt,
    'paved_rough' => cobbles,
    'compacted' => compacted,
    'gravel' => gravel,
    'dirt' || 'path' || 'impassable' => natural,
    _ => unknown,
  };

  /// Befestigt (für Rennrad-Prüfungen): Asphalt und Pflaster.
  bool get isPaved => this == asphalt || this == cobbles;
}

/// Wegtyp (aus OSM `highway`, über Valhalla `use`, `road_class`, Belag und SAC-Skala). Einteilung wie in gängigen
/// Outdoor-Planern (z. B. komoot): vom Radweg über Neben- und Hauptstraßen bis zum alpinen Pfad.
enum WayType {
  /// Radweg, auch baulich getrennter Radweg neben der Straße (`cycle_lane=separated`), MTB-Weg.
  cycleway('Radweg'),

  /// Nebenstraße: Wohn-, Erschließungs- und Zufahrtsstraßen, verkehrsberuhigte Bereiche.
  minorRoad('Nebenstraße'),

  /// Straße: Kreis- und Verbindungsstraßen (`tertiary`).
  road('Straße'),

  /// Hauptstraße (`primary`, `secondary`, `trunk`, `motorway`).
  mainRoad('Hauptstraße'),

  /// Feld- und Waldweg (`track`).
  track('Feldweg'),

  /// Fußweg und Gehweg mit festem Belag.
  footway('Fußweg'),

  /// Pfad: Fußweg ohne festen Belag oder Wanderweg (SAC 1–2).
  path('Pfad'),

  /// Alpiner Pfad: ab SAC 3 (anspruchsvolles Bergwandern).
  alpinePath('Alpiner Pfad'),

  /// Treppe.
  steps('Treppe'),

  /// Fähre.
  ferry('Fähre'),

  /// Rampe oder ohne Angabe.
  other('Sonstiges');

  const WayType(this._label);

  final String _label;
  String get label => tr(_label);

  static WayType fromValhalla({
    Object? use,
    Object? roadClass,
    Object? cycleLane,
    SurfaceKind surface = SurfaceKind.unknown,
    int sacScale = 0,
  }) {
    if (sacScale >= 3) return alpinePath;
    switch (use) {
      case 'cycleway' || 'mountain_bike':
        return cycleway;
      case 'footway' || 'sidewalk' || 'pedestrian' || 'path' || 'elevator' || 'pedestrian_crossing':
        return sacScale >= 1 || !(surface.isPaved || surface == SurfaceKind.unknown) ? path : footway;
      case 'steps':
        return steps;
      case 'track':
        return track;
      case 'ferry' || 'rail-ferry':
        return ferry;
      case 'road' ||
          'living_street' ||
          'service_road' ||
          'alley' ||
          'driveway' ||
          'parking_aisle' ||
          'culdesac' ||
          'turn_channel':
        if (cycleLane == 'separated') return cycleway;
        return switch (roadClass) {
          'motorway' || 'trunk' || 'primary' || 'secondary' => mainRoad,
          'tertiary' => road,
          _ => minorRoad,
        };
      default:
        return other;
    }
  }
}

/// Ein Stück der Route mit gleichem Belag und gleicher Wegart, in Metern ab dem Start.
final class SurfaceSegment {
  const SurfaceSegment({
    required this.startMeters,
    required this.endMeters,
    required this.surface,
    required this.way,
    this.sacScale = 0,
  });

  final double startMeters;
  final double endMeters;
  final SurfaceKind surface;
  final WayType way;

  /// Schwierigkeit von Wanderwegen (OSM `sac_scale`, 0 = ohne, 1 = Wanderweg … 6 = schwieriges Alpinwandern).
  final int sacScale;

  double get lengthMeters => endMeters - startMeters;

  bool sameKind(SurfaceSegment other) => other.surface == surface && other.way == way && other.sacScale == sacScale;
}

/// Anteil einer Kategorie an der Route.
final class SurfaceShare<T> {
  const SurfaceShare(this.kind, this.meters, this.fraction);

  final T kind;
  final double meters;

  /// 0…1 der ausgewerteten Strecke.
  final double fraction;
}

/// Aufschlüsselung einer Route nach Belag und Wegart (wie das farbige Band unter dem Höhenprofil).
final class RouteSurface {
  RouteSurface(List<SurfaceSegment> segments) : segments = List.unmodifiable(_merged(segments));

  static final empty = RouteSurface(const []);

  final List<SurfaceSegment> segments;

  bool get isEmpty => segments.isEmpty;

  double get totalMeters => segments.fold(0.0, (sum, segment) => sum + segment.lengthMeters);

  /// Anteile je Belag, größter zuerst (ohne leere).
  List<SurfaceShare<SurfaceKind>> get surfaces => _shares(SurfaceKind.values, (segment) => segment.surface);

  /// Anteile je Wegart, größter zuerst (ohne leere).
  List<SurfaceShare<WayType>> get ways => _shares(WayType.values, (segment) => segment.way);

  /// Anteil (0…1) der Strecke auf Belägen, die [test] erfüllen; Unbekanntes zählt nicht mit.
  double shareWhere(bool Function(SurfaceSegment segment) test) {
    final known = segments.where((segment) => segment.surface != SurfaceKind.unknown);
    final total = known.fold(0.0, (sum, segment) => sum + segment.lengthMeters);
    if (total <= 0) return 0;
    return known.where(test).fold(0.0, (sum, segment) => sum + segment.lengthMeters) / total;
  }

  /// Höchste Wanderweg-Schwierigkeit (SAC) auf mindestens [minMeters] Strecke.
  int maxSacScale({double minMeters = 100}) {
    final meters = <int, double>{};
    for (final segment in segments) {
      meters[segment.sacScale] = (meters[segment.sacScale] ?? 0) + segment.lengthMeters;
    }
    return meters.entries.where((entry) => entry.value >= minMeters).map((entry) => entry.key).fold(0, math.max);
  }

  /// Linienstücke der Route ([points]), deren Wegstück [test] erfüllt – zum Hervorheben auf der Karte. Die Grenzen
  /// werden auf der Linie zwischen zwei Punkten eingesetzt.
  List<List<GeoPoint>> lines(List<GeoPoint> points, bool Function(SurfaceSegment segment) test) {
    if (points.length < 2) return const [];
    final cumulative = Geo.cumulative(points);
    final scale = totalMeters > 0 ? cumulative.last / totalMeters : 1.0;
    final result = <List<GeoPoint>>[];
    for (final segment in segments.where(test)) {
      final from = segment.startMeters * scale;
      final to = segment.endMeters * scale;
      final line = <GeoPoint>[_at(points, cumulative, from)];
      for (var index = 0; index < points.length; index++) {
        if (cumulative[index] > from && cumulative[index] < to) line.add(points[index]);
      }
      line.add(_at(points, cumulative, to));
      // Aneinanderstoßende Stücke zu einer Linie verbinden.
      if (result.isNotEmpty && Geo.distance(result.last.last, line.first) < 0.5) {
        result.last.addAll(line.skip(1));
      } else {
        result.add(line);
      }
    }
    return result;
  }

  static GeoPoint _at(List<GeoPoint> points, List<double> cumulative, double meters) {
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

  List<SurfaceShare<T>> _shares<T>(List<T> kinds, T Function(SurfaceSegment) kindOf) {
    final total = totalMeters;
    if (total <= 0) return const [];
    final meters = <T, double>{};
    for (final segment in segments) {
      meters[kindOf(segment)] = (meters[kindOf(segment)] ?? 0) + segment.lengthMeters;
    }
    return [
      for (final kind in kinds)
        if ((meters[kind] ?? 0) > 0) SurfaceShare(kind, meters[kind]!, meters[kind]! / total),
    ]..sort((a, b) => b.meters.compareTo(a.meters));
  }

  /// Nebeneinanderliegende Stücke gleicher Art zusammenfassen.
  static List<SurfaceSegment> _merged(List<SurfaceSegment> segments) {
    final result = <SurfaceSegment>[];
    for (final segment in segments) {
      if (segment.lengthMeters <= 0) continue;
      final last = result.lastOrNull;
      if (last != null && last.sameKind(segment)) {
        result[result.length - 1] = SurfaceSegment(
          startMeters: last.startMeters,
          endMeters: segment.endMeters,
          surface: last.surface,
          way: last.way,
          sacScale: last.sacScale,
        );
      } else {
        result.add(segment);
      }
    }
    return result;
  }
}

/// Liefert die Aufschlüsselung einer Route (wirft [RoutingUnavailable] oder [NoRouteFound]).
abstract interface class RouteSurfaceSource {
  Future<RouteSurface> surface(List<GeoPoint> points, {required RouteDiscipline discipline});
}

/// Valhalla `trace_attributes` (Map-Matching der Linie auf das OSM-Wegenetz) auf dem Server der FOSSGIS.
abstract final class ValhallaTraceFormat {
  static final uri = Uri.parse('https://valhalla1.openstreetmap.de/trace_attributes');

  /// Abstand der Punkte für das Map-Matching: Vereinfachte Linien (gespeicherte Routen, Luftlinie beim Zeichnen)
  /// haben auf geraden Stücken Punkte im Abstand von Hunderten Metern – damit findet `map_snap` keinen Weg
  /// (im Echttest am 22.12.2026: Fehler 444 bei 2 km Abstand).
  static const spacingMeters = 30.0;

  /// Höchstens so lange Stücke je Anfrage (Grenze des Servers für Map-Matching: 200 km).
  static const maxChunkMeters = 100000.0;

  /// Höchstens so viele Punkte je Anfrage (sonst gröberer Abstand).
  static const maxPoints = 4000;

  /// Teilt die Route in Stücke für je eine Anfrage; das Ende eines Stücks ist der Anfang des nächsten.
  static List<List<GeoPoint>> chunks(List<GeoPoint> points) {
    if (points.length < 2) return const [];
    final cumulative = Geo.cumulative(points);
    final result = <List<GeoPoint>>[];
    var current = <GeoPoint>[points.first];
    var chunkStart = 0.0;
    for (var index = 1; index < points.length; index++) {
      current.add(points[index]);
      if (cumulative[index] - chunkStart >= maxChunkMeters && index < points.length - 1) {
        result.add(current);
        current = [points[index]];
        chunkStart = cumulative[index];
      }
    }
    if (current.length >= 2) result.add(current);
    return result;
  }

  /// Punkte so ergänzen, dass zwischen zwei Punkten höchstens [spacingMeters] liegen (bzw. gröber bei langen
  /// Strecken, damit es höchstens [maxPoints] werden).
  static List<GeoPoint> densified(List<GeoPoint> points) {
    if (points.length < 2) return points;
    final spacing = math.max(spacingMeters, Geo.length(points) / maxPoints);
    final result = <GeoPoint>[points.first];
    for (var index = 1; index < points.length; index++) {
      final from = points[index - 1];
      final to = points[index];
      final gap = Geo.distance(from, to);
      final steps = (gap / spacing).ceil();
      for (var step = 1; step < steps; step++) {
        final fraction = step / steps;
        result.add(
          GeoPoint(
            from.latitude + (to.latitude - from.latitude) * fraction,
            from.longitude + (to.longitude - from.longitude) * fraction,
          ),
        );
      }
      result.add(GeoPoint(to.latitude, to.longitude));
    }
    return result;
  }

  static Map<String, Object?> body(List<GeoPoint> points, {required RouteDiscipline discipline}) => {
    'encoded_polyline': Geo.encodePolyline(densified(points)),
    'shape_format': 'polyline6',
    'costing': discipline.isBike ? 'bicycle' : 'pedestrian',
    // Die Linie stammt nicht immer von Valhalla (BRouter, gezeichnet, vereinfacht gespeichert): Punkte einrasten.
    'shape_match': 'map_snap',
    'filters': {
      'attributes': ['edge.length', 'edge.surface', 'edge.use', 'edge.road_class', 'edge.cycle_lane', 'edge.sac_scale'],
      'action': 'include',
    },
    // Zu Fuß sind auch Wege mit höherer SAC-Skala erlaubt, sonst passt die Linie nicht aufs Netz.
    if (discipline.onFoot)
      'costing_options': {
        'pedestrian': {'max_hiking_difficulty': 6},
      },
    'units': 'kilometers',
  };

  /// Stücke ab [offsetMeters]; die Längen werden auf [lengthMeters] (Länge der eigenen Linie) gestreckt, damit das
  /// Band genau unter das Höhenprofil passt.
  static List<SurfaceSegment> parse(Object? json, {required double lengthMeters, double offsetMeters = 0}) {
    if (json is! Map) throw RoutingUnavailable(tr('Wegdaten unlesbar.'));
    if (json['error'] != null || json['error_code'] != null) {
      final code = json['error_code'];
      final detail = '${json['error'] ?? ''}';
      if (code is num && code >= 400 && code < 500) throw NoRouteFound(tr('Wegdaten nicht gefunden.'), detail: detail);
      throw RoutingUnavailable(tr('Die Wegdaten sind gerade nicht abrufbar.'), detail: detail);
    }
    final edges = json['edges'];
    if (edges is! List) throw RoutingUnavailable(tr('Wegdaten ohne Wegstücke.'));
    final raw = <({double length, SurfaceKind surface, WayType way, int sac})>[
      for (final edge in edges)
        if (edge case {'length': final num kilometers} when kilometers > 0)
          (
            length: kilometers * 1000,
            surface: SurfaceKind.fromValhalla(edge['surface']),
            way: WayType.fromValhalla(
              use: edge['use'],
              roadClass: edge['road_class'],
              cycleLane: edge['cycle_lane'],
              surface: SurfaceKind.fromValhalla(edge['surface']),
              sacScale: edge['sac_scale'] is num ? (edge['sac_scale'] as num).toInt() : 0,
            ),
            sac: edge['sac_scale'] is num ? (edge['sac_scale'] as num).toInt().clamp(0, 6) : 0,
          ),
    ];
    final total = raw.fold(0.0, (sum, edge) => sum + edge.length);
    if (total <= 0) return const [];
    final scale = lengthMeters > 0 ? lengthMeters / total : 1.0;
    var position = offsetMeters;
    return [
      for (final edge in raw)
        SurfaceSegment(
          startMeters: position,
          endMeters: position += edge.length * scale,
          surface: edge.surface,
          way: edge.way,
          sacScale: edge.sac,
        ),
    ];
  }
}

/// Schwierigkeitsstufe einer Route.
enum DifficultyLevel {
  easy('Leicht'),
  moderate('Mittelschwer'),
  hard('Schwer');

  const DifficultyLevel(this._label);

  final String _label;
  String get label => tr(_label);

  DifficultyLevel max(DifficultyLevel other) => index >= other.index ? this : other;
}

/// Schwierigkeit einer Route aus Kondition (Länge und Höhenmeter) und Technik (Steilheit, Belag, Wanderweg-Skala).
/// Regeln deterministisch, Begründung in `docs/decisions.md` („Untergrund und Schwierigkeit“).
final class RouteDifficulty {
  const RouteDifficulty({
    required this.discipline,
    required this.fitness,
    required this.technique,
    required this.reasons,
    this.steepestPercent,
  });

  final RouteDiscipline discipline;

  /// Kondition: Leistungskilometer gegen die Grenzen der Disziplin.
  final DifficultyLevel fitness;

  /// Technik: Steilheit, Belag (Rennrad) und Wanderweg-Skala (zu Fuß).
  final DifficultyLevel technique;

  /// Kurze Begründungen, wichtigste zuerst.
  final List<String> reasons;

  /// Steilstes Stück über [gradeWindowMeters] in Prozent (ohne Höhen: `null`).
  final double? steepestPercent;

  DifficultyLevel get level => fitness.max(technique);

  /// Kurzbeschreibung der Kondition.
  String get fitnessText => switch (fitness) {
    DifficultyLevel.easy => tr('Für jedes Fitnesslevel'),
    DifficultyLevel.moderate => tr('Gute Grundkondition nötig'),
    DifficultyLevel.hard => tr('Sehr gute Kondition nötig'),
  };

  /// Kurzbeschreibung der Technik, zu Fuß und mit dem Rad verschieden.
  String get techniqueText => switch ((technique, discipline.onFoot)) {
    (DifficultyLevel.easy, true) => tr('Gut begehbare Wege'),
    (DifficultyLevel.easy, false) => tr('Gut befahrbare Wege'),
    (DifficultyLevel.moderate, true) => tr('Stellenweise steil oder uneben'),
    (DifficultyLevel.moderate, false) => tr('Stellenweise anspruchsvoll, etwas Fahrtechnik hilft'),
    (DifficultyLevel.hard, true) => tr('Trittsicherheit und Erfahrung nötig'),
    (DifficultyLevel.hard, false) => tr('Anspruchsvoll, sichere Fahrtechnik nötig'),
  };

  /// Länge, über die die Steigung gemessen wird (kürzere Rampen sind meist Messfehler im Geländemodell).
  static const gradeWindowMeters = 100.0;

  /// Leistungskilometer: Strecke plus Höhenmeter umgerechnet. Zu Fuß 100 hm = 1 km (Faustregel im Wanderwesen),
  /// mit dem Rad 1000 hm ≈ 25 km Ebene (etwa eine Stunde mehr bei mittlerem Tempo).
  static double effortKilometers(RouteDiscipline discipline, double distanceMeters, double ascentMeters) =>
      distanceMeters / 1000 + ascentMeters / (discipline.isBike ? 40 : 100);

  /// Grenzen der Leistungskilometer: bis zur ersten leicht, über der zweiten schwer.
  static (double easy, double hard) effortLimits(RouteDiscipline discipline) => switch (discipline) {
    RouteDiscipline.walk => (6, 15),
    RouteDiscipline.run => (12, 25),
    RouteDiscipline.gravel => (40, 90),
    RouteDiscipline.roadBike => (50, 110),
  };

  /// Steigungsgrenzen in Prozent: ab der ersten mittel, ab der zweiten schwer.
  static (double moderate, double hard) gradeLimits(RouteDiscipline discipline) =>
      discipline.isBike ? (10, 15) : (15, 25);

  static RouteDifficulty of({
    required RouteDiscipline discipline,
    required List<GeoPoint> points,
    RouteSurface? surface,
  }) {
    final stats = RouteStats.of(points);
    final reasons = <String>[];
    final effort = effortKilometers(discipline, stats.distanceMeters, stats.ascentMeters);
    final (easyEffort, hardEffort) = effortLimits(discipline);
    final fitness = effort > hardEffort
        ? DifficultyLevel.hard
        : effort > easyEffort
        ? DifficultyLevel.moderate
        : DifficultyLevel.easy;
    final km = GermanFormat.mark((stats.distanceMeters / 1000).toStringAsFixed(stats.distanceMeters < 10000 ? 1 : 0));
    final ascent = stats.hasElevation ? tr(' und {0} hm', [stats.ascentMeters.round()]) : '';
    reasons.add('$km km$ascent');

    var technique = DifficultyLevel.easy;
    final steepest = steepestGrade(points);
    if (steepest != null) {
      final (moderateGrade, hardGrade) = gradeLimits(discipline);
      final percent = steepest.round();
      if (steepest >= hardGrade) {
        technique = DifficultyLevel.hard;
        reasons.add(tr('Sehr steile Stücke (bis {0} %)', [percent]));
      } else if (steepest >= moderateGrade) {
        technique = DifficultyLevel.moderate;
        reasons.add(tr('Steile Stücke (bis {0} %)', [percent]));
      }
    }
    if (surface != null && !surface.isEmpty) {
      switch (discipline) {
        case RouteDiscipline.roadBike:
          final unpaved = surface.shareWhere((segment) => !segment.surface.isPaved);
          final cobbles = surface.shareWhere((segment) => segment.surface == SurfaceKind.cobbles);
          if (unpaved > 0.2) {
            technique = technique.max(DifficultyLevel.hard);
            reasons.add(tr('{0} unbefestigt – mit dem Rennrad mühsam', [_percent(unpaved)]));
          } else if (unpaved > 0.05) {
            technique = technique.max(DifficultyLevel.moderate);
            reasons.add(tr('{0} unbefestigt', [_percent(unpaved)]));
          }
          if (cobbles > 0.15) {
            technique = technique.max(DifficultyLevel.moderate);
            reasons.add(tr('{0} Pflaster', [_percent(cobbles)]));
          }
        case RouteDiscipline.gravel:
          final natural = surface.shareWhere((segment) => segment.surface == SurfaceKind.natural);
          final trails = surface.segments
              .where((segment) => segment.way == WayType.path || segment.way == WayType.alpinePath)
              .fold(0.0, (sum, segment) => sum + segment.lengthMeters);
          if (natural > 0.4 || trails > 3000) {
            technique = technique.max(DifficultyLevel.moderate);
            reasons.add(tr('Viel Naturbelag und Pfade'));
          }
        case RouteDiscipline.run || RouteDiscipline.walk:
          final sac = surface.maxSacScale();
          if (sac >= 3) {
            technique = technique.max(DifficultyLevel.hard);
            reasons.add(tr('Anspruchsvolle Bergwege (SAC {0})', [sac]));
          } else if (sac == 2) {
            technique = technique.max(DifficultyLevel.moderate);
            reasons.add(tr('Bergwege (SAC 2)'));
          }
          final steps = surface.segments
              .where((segment) => segment.way == WayType.steps)
              .fold(0.0, (sum, segment) => sum + segment.lengthMeters);
          if (steps >= 200) reasons.add(tr('{0} m Treppen', [steps.round()]));
      }
    }
    return RouteDifficulty(
      discipline: discipline,
      fitness: fitness,
      technique: technique,
      reasons: reasons,
      steepestPercent: steepest,
    );
  }

  /// Größte Steigung oder größtes Gefälle in Prozent über [gradeWindowMeters] (geglättete Höhen); ohne Höhen `null`.
  static double? steepestGrade(List<GeoPoint> points) {
    if (points.length < 2 || points.any((point) => point.elevation == null)) return null;
    final elevations = RouteStats.smoothedElevations(points);
    final cumulative = Geo.cumulative(points);
    if (cumulative.last < gradeWindowMeters) return null;
    var best = 0.0;
    var end = 0;
    for (var start = 0; start < points.length; start++) {
      while (end < points.length && cumulative[end] - cumulative[start] < gradeWindowMeters) {
        end++;
      }
      if (end >= points.length) break;
      final run = cumulative[end] - cumulative[start];
      final rise = (elevations[end]! - elevations[start]!).abs();
      best = math.max(best, rise / run * 100);
    }
    return best;
  }

  static String _percent(double fraction) => GermanFormat.percent((fraction * 100).round());
}
