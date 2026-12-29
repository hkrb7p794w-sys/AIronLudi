import '../calendar/calendar_day.dart';
import '../coach/sleep_coach.dart';

/// Wann der Hintergrundabruf frühestens laufen soll (iOS: `earliestBeginDate` des `BGAppRefreshTask`, Android: die
/// einmalige Morgenaufgabe neben dem regelmäßigen Abruf). Das System entscheidet weiter selbst, ob und wann genau –
/// aber es bekommt einen sinnvollen frühesten Zeitpunkt.
///
/// Tagsüber alle zwei Stunden. Nachts zielt der Abruf auf den Morgen: kurz nach der Aufstehzeit (mit freien Tagen und
/// gestelltem Wecker aus dem Schlaf-Coach), wenn die Uhr die Nacht übertragen hat. Vorher verbrauchte ein Abruf um 1 Uhr
/// nur das Kontingent des Systems und brachte noch keinen Schlaf.
abstract final class BackgroundRefreshPlan {
  /// Abstand tagsüber (wie bisher).
  static const interval = Duration(hours: 2);

  /// Puffer nach der Aufstehzeit: Uhr und Garmin Connect brauchen nach dem Aufwachen eine Weile, bis die Nacht
  /// ausgewertet und übertragen ist.
  static const afterWake = Duration(minutes: 20);

  static const retryInterval = Duration(minutes: 30);

  static const retryWindow = Duration(hours: 4);

  /// Liegt der nächste Morgen höchstens so weit entfernt, gilt es als Nacht (ab etwa 20:50 bei 6:30 Uhr).
  static const nightWindow = Duration(hours: 10);

  /// Ein ausdrücklich angestoßener Abruf (Kurzbefehl) holt neu, wenn der letzte mindestens so lange her ist – so
  /// ruft nicht zweimal ab, wer Automation und Wecker auf dieselbe Minute legt.
  static const requestedMinimumInterval = Duration(minutes: 5);

  /// Nächster Morgenabruf nach [now]: Aufstehzeit heute oder morgen plus [afterWake], in der Zeitzone von [now].
  static DateTime nextMorning({required DateTime now, required SleepSettings sleep}) {
    final today = CalendarDay.fromDate(now);
    for (var offset = 0; offset <= 2; offset++) {
      final day = today.adding(offset);
      final candidate = _at(day, sleep.wakeMinutesOn(day), utc: now.isUtc).add(afterWake);
      if (candidate.isAfter(now)) return candidate;
    }
    // Nicht erreichbar (jeder Tag hat eine Aufstehzeit); sicherheitshalber der übliche Abstand.
    return now.add(interval);
  }

  /// Frühester Zeitpunkt des nächsten Abrufs, als Abstand zu [now]: nachts der nächste Morgen, sonst [interval].
  static Duration delay({required DateTime now, required SleepSettings sleep}) {
    final untilMorning = nextMorning(now: now, sleep: sleep).difference(now);
    return untilMorning <= nightWindow ? untilMorning : interval;
  }

  static DateTime next({
    required DateTime now,
    required SleepSettings sleep,
    required bool hasLastNight,
    required bool hasSource,
  }) =>
      retry(now: now, sleep: sleep, hasLastNight: hasLastNight, hasSource: hasSource) ??
      now.add(delay(now: now, sleep: sleep));

  static DateTime? retry({
    required DateTime now,
    required SleepSettings sleep,
    required bool hasLastNight,
    required bool hasSource,
  }) {
    if (hasLastNight || !hasSource) return null;
    final today = CalendarDay.fromDate(now);
    final wake = _at(today, sleep.wakeMinutesOn(today), utc: now.isUtc);
    final attempt = now.add(retryInterval);
    if (now.isBefore(wake.add(afterWake)) || attempt.isAfter(wake.add(retryWindow))) return null;
    return attempt;
  }

  /// Soll ein ausdrücklich angestoßener Abruf neu holen?
  static bool requestedSyncIsDue({required DateTime? lastSync, required DateTime now}) =>
      lastSync == null || now.isBefore(lastSync) || now.difference(lastSync) >= requestedMinimumInterval;

  /// Uhrzeit an einem Kalendertag; `DateTime` rechnet die Zeitumstellung ein.
  static DateTime _at(CalendarDay day, int minutes, {required bool utc}) =>
      utc ? DateTime.utc(day.year, day.month, day.day, 0, minutes) : DateTime(day.year, day.month, day.day, 0, minutes);
}
