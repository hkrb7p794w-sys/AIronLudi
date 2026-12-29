import '../calendar/calendar_day.dart';
import '../util/enum_codec.dart';

enum RefreshOrigin implements RawEnum {
  background('background'),
  shortcut('shortcut'),
  app('app');

  const RefreshOrigin(this.rawValue);

  @override
  final String rawValue;
}

final class MorningRefreshLog {
  const MorningRefreshLog() : days = const {};

  MorningRefreshLog._(Map<CalendarDay, RefreshOrigin> entries) : days = Map.unmodifiable(_newest(entries));

  factory MorningRefreshLog.fromJson(Object? json) {
    if (json is! Map) return const MorningRefreshLog();
    final entries = <CalendarDay, RefreshOrigin>{};
    for (final MapEntry(:key, :value) in json.entries) {
      final day = key is String ? CalendarDay.tryParse(key) : null;
      final origin = enumFromRaw(RefreshOrigin.values, value);
      if (day != null && origin != null) entries[day] = origin;
    }
    return MorningRefreshLog._(entries);
  }

  static const maximumDays = 14;
  static const suggestionDays = 7;
  static const suggestionAppOpenings = 3;

  final Map<CalendarDay, RefreshOrigin> days;

  MorningRefreshLog recording(CalendarDay day, RefreshOrigin origin) =>
      days.containsKey(day) ? this : MorningRefreshLog._({...days, day: origin});

  bool suggestsAutomation({
    required CalendarDay today,
    required DateTime? lastShortcut,
    required DateTime now,
    required bool hasSource,
  }) {
    if (!hasSource) return false;
    if (lastShortcut != null && now.difference(lastShortcut) <= const Duration(days: suggestionDays)) return false;
    final first = today.adding(1 - suggestionDays);
    final appOpenings = days.entries
        .where((entry) => entry.value == RefreshOrigin.app && entry.key >= first && entry.key <= today)
        .length;
    return appOpenings >= suggestionAppOpenings;
  }

  Map<String, Object?> toJson() => {for (final MapEntry(:key, :value) in days.entries) key.iso: value.rawValue};

  static Map<CalendarDay, RefreshOrigin> _newest(Map<CalendarDay, RefreshOrigin> entries) {
    final newest = (entries.keys.toList()..sort()).reversed.take(maximumDays).toList().reversed;
    return {for (final day in newest) day: entries[day]!};
  }
}
