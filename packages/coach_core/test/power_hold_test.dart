import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Feste Watt (Wunsch vom 21.12.2026).
void main() {
  test('Watt nach Intensität auf 5 W gerundet und begrenzt', () {
    expect(PowerHold.wattsFor(250, 0.65), 165);
    expect(PowerHold.wattsFor(200, 0.9), 180);
    expect(PowerHold.wattsFor(50, 0.55), PowerHold.minWatts);
    expect(PowerHold.clamp(5000), PowerHold.maxWatts);
  });

  test('Schritt nur aus der Auswahl', () {
    expect(PowerHold.step(25), 25);
    expect(PowerHold.step(7), PowerHold.defaultStep);
    expect(PowerHold.step(null), PowerHold.defaultStep);
  });

  test('Anteil der FTP', () {
    expect(PowerHold.percentOfFtp(160, 200), 80);
    expect(PowerHold.percentOfFtp(160, null), isNull);
  });

  test('Einheit: feste Dauer oder offen, ein Segment mit den Watt', () {
    final timed = PowerHold.workout(watts: 180, minutes: 45);
    expect(timed.totalSeconds, 45 * 60);
    expect(timed.segments.single.startWatts, 180);
    expect(timed.at(600)?.targetWatts, 180);
    expect(PowerHold.workout(watts: 180).totalSeconds, PowerHold.openSeconds);
  });
}
