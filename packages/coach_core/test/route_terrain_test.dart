import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Gerade Linie nach Norden: [count] Punkte im Abstand von 0,001° (≈ 111 m), optional mit Höhen.
List<GeoPoint> line(int count, {double? Function(int index)? elevation}) => [
  for (var i = 0; i < count; i++) GeoPoint(50 + i * 0.001, 8.5, elevation: elevation?.call(i)),
];

void main() {
  group('RouteTerrain', () {
    test('braucht Höhen, wenn weniger als die Hälfte der Punkte eine hat', () {
      expect(RouteTerrain.needsTerrain(line(4)), isTrue);
      expect(RouteTerrain.needsTerrain(line(4, elevation: (i) => i == 0 ? 10 : null)), isTrue);
      expect(RouteTerrain.needsTerrain(line(4, elevation: (i) => i < 2 ? 10 : null)), isFalse);
      expect(RouteTerrain.needsTerrain(line(4, elevation: (i) => 10)), isFalse);
    });

    test('Stützpunkte alle 50 m, Start und Ziel dabei, ohne Höhen', () {
      final points = line(10, elevation: (i) => 100);
      final samples = RouteTerrain.samples(points);
      final total = RouteTerrain.distances(points).last;
      expect(samples.first.distance, 0);
      expect(samples.first.point.latitude, 50);
      expect(samples.last.distance, total);
      expect(samples.last.point.latitude, closeTo(50.009, 1e-9));
      expect(samples.every((sample) => sample.point.elevation == null), isTrue);
      for (var i = 1; i < samples.length - 1; i++) {
        expect(samples[i].distance - samples[i - 1].distance, closeTo(RouteTerrain.spacing, 1e-6));
      }
      // Ein Stützpunkt liegt auf der Linie zwischen den Punkten (50 m nördlich des Starts).
      expect(Geo.distance(points.first, samples[1].point), closeTo(50, 0.5));
      // ≈ 1001 m: 0, 50 … 950 und das Ziel (ein Stützpunkt bei 1000 m läge zu nah am Ziel).
      expect(samples.length, 21);
    });

    test('lange Strecken: höchstens maxSamples Stützpunkte, Anfragen zu je 400', () {
      // 3 Punkte, ≈ 444 km: bei 50 m wären es fast 9000 Stützpunkte.
      final points = [const GeoPoint(50, 8), const GeoPoint(52, 8), const GeoPoint(54, 8)];
      final samples = RouteTerrain.samples(points);
      expect(samples.length, lessThanOrEqualTo(RouteTerrain.maxSamples));
      expect(samples.length, greaterThan(RouteTerrain.maxSamples - 2));
      final batches = RouteTerrain.batches(samples);
      expect(batches.length, (samples.length / 400).ceil());
      expect(batches.every((batch) => batch.length <= 400), isTrue);
      expect(batches.expand((batch) => batch).length, samples.length);
    });

    test('Höhen der Stützpunkte gehen linear nach Distanz auf alle Punkte', () {
      final points = line(3);
      final samples = [
        (distance: 0.0, point: points[0]),
        (distance: 111.19, point: points[1]),
        (distance: 222.39, point: points[2]),
      ];
      final filled = RouteTerrain.apply(points, samples, [100, null, 120]);
      expect(filled[0].elevation, 100);
      expect(filled[1].elevation, closeTo(110, 0.1));
      expect(filled[2].elevation, 120);
      expect(filled[1].latitude, points[1].latitude);
    });

    test('Lücken am Rand übernehmen die nächste bekannte Höhe', () {
      final points = line(5);
      final samples = RouteTerrain.samples(points);
      final heights = [for (var i = 0; i < samples.length; i++) i < 2 || i > samples.length - 3 ? null : 40.0];
      final filled = RouteTerrain.apply(points, samples, heights);
      expect(filled.map((point) => point.elevation), everyElement(40));
    });

    test('ohne jede Höhe: TerrainUnavailable', () {
      final points = line(3);
      expect(
        () => RouteTerrain.apply(points, RouteTerrain.samples(points), [null, null]),
        throwsA(isA<TerrainUnavailable>()),
      );
    });

    test('flache Datei wird mit Geländehöhen zur Strecke mit Anstieg', () {
      final points = line(20);
      final samples = RouteTerrain.samples(points);
      // Geländemodell: 5 % Steigung.
      final filled = RouteTerrain.apply(points, samples, [for (final sample in samples) 100 + sample.distance * 0.05]);
      final route = IndoorRoute.fromPoints(filled, title: 'Hügel');
      expect(route.hasElevation, isTrue);
      expect(route.at(500).slope, closeTo(5, 0.1));
      expect(route.elevationGain, closeTo(route.length * 0.05, 1));
    });
  });

  group('GpxWriter', () {
    test('schreibt Name, Beschreibung und Höhen, die GpxReader wieder liest', () {
      final points = [
        const GeoPoint(50.1234567, 8.7654321, elevation: 101.26),
        const GeoPoint(50.2, 8.8),
        const GeoPoint(50.3, 8.9, elevation: -2),
      ];
      final text = GpxWriter.xml(name: 'Roth & Hilpoltstein <Solarer Berg>', description: 'Radstrecke', points: points);
      final track = GpxReader.parse(text);
      expect(track.name, 'Roth & Hilpoltstein <Solarer Berg>');
      expect(track.description, 'Radstrecke');
      expect(track.points.length, 3);
      expect(track.points[0].latitude, 50.123457);
      expect(track.points[0].elevation, 101.3);
      expect(track.points[1].elevation, isNull);
      expect(track.points[2].elevation, -2);
    });

    test('gleiche Koordinaten ergeben dieselbe Kennung der Strecke', () {
      final points = line(10, elevation: (i) => i.toDouble());
      final before = IndoorRoute.fromPoints(points, title: 'A');
      final after = IndoorRoute.fromGpx(
        GpxWriter.xml(name: 'A', points: points),
        fallbackTitle: 'A',
      );
      expect(after.hash, before.hash);
    });
  });
}
