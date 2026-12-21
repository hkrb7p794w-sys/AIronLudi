import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Radtyp für die Fahrphysik (Wunsch vom 21.12.2026).
void main() {
  double kmh(BikeType bike, {double watts = 200, double grade = 0}) =>
      CyclingPhysics.steadySpeed(watts, grade, RideSetup.forBike(bike)) * 3.6;

  test('gleiche Watt: Zeitfahrrad am schnellsten, Gravel auf Schotter und Trekking langsamer', () {
    expect(kmh(BikeType.triathlon), greaterThan(kmh(BikeType.aero)));
    expect(kmh(BikeType.aero), greaterThan(kmh(BikeType.road)));
    expect(kmh(BikeType.road), greaterThan(kmh(BikeType.gravel)));
    expect(kmh(BikeType.gravel), greaterThan(kmh(BikeType.gravelOffroad)));
    expect(kmh(BikeType.mtb), greaterThan(kmh(BikeType.trekking)));
    // Größenordnung: Rennrad mit 200 W in der Ebene um 33 km/h.
    expect(kmh(BikeType.road), inInclusiveRange(31, 35));
  });

  test('Rennrad entspricht dem bisherigen Standard', () {
    const standard = RideSetup();
    final road = RideSetup.forBike(BikeType.road);
    expect(road.cda, standard.cda);
    expect(road.crr, standard.crr);
    expect(road.bikeKg, standard.bikeKg);
  });

  test('am Berg zählt vor allem das Gewicht', () {
    final road = kmh(BikeType.road, watts: 250, grade: 0.08);
    final mtb = kmh(BikeType.mtb, watts: 250, grade: 0.08);
    expect(road - mtb, lessThan(2));
  });

  test('Wechsel behält den Fahrer, unbekannter Name wird Rennrad', () {
    final setup = RideSetup.forBike(BikeType.road, riderKg: 68).withBike(BikeType.gravel);
    expect(setup.riderKg, 68);
    expect(setup.crr, BikeType.gravel.crr);
    expect(BikeType.parse('gravel'), BikeType.gravel);
    expect(BikeType.parse('xyz'), BikeType.road);
    expect(BikeType.parse(null), BikeType.road);
  });
}
