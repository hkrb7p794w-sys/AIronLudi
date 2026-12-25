/// Höhen aus dem Geländemodell für Strecken in AIronQuads (Entscheidung vom 13.12.2026).
///
/// Viele Veranstalter-Dateien haben keine Höhen (Karten-Apps, manche Rennstrecken) oder springende GPS-Höhen. Dann
/// holt die App die Höhen über den Höhendienst des Routenplaners (Valhalla, höchstens
/// [ValhallaFormat.maxHeightPoints] Punkte je Anfrage): Stützpunkte etwa alle [spacing] Meter entlang der Strecke,
/// dazwischen linear nach der Distanz. So bekommt auch eine flache Datei echte Anstiege.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../routes/geo.dart';
import '../routes/routing_formats.dart';

/// Stützpunkt für die Höhenabfrage: Ort und Distanz ab Start.
typedef TerrainSample = ({double distance, GeoPoint point});

/// Fehler, wenn das Geländemodell für die Strecke keine Höhen liefert.
final class TerrainUnavailable implements Exception {
  const TerrainUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract final class RouteTerrain {
  /// Abstand der Stützpunkte in Metern; feiner bringt bei Geländemodellen mit 30 m Raster nichts.
  static const spacing = 50.0;

  /// Höchstens so viele Stützpunkte (180 km Radstrecke bei 50 m: 3600, also neun Anfragen).
  static const maxSamples = 4000;

  /// Punkte je Anfrage an den Höhendienst.
  static const batchSize = ValhallaFormat.maxHeightPoints;

  /// Ob die Strecke Höhen aus dem Geländemodell braucht: weniger als die Hälfte der Punkte hat eine Höhe.
  static bool needsTerrain(List<GeoPoint> points) =>
      points.where((point) => point.elevation != null).length * 2 < points.length;

  /// Distanz ab Start je Punkt in Metern.
  static List<double> distances(List<GeoPoint> points) {
    final result = List<double>.filled(points.length, 0);
    for (var index = 1; index < points.length; index++) {
      result[index] = result[index - 1] + Geo.distance(points[index - 1], points[index]);
    }
    return result;
  }

  /// Stützpunkte entlang der Strecke: Start, alle [spacing] Meter (bei sehr langen Strecken weiter) und Ziel.
  static List<TerrainSample> samples(List<GeoPoint> points) {
    if (points.isEmpty) return const [];
    final along = distances(points);
    final total = along.last;
    if (total <= 0) return [(distance: 0, point: _plain(points.first))];
    final step = math.max(spacing, total / (maxSamples - 1));
    final result = <TerrainSample>[];
    var segment = 0;
    for (var meters = 0.0; meters < total - step / 4; meters += step) {
      while (segment < points.length - 2 && along[segment + 1] < meters) {
        segment += 1;
      }
      result.add((distance: meters, point: _between(points, along, segment, meters)));
    }
    result.add((distance: total, point: _plain(points.last)));
    return result;
  }

  /// Gruppen für den Höhendienst (je höchstens [batchSize] Punkte).
  static List<List<GeoPoint>> batches(List<TerrainSample> samples) => [
    for (var start = 0; start < samples.length; start += batchSize)
      [for (final sample in samples.skip(start).take(batchSize)) sample.point],
  ];

  /// Strecke mit den Punkten von [points] und allen Stützpunkten, Höhen aus [heights]. Für gespeicherte Routen, deren
  /// Punkte zu weit auseinanderliegen, um Hügel dazwischen zu zeigen. Wirft [TerrainUnavailable] ohne Höhen.
  static List<GeoPoint> refine(List<GeoPoint> points, List<TerrainSample> samples, List<double?> heights) {
    final along = distances(points);
    final merged = <GeoPoint>[];
    var next = 0;
    for (var index = 0; index < points.length; index++) {
      while (next < samples.length && samples[next].distance < along[index] - 1) {
        if (index > 0 && samples[next].distance > along[index - 1] + 1) merged.add(samples[next].point);
        next += 1;
      }
      merged.add(points[index]);
    }
    return apply(merged, samples, heights);
  }

  /// Überträgt die Höhen der Stützpunkte ([heights], gleiche Reihenfolge wie [samples]) auf alle Punkte. Lücken im
  /// Geländemodell (Wasser, Rand) werden linear überbrückt. Wirft [TerrainUnavailable], wenn keine Höhe kam.
  static List<GeoPoint> apply(List<GeoPoint> points, List<TerrainSample> samples, List<double?> heights) {
    final known = [
      for (var index = 0; index < samples.length && index < heights.length; index++)
        if (heights[index] case final height? when height.isFinite) (distance: samples[index].distance, height: height),
    ];
    if (known.isEmpty) throw TerrainUnavailable(tr('Für diese Strecke gibt es keine Höhendaten.'));
    final along = distances(points);
    var next = 0;
    return [
      for (var index = 0; index < points.length; index++)
        points[index].withElevation(() {
          final meters = along[index];
          while (next < known.length - 1 && known[next + 1].distance <= meters) {
            next += 1;
          }
          final before = known[next];
          if (meters <= before.distance || next == known.length - 1) return _round(before.height);
          final after = known[next + 1];
          final share = (meters - before.distance) / (after.distance - before.distance);
          return _round(before.height + (after.height - before.height) * share);
        }()),
    ];
  }

  static GeoPoint _plain(GeoPoint point) => GeoPoint(point.latitude, point.longitude);

  static GeoPoint _between(List<GeoPoint> points, List<double> along, int segment, double meters) {
    final a = points[segment];
    final b = points[segment + 1];
    final length = along[segment + 1] - along[segment];
    final share = length <= 0 ? 0.0 : ((meters - along[segment]) / length).clamp(0.0, 1.0);
    return GeoPoint(a.latitude + (b.latitude - a.latitude) * share, a.longitude + (b.longitude - a.longitude) * share);
  }

  static double _round(double value) => (value * 10).round() / 10;
}
