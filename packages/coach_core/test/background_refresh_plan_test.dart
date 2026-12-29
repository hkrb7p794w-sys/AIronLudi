// Planung des Hintergrundabrufs: tagsüber alle 2 Stunden, nachts auf den Morgen nach der Aufstehzeit. Die Fälle
// rechnen in UTC, damit sie in jeder Zeitzone des Rechners gleich laufen.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Montag, 14.12.2026.
DateTime monday(int hour, [int minute = 0]) => DateTime.utc(2026, 12, 14, hour, minute);

void main() {
  group('BackgroundRefreshPlan', () {
    final sleep = SleepSettings(); // 6:30 Uhr

    test('Morgen: Aufstehzeit plus Puffer, heute oder morgen', () {
      expect(BackgroundRefreshPlan.nextMorning(now: monday(2), sleep: sleep), monday(6, 50));
      expect(BackgroundRefreshPlan.nextMorning(now: monday(6, 50), sleep: sleep), DateTime.utc(2026, 12, 15, 6, 50));
      expect(BackgroundRefreshPlan.nextMorning(now: monday(22), sleep: sleep), DateTime.utc(2026, 12, 15, 6, 50));
    });

    test('Nachts zielt der Abruf auf den Morgen, tagsüber alle 2 Stunden', () {
      // 22:00 → 6:50 am Dienstag: 8 h 50 min.
      expect(BackgroundRefreshPlan.delay(now: monday(22), sleep: sleep), const Duration(hours: 8, minutes: 50));
      // Kurz vor dem Aufstehen: nicht erst 2 Stunden später, sondern gleich nach der Aufstehzeit.
      expect(BackgroundRefreshPlan.delay(now: monday(6), sleep: sleep), const Duration(minutes: 50));
      // Tagsüber wie bisher.
      expect(BackgroundRefreshPlan.delay(now: monday(10), sleep: sleep), BackgroundRefreshPlan.interval);
      expect(BackgroundRefreshPlan.delay(now: monday(20, 49), sleep: sleep), BackgroundRefreshPlan.interval);
      // Ab 20:50 gilt es als Nacht (10 Stunden bis 6:50).
      expect(BackgroundRefreshPlan.delay(now: monday(20, 50), sleep: sleep), BackgroundRefreshPlan.nightWindow);
    });

    test('Freie Tage und gestellter Wecker zählen', () {
      final free = SleepSettings()
        ..usesFreeDayTime = true
        ..freeWakeHour = 9
        ..freeWakeMinute = 0;
      // Freitagabend → Samstag 9:20.
      final friday = DateTime.utc(2026, 12, 18, 23);
      expect(BackgroundRefreshPlan.nextMorning(now: friday, sleep: free), DateTime.utc(2026, 12, 19, 9, 20));
      // Sonntagabend → Montag wieder 6:50.
      expect(
        BackgroundRefreshPlan.nextMorning(now: DateTime.utc(2026, 12, 20, 23), sleep: free),
        DateTime.utc(2026, 12, 21, 6, 50),
      );
      // Wecker am Dienstag um 5:15 geht der Aufstehzeit vor.
      final alarm = SleepSettings()..alarm = const SleepAlarm(minutes: 5 * 60 + 15, onlyDay: CalendarDay(2026, 12, 15));
      expect(BackgroundRefreshPlan.nextMorning(now: monday(23), sleep: alarm), DateTime.utc(2026, 12, 15, 5, 35));
    });

    test('Aufstehzeit kurz nach Mitternacht: der Morgen desselben Tages', () {
      final late = SleepSettings()
        ..wakeHour = 0
        ..wakeMinute = 30;
      expect(BackgroundRefreshPlan.nextMorning(now: monday(0, 10), sleep: late), monday(0, 50));
      expect(BackgroundRefreshPlan.nextMorning(now: monday(1), sleep: late), DateTime.utc(2026, 12, 15, 0, 50));
    });

    test('Ortszeit bleibt Ortszeit', () {
      final local = DateTime(2026, 12, 14, 22);
      final morning = BackgroundRefreshPlan.nextMorning(now: local, sleep: sleep);
      expect(morning.isUtc, isFalse);
      expect((morning.day, morning.hour, morning.minute), (15, 6, 50));
    });

    DateTime next(DateTime now, {SleepSettings? settings, bool hasLastNight = false, bool hasSource = true}) =>
        BackgroundRefreshPlan.next(
          now: now,
          sleep: settings ?? sleep,
          hasLastNight: hasLastNight,
          hasSource: hasSource,
        );

    DateTime? retry(DateTime now, {SleepSettings? settings, bool hasLastNight = false, bool hasSource = true}) =>
        BackgroundRefreshPlan.retry(
          now: now,
          sleep: settings ?? sleep,
          hasLastNight: hasLastNight,
          hasSource: hasSource,
        );

    test('Vor 6:50 ist der nächste Abruf 6:50, auch wenn die Nacht schon da ist', () {
      for (final now in [monday(0), monday(6, 20), monday(6, 30), monday(6, 49)]) {
        for (final hasLastNight in [false, true]) {
          expect(next(now, hasLastNight: hasLastNight), monday(6, 50), reason: '$now $hasLastNight');
          expect(retry(now, hasLastNight: hasLastNight), isNull, reason: '$now $hasLastNight');
        }
      }
    });

    test('Ab 6:50 ohne Nacht alle 30 Minuten, höchstens bis 10:30', () {
      expect(next(monday(6, 50)), monday(7, 20));
      expect(retry(monday(6, 50)), monday(7, 20));
      expect(next(monday(10)), monday(10, 30));
      expect(retry(monday(10)), monday(10, 30));
      expect(next(monday(10, 1)), monday(12, 1));
      expect(retry(monday(10, 1)), isNull);
    });

    test('Mit Nacht oder ohne Quelle zwei Stunden', () {
      expect(next(monday(6, 50), hasLastNight: true), monday(8, 50));
      expect(retry(monday(6, 50), hasLastNight: true), isNull);
      expect(next(monday(7), hasSource: false), monday(9));
      expect(retry(monday(7), hasSource: false), isNull);
    });

    test('Abends und nachts gilt der nächste Morgen', () {
      final tomorrow = DateTime.utc(2026, 12, 15, 6, 50);
      expect(next(monday(22)), tomorrow);
      expect(next(monday(20, 50)), tomorrow);
      expect(next(monday(20, 49)), monday(22, 49));
      expect(retry(monday(22)), isNull);
    });

    test('Nachfassen richtet sich nach freien Tagen und gestelltem Wecker', () {
      final free = SleepSettings()
        ..usesFreeDayTime = true
        ..freeWakeHour = 9
        ..freeWakeMinute = 0;
      final saturday = DateTime.utc(2026, 12, 19, 7);
      expect(next(saturday, settings: free), DateTime.utc(2026, 12, 19, 9, 20));
      expect(retry(saturday, settings: free), isNull);
      expect(retry(DateTime.utc(2026, 12, 19, 12, 30), settings: free), DateTime.utc(2026, 12, 19, 13));
      expect(retry(DateTime.utc(2026, 12, 19, 12, 31), settings: free), isNull);

      final alarm = SleepSettings()..alarm = const SleepAlarm(minutes: 5 * 60 + 15, onlyDay: CalendarDay(2026, 12, 14));
      expect(retry(monday(5, 35), settings: alarm), monday(6, 5));
      expect(retry(monday(8, 45), settings: alarm), monday(9, 15));
      expect(retry(monday(8, 46), settings: alarm), isNull);
    });

    test('Zeitumstellung: Grenzen gelten in Ortszeit', () {
      for (final (month, day) in [(3, 28), (10, 31)]) {
        DateTime at(int hour, [int minute = 0]) => DateTime(2027, month, day, hour, minute);
        expect(next(DateTime(2027, month, day - 1, 22)), at(6, 50));
        expect(next(at(1)), at(6, 50));
        expect(retry(at(6, 49)), isNull);
        expect(retry(at(6, 50)), at(7, 20));
        expect(retry(at(10)), at(10, 30));
        expect(retry(at(10, 1)), isNull);
      }
    });

    test('Kurzbefehl holt neu, wenn der letzte Abruf mindestens 5 Minuten her ist', () {
      final now = monday(7);
      expect(BackgroundRefreshPlan.requestedSyncIsDue(lastSync: null, now: now), isTrue);
      expect(BackgroundRefreshPlan.requestedSyncIsDue(lastSync: monday(6, 56), now: now), isFalse);
      expect(BackgroundRefreshPlan.requestedSyncIsDue(lastSync: monday(6, 55), now: now), isTrue);
      // Uhr zurückgestellt: lieber abrufen.
      expect(BackgroundRefreshPlan.requestedSyncIsDue(lastSync: monday(8), now: now), isTrue);
    });
  });
}
