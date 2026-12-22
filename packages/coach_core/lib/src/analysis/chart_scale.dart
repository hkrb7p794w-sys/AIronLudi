import 'dart:math' as math;

/// Punkt einer Messreihe für Diagramme (x: km oder Minuten, y: Wert).
typedef SeriesPoint = ({double x, double y});

/// Glatte Achsen für Diagramme (Wunsch vom 21.12.2026: „Diagramme sind unübersichtlich“): Rasterweite 1, 2, 2,5 oder 5
/// mal einer Zehnerpotenz, Grenzen auf dem Raster, damit keine krummen Randwerte („33,3“, „7,2“, „32,5“) neben den
/// Rasterwerten stehen und sich überlagern.
final class ChartScale {
  const ChartScale({required this.min, required this.max, required this.interval});

  /// Achse über [low] bis [high] mit etwa [ticks] Abschnitten; [includesZero] zieht die Achse bis 0.
  factory ChartScale.nice(double low, double high, {int ticks = 4, bool includesZero = false}) {
    var a = math.min(low, high);
    var b = math.max(low, high);
    if (includesZero) {
      a = math.min(a, 0);
      b = math.max(b, 0);
    }
    if (!a.isFinite || !b.isFinite) return const ChartScale(min: 0, max: 1, interval: 1);
    if (b - a < 1e-9) {
      final pad = a.abs() < 1e-9 ? 1.0 : a.abs() * 0.1;
      a -= pad;
      b += pad;
    }
    final interval = niceStep((b - a) / math.max(1, ticks));
    final min = (a / interval + 1e-9).floorToDouble() * interval;
    final max = (b / interval - 1e-9).ceilToDouble() * interval;
    return ChartScale(min: _clean(min), max: _clean(max), interval: interval);
  }

  /// Achse für Zeiten in Sekunden (Pace): Rasterweite 5 s, 10 s, 15 s, 30 s, 1, 2, 5 oder 10 min.
  factory ChartScale.seconds(double low, double high, {int ticks = 4}) {
    final a = math.min(low, high);
    final b = math.max(low, high);
    final raw = math.max(b - a, 1) / math.max(1, ticks);
    const steps = [5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0, 600.0];
    final interval = steps.firstWhere((step) => step >= raw, orElse: () => 600);
    return ChartScale(
      min: (a / interval + 1e-9).floorToDouble() * interval,
      max: math.max(
        (b / interval - 1e-9).ceilToDouble() * interval,
        (a / interval + 1e-9).floorToDouble() * interval + interval,
      ),
      interval: interval,
    );
  }

  /// Rasterweite der x-Achse: Grenzen bleiben die Daten (0 bis Ende), nur die Beschriftung liegt auf glatten Werten.
  static double axisInterval(double span, {int ticks = 5}) => niceStep(span / math.max(1, ticks));

  /// Nächste „runde“ Rasterweite ab [raw]: 1, 2, 2,5, 5 × 10ⁿ.
  static double niceStep(double raw) {
    if (!raw.isFinite || raw <= 0) return 1;
    final exponent = (math.log(raw) / math.ln10).floor();
    final base = math.pow(10, exponent).toDouble();
    final fraction = raw / base;
    final nice = fraction <= 1
        ? 1.0
        : fraction <= 2
        ? 2.0
        : fraction <= 2.5
        ? 2.5
        : fraction <= 5
        ? 5.0
        : 10.0;
    return _clean(nice * base);
  }

  final double min;
  final double max;
  final double interval;

  /// Rasterwerte von [min] bis [max].
  List<double> get ticks => [for (var i = 0; i <= ((max - min) / interval).round(); i++) _clean(min + i * interval)];

  static double _clean(double value) => double.parse(value.toStringAsPrecision(12));
}

/// Aufbereitung verrauschter Messreihen für Diagramme: gleitender Mittelwert und Ausdünnen auf eine lesbare Anzahl
/// Punkte. Die Werte selbst (Mittel, Maximum, Auswertung) rechnen weiter mit der ungeglätteten Reihe.
abstract final class SeriesSmoothing {
  /// Gleitender Mittelwert über ein Fenster von [window] (in x-Einheiten, zentriert). Lücken bleiben Lücken.
  static List<SeriesPoint> movingAverage(List<SeriesPoint> points, double window) {
    if (points.length < 3 || window <= 0) return points;
    final half = window / 2;
    final result = <SeriesPoint>[];
    var start = 0;
    var end = 0;
    var sum = 0.0;
    for (final point in points) {
      while (end < points.length && points[end].x <= point.x + half) {
        sum += points[end].y;
        end++;
      }
      while (points[start].x < point.x - half) {
        sum -= points[start].y;
        start++;
      }
      result.add((x: point.x, y: sum / (end - start)));
    }
    return result;
  }

  /// Höchstens [maxPoints] Punkte: Mittelwert je gleich breitem x-Abschnitt.
  static List<SeriesPoint> downsample(List<SeriesPoint> points, int maxPoints) {
    if (points.length <= maxPoints || maxPoints < 2) return points;
    final first = points.first.x;
    final span = points.last.x - first;
    if (span <= 0) return points;
    final width = span / maxPoints;
    final result = <SeriesPoint>[];
    var bucket = 0;
    var sumX = 0.0;
    var sumY = 0.0;
    var count = 0;
    for (final point in points) {
      final index = math.min(maxPoints - 1, ((point.x - first) / width).floor());
      if (index != bucket && count > 0) {
        result.add((x: sumX / count, y: sumY / count));
        sumX = sumY = 0;
        count = 0;
      }
      bucket = index;
      sumX += point.x;
      sumY += point.y;
      count++;
    }
    if (count > 0) result.add((x: sumX / count, y: sumY / count));
    return result;
  }

  /// Für die Anzeige: glätten über etwa 1/[resolution] der Spanne, dann ausdünnen.
  static List<SeriesPoint> forChart(List<SeriesPoint> points, {int resolution = 120, int maxPoints = 240}) {
    if (points.length < 3) return points;
    final span = points.last.x - points.first.x;
    final smoothed = span > 0 && points.length > resolution ? movingAverage(points, span / resolution) : points;
    return downsample(smoothed, maxPoints);
  }
}
