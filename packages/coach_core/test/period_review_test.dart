import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  GarminActivity activity(int id, String type, String day, double kilometers, double minutes) => GarminActivity(id)
    ..typeKey = type
    ..startLocal = '$day 08:00:00'
    ..durationSeconds = minutes * 60
    ..distanceMeters = kilometers * 1000;
  GymItem gym(DateTime start, {int? minutes = 60, double volume = 5000}) =>
      GymItem(id: '$start', title: 'Push', start: start, minutes: minutes, sets: 10, volumeKg: volume);

  test('Zeiträume: Grenzen, Wechsel, Titel', () {
    const february = ReviewPeriod.month(2028, 2);
    expect((february.start.iso, february.end.iso, february.title), ('2028-02-01', '2028-02-29', 'Februar 2028'));
    expect(const ReviewPeriod.month(2026, 1).previous, const ReviewPeriod.month(2025, 12));
    expect(const ReviewPeriod.month(2026, 12).next, const ReviewPeriod.month(2027, 1));
    const year = ReviewPeriod.year(2026);
    expect((year.start.iso, year.end.iso, year.title, year.previous.year), ('2026-01-01', '2026-12-31', '2026', 2025));
  });

  test('laufender Monat gegen denselben Abschnitt; Gym ohne Uhr zählt mit eigener Dauer', () {
    final review = PeriodReview.of(
      const ReviewPeriod.month(2026, 12),
      today: const CalendarDay(2026, 12, 10),
      activities: [
        activity(1, 'running', '2026-11-05', 10, 60),
        activity(2, 'running', '2026-11-20', 30, 180), // nach dem 10. des Vormonats
        activity(3, 'running', '2026-12-01', 12, 60),
        activity(4, 'cycling', '2026-12-02', 50, 120),
        activity(5, 'cycling', '2026-12-02', 50, 120)..parallelOf = 4,
        activity(6, 'strength_training', '2026-12-04', 0, 50),
      ],
      gym: [
        gym(DateTime(2026, 12, 3, 18), minutes: 45),
        gym(DateTime(2026, 12, 4, 18), minutes: 45), // schon von der Uhr
      ],
      days: [
        DailyMetrics(const CalendarDay(2026, 11, 3))..sleepSeconds = 7 * 3600,
        DailyMetrics(const CalendarDay(2026, 12, 3))..sleepSeconds = 7.5 * 3600,
      ],
    );
    expect(review.isRunning, isTrue);
    expect((review.now.sessions, review.now.minutes), (4, 60 + 120 + 50 + 45));
    expect((review.before.sessions, review.before.minutes), (1, 60));
    expect(review.now.kilometers, {ActivitySport.run: 12, ActivitySport.bike: 50});
    expect((review.activeDays, review.days, review.longestStreak), (4, 10, 4));
    expect(review.gymVolumeKg, 10000);
    expect(review.longest[ActivitySport.bike]!.id, 4);
    expect([for (final bar in review.bars) bar.start.day], [1, 7, 14, 21, 28]);
    expect([for (final bar in review.bars) bar.minutes], [275, 0, 0, 0, 0]);
    expect(review.highlights.first, '4,6-mal so viel Trainingszeit wie im selben Abschnitt des Vormonats.');
    expect(review.highlights[1], 'Im Schnitt 30 min mehr Schlaf als im selben Abschnitt des Vormonats.');
  });

  test('ganzes Jahr: zwölf Monate; 31. gegen kürzeren Vormonat; leer', () {
    final year = PeriodReview.of(
      const ReviewPeriod.year(2025),
      today: const CalendarDay(2026, 12, 10),
      activities: [activity(1, 'running', '2025-03-31', 10, 60), activity(2, 'running', '2024-12-31', 10, 60)],
      gym: const [],
      days: const [],
    );
    expect(year.bars, hasLength(12));
    expect(year.bars[2].minutes, 60);
    expect((year.isRunning, year.before.sessions, year.days), (false, 1, 365));
    expect(year.highlights, ['Etwa so viel Trainingszeit wie im Vorjahr.']);
    final march = PeriodReview.of(
      const ReviewPeriod.month(2026, 3),
      today: const CalendarDay(2026, 3, 31),
      activities: [activity(1, 'running', '2026-03-01', 10, 60)],
      gym: const [],
      days: const [],
    );
    expect(march.before.sessions, 0, reason: 'der 1. März zählt nicht zum Februar');
    expect(march.isEmpty, isFalse);
  });
  test('ab dem Dreifachen „-mal so viel“, darunter Prozent', () {
    String first(double minutes) => PeriodReview.of(
      const ReviewPeriod.month(2026, 11),
      today: const CalendarDay(2026, 12, 10),
      activities: [activity(1, 'running', '2026-10-05', 10, 60), activity(2, 'running', '2026-11-05', 10, minutes)],
      gym: const [],
      days: const [],
    ).highlights.first;
    expect(first(179), '198 % mehr Trainingszeit als im Vormonat.');
    expect(first(180), '3-mal so viel Trainingszeit wie im Vormonat.');
    expect(first(450), '7,5-mal so viel Trainingszeit wie im Vormonat.');
  });
}
