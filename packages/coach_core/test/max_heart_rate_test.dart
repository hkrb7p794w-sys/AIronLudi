// Eine Regel für die maximale Herzfrequenz (Inkonsistenz I-1): Herzfrequenz-Seite, Belastung und Live-Puls.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('MaxHeartRate.resolve', () {
    test('eigener Wert vor allem anderen', () {
      expect(MaxHeartRate.resolve(own: 186, confirmed: 192, watch: 195, peak: 199, age: 40), (
        value: 186,
        source: MaxHeartRateSource.own,
      ));
    });

    test('größerer von Messwert und Uhr, bei Gleichstand der Messwert (wie Swift)', () {
      expect(MaxHeartRate.resolve(confirmed: 192, watch: 188), (value: 192, source: MaxHeartRateSource.measured));
      expect(MaxHeartRate.resolve(confirmed: 186, watch: 190), (value: 190, source: MaxHeartRateSource.watch));
      expect(MaxHeartRate.resolve(confirmed: 190, watch: 190), (value: 190, source: MaxHeartRateSource.measured));
      expect(MaxHeartRate.resolve(watch: 188, age: 40), (value: 188, source: MaxHeartRateSource.watch));
    });

    test('unbestätigter Höchstwert nur ohne Messwert und Uhr, Alter zuletzt', () {
      expect(MaxHeartRate.resolve(peak: 201, age: 40), (value: 201, source: MaxHeartRateSource.peak));
      expect(MaxHeartRate.resolve(confirmed: 186, peak: 201), (value: 186, source: MaxHeartRateSource.measured));
      // 208 − 0,7 × 40 = 180
      expect(MaxHeartRate.resolve(age: 40), (value: 180, source: MaxHeartRateSource.estimate));
      // 208 − 0,7 × 35 = 183,5 → 184
      expect(MaxHeartRate.resolve(age: 35)?.value, 184);
    });

    test('unplausible Angaben zählen nicht', () {
      // 0 = „automatisch“ in den Einstellungen; 60 ist kein Höchstpuls der Uhr.
      expect(MaxHeartRate.resolve(own: 0, watch: 60, age: 30)?.source, MaxHeartRateSource.estimate);
      expect(MaxHeartRate.resolve(watch: 0, confirmed: 150)?.source, MaxHeartRateSource.measured);
      expect(MaxHeartRate.resolve(age: 5), isNull);
      expect(MaxHeartRate.resolve(), isNull);
    });

    test('Bezeichnungen wie auf der Herzfrequenz-Seite', () {
      expect(MaxHeartRateSource.values.map((source) => source.label), [
        'eigener Wert',
        'bestätigter Messwert (12 Monate)',
        'Einstellung der Uhr',
        'unbestätigter Höchstwert',
        'geschätzt aus dem Alter',
      ]);
    });
  });

  test('MaxHeartRate.of: dieselbe Zahl für Seite, Belastung und Live-Puls', () {
    const today = CalendarDay(2026, 11, 20);
    GarminActivity run(int id, int max) => GarminActivity(id)
      ..typeKey = 'running'
      ..startLocal = '2026-10-0$id 07:00:00'
      ..maxHeartRate = max.toDouble();
    final activities = [run(1, 188), run(2, 187)];
    final watch = JsonValue.parse(
      '[{"sport": "DEFAULT", "zone1Floor": 95, "zone2Floor": 114, "zone3Floor": 133, "zone4Floor": 152, '
      '"zone5Floor": 171, "maxHeartRateUsed": 186}]',
    );
    const overrides = HeartRateOverrides();
    final shared = MaxHeartRate.of(
      overrides: overrides,
      activities: activities,
      watchZonesJSON: watch,
      today: today,
      age: 40,
    );
    expect(shared, (value: 188, source: MaxHeartRateSource.measured));
    final page = HeartRateZoneCalculator.report(
      activities: activities,
      watchZonesJSON: watch,
      profile: null,
      overrides: overrides,
      today: today,
      age: 40,
    );
    expect((page.maxHeartRate, page.maxHeartRateSource), (shared?.value, shared?.source));
    expect(
      HeartRateStrain.maxHeartRate(
        overrides: overrides,
        activities: activities,
        watchZonesJSON: watch,
        today: today,
        age: 40,
      ),
      188,
    );
  });
}
