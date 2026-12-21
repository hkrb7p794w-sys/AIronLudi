import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('ChartScale', () {
    test('runde Rasterweiten', () {
      expect(ChartScale.niceStep(0.7), 1);
      expect(ChartScale.niceStep(1.4), 2);
      expect(ChartScale.niceStep(2.2), 2.5);
      expect(ChartScale.niceStep(3.1), 5);
      expect(ChartScale.niceStep(6.5), 10);
      expect(ChartScale.niceStep(42), 50);
      expect(ChartScale.niceStep(0.03), 0.05);
    });

    test('Grenzen auf dem Raster statt krummer Randwerte', () {
      // Fall aus dem Bildschirmfoto: Geschwindigkeit 7,2 bis 33,3 km/h.
      final speed = ChartScale.nice(7.2, 33.3);
      expect(speed.interval, 10);
      expect(speed.min, 0);
      expect(speed.max, 40);
      expect(speed.ticks, [0, 10, 20, 30, 40]);
      // Höhe −5,4 bis 3,6 m.
      final height = ChartScale.nice(-5.4, 3.6);
      expect(height.interval, 2.5);
      expect(height.min, -7.5);
      expect(height.max, 5);
    });

    test('Null einschließen und flache Reihen', () {
      expect(ChartScale.nice(120, 170, includesZero: true).min, 0);
      final flat = ChartScale.nice(50, 50);
      expect(flat.max, greaterThan(flat.min));
      expect(flat.min, lessThanOrEqualTo(50));
      expect(flat.max, greaterThanOrEqualTo(50));
    });

    test('Pace in Sekunden auf glatten Zeiten', () {
      final pace = ChartScale.seconds(272, 341);
      expect(pace.interval, 30);
      expect(pace.min, 270);
      expect(pace.max, 360);
    });

    test('x-Achse: glatte Beschriftung ohne krummes Ende', () {
      expect(ChartScale.axisInterval(32.5), 10);
      expect(ChartScale.axisInterval(9), 2);
      expect(ChartScale.axisInterval(180), 50);
    });
  });

  group('SeriesSmoothing', () {
    test('gleitender Mittelwert glättet Ausreißer', () {
      final points = [for (var i = 0; i < 11; i++) (x: i.toDouble(), y: i == 5 ? 100.0 : 0.0)];
      final smooth = SeriesSmoothing.movingAverage(points, 4);
      expect(smooth[5].y, closeTo(20, 1e-9));
      expect(smooth[0].y, 0);
      expect(smooth.length, points.length);
    });

    test('ausdünnen hält Spanne und Mittel', () {
      final points = [for (var i = 0; i <= 1000; i++) (x: i / 10, y: 10.0)];
      final thin = SeriesSmoothing.downsample(points, 50);
      expect(thin.length, 50);
      expect(thin.every((point) => point.y == 10), isTrue);
      expect(thin.first.x, lessThan(1.1));
      expect(thin.last.x, greaterThan(98.9));
    });

    test('kurze Reihen bleiben unverändert', () {
      final points = [(x: 0.0, y: 1.0), (x: 1.0, y: 2.0)];
      expect(SeriesSmoothing.forChart(points), points);
    });
  });
}
