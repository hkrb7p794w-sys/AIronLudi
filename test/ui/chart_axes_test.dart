// Gemeinsame Diagramm-Achsen (Roast B-30): deutsches Zahlenformat, keine krummen Randwerte.
import 'package:aironludi/features/training/training_pages.dart' show formatChange;
import 'package:aironludi/ui/chart_axes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Zeitachse: Randwert direkt neben einer Rasterlinie fällt weg, einer mit Abstand bleibt', () {
    bool crowded(double value) => isCrowdedEdge(value, min: 6, max: 33, interval: 7);
    expect(crowded(6), isTrue); // 7 steht direkt daneben
    expect(crowded(33), isFalse); // 28 ist weit genug weg
    expect(crowded(14), isFalse);
    expect(isCrowdedEdge(33, min: 6, max: 33, interval: 7, minGap: 0.8), isTrue); // lange Beschriftung
  });

  test('Veränderung: gerundete Null ohne Vorzeichen', () {
    expect(formatChange(-0.3, unit: 'ms'), '0 ms');
    expect(formatChange(0.2, unit: 'ms'), '0 ms');
    expect(formatChange(1.6, unit: 'bpm'), '+2 bpm');
    expect(formatChange(-0.4, unit: 'h', digits: 1), '-0,4 h');
  });

  test('Zahlen mit Komma, ganze Zahlen ab Rasterweite 1', () {
    expect(axisNumber(1.35, interval: 0.01), '1,35');
    expect(axisNumber(1.4, interval: 0.1), '1,4');
    expect(axisNumber(300, interval: 100), '300');
    expect(axisNumber(299.6, interval: 50), '300');
  });

  test('Randwerte außerhalb des Rasters entfallen, Rasterwerte bleiben', () {
    // Maximum 467 bei Raster 100 („467“ über „400“): weg.
    expect(isOffGridEdge(467, min: 0, max: 467, interval: 100), isTrue);
    expect(isOffGridEdge(400, min: 0, max: 467, interval: 100), isFalse);
    expect(isOffGridEdge(0, min: 0, max: 467, interval: 100), isFalse);
    // Minimum 1,37 bei Raster 0,02 liegt nicht auf dem Raster … 1,36 schon.
    expect(isOffGridEdge(1.37, min: 1.37, max: 1.5, interval: 0.02), isTrue);
    expect(isOffGridEdge(1.36, min: 1.36, max: 1.5, interval: 0.02), isFalse);
  });

  test('Zeitachse: etwa vier Beschriftungen, nie enger als ein Tag, ohne Randwerte', () {
    expect(dayStep(28), 7);
    expect(dayStep(2), 1);
    final titles = dayAxis(days: 28).sideTitles;
    expect(titles.interval, 7);
    expect(titles.minIncluded || titles.maxIncluded, isFalse);
  });
}
