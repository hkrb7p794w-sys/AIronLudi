import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// VO2max aus Einheiten und Tageswerten (Garmin maxmet, Health), Wunsch vom 21.12.2026.
void main() {
  const day1 = CalendarDay(2026, 12, 1);
  const day2 = CalendarDay(2026, 12, 10);

  GarminActivity ride(CalendarDay day, double vo2) => GarminActivity(day.day)
    ..typeKey = 'cycling'
    ..startLocal = '${day.iso} 10:00:00'
    ..vo2Max = vo2;

  test('Tageswerte ergänzen die Einheiten und haben am selben Tag Vorrang', () {
    final metrics = [
      DailyMetrics(day1)..vo2MaxCycling = 56,
      DailyMetrics(day2)
        ..vo2Max = 51
        ..vo2MaxCycling = 57,
    ];
    final bike = VO2MaxHistory.combined([ride(day1, 55)], metrics, sport: ActivitySport.bike);
    expect(bike.map((value) => value.value), [56, 57]);
    final run = VO2MaxHistory.combined(const [], metrics, sport: ActivitySport.run);
    expect(run.single.day, day2);
    expect(run.single.value, 51);
  });

  test('ohne Tageswerte wie bisher aus den Einheiten', () {
    final bike = VO2MaxHistory.combined([ride(day1, 55)], const [], sport: ActivitySport.bike);
    expect(bike.single.value, 55);
  });
}
