import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../social/social_timeline.dart';
import '../util/german_format.dart';
import 'activity_feed.dart';

/// Woche im Verlauf (Roast Stufe 4 / PR 21): Aktivitäten von Montag bis Sonntag mit Anzahl und Dauer.
final class FeedWeek {
  const FeedWeek({required this.monday, required this.entries});

  final CalendarDay monday;
  final List<FeedEntry> entries;

  /// Einträge, die zählen: Zweitaufzeichnungen eines anderen Geräts stehen im Verlauf, zählen aber nicht doppelt.
  Iterable<FeedEntry> get counted => entries.where((entry) => !entry.isParallel);

  /// Trainingsminuten (Aufzeichnung bzw. Gym-Einheit; ohne Angabe zählt der Eintrag nicht mit).
  int get minutes => counted.fold(0, (sum, entry) {
    final seconds = entry.activity?.durationSeconds;
    if (seconds != null) return sum + (seconds / 60).round();
    return sum + (entry.gym?.minutes ?? 0);
  });

  /// ISO-Kalenderwoche (Woche mit dem ersten Donnerstag ist KW 1).
  int get isoWeek {
    final thursday = monday.adding(3);
    final january4 = CalendarDay(thursday.year, 1, 4);
    final firstMonday = january4.adding(-january4.weekdayIndex);
    return firstMonday.daysUntil(monday) ~/ 7 + 1;
  }

  /// „KW 47 · 23.–29.11.“
  String get title {
    final sunday = monday.adding(6);
    String dm(CalendarDay day) => '${day.day}.${day.month}.';
    final range = L10n.isEnglish
        ? (monday.month == sunday.month
              ? '${monday.day}–${GermanFormat.dayMonth(sunday)}'
              : '${GermanFormat.dayMonth(monday)} – ${GermanFormat.dayMonth(sunday)}')
        : monday.month == sunday.month
        ? '${monday.day}.–${dm(sunday)}'
        : '${dm(monday)}–${dm(sunday)}';
    return tr('KW {0} · {1}', [isoWeek, range]);
  }

  /// „KW 47 · 23.–29.11. · 6 Aktivitäten · 4:10 Std.“ (aufgezeichnet, daher Aktivitäten – Glossar).
  String get header {
    final number = counted.length;
    final count = number == 1 ? tr('1 Aktivität') : tr('{0} Aktivitäten', [number]);
    final time = minutes == 0 ? '' : tr(' · {0}:{1} Std.', [minutes ~/ 60, (minutes % 60).toString().padLeft(2, '0')]);
    return '$title · $count$time';
  }

  /// Einträge nach Wochen, neueste zuerst; innerhalb der Woche in der gegebenen Reihenfolge.
  static List<FeedWeek> group(List<FeedEntry> entries) {
    final weeks = <CalendarDay, List<FeedEntry>>{};
    for (final entry in entries) {
      (weeks[entry.day.adding(-entry.day.weekdayIndex)] ??= []).add(entry);
    }
    final mondays = weeks.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final monday in mondays) FeedWeek(monday: monday, entries: weeks[monday]!)];
  }

  /// Kopfzeile einer Woche in der Zeitleiste mit Freunden: Summen nur aus den eigenen Trainings dieser Woche, ohne
  /// eigene nur der Zeitraum.
  static String timelineHeader(CalendarDay monday, Iterable<TimelineItem> items) {
    final own = [
      for (final item in items)
        if (item.entry case final entry? when entry.day.adding(-entry.day.weekdayIndex) == monday) entry,
    ];
    final week = FeedWeek(monday: monday, entries: own);
    return own.isEmpty ? week.title : week.header;
  }
}
