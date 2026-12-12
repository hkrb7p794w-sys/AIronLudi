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
