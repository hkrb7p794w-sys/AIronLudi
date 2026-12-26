import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';

/// Wochenanalyse: einmal je Kalenderwoche automatisch die KI-Analyse (wie „Analyse starten“ unter KI) – ab Montag beim
/// ersten Öffnen der App oder im Hintergrundabruf. Kostenlos über die Anbieter des Workers (oder den eigenen
/// Claude-Key, falls aktiv). Ergebnisse landen als Empfehlungen in der App; Regeln, Ziele und Pläne ändert sie nicht.
final class WeeklyAnalysisSettings {
  const WeeklyAnalysisSettings({this.enabled = false, this.lastRun, this.lastAttempt});

  final bool enabled;

  /// Letzte erfolgreiche Analyse.
  final DateTime? lastRun;

  /// Letzter Versuch (auch ohne Erfolg): bremst Wiederholungen, wenn die KI gerade nicht antwortet.
  final DateTime? lastAttempt;

  WeeklyAnalysisSettings copyWith({bool? enabled, DateTime? lastRun, DateTime? lastAttempt}) => WeeklyAnalysisSettings(
    enabled: enabled ?? this.enabled,
    lastRun: lastRun ?? this.lastRun,
    lastAttempt: lastAttempt ?? this.lastAttempt,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    if (lastRun case final date?) 'lastRun': date.toUtc().toIso8601String(),
    if (lastAttempt case final date?) 'lastAttempt': date.toUtc().toIso8601String(),
  };

  static WeeklyAnalysisSettings fromJson(Object? json) {
    if (json is! Map) return const WeeklyAnalysisSettings();
    DateTime? date(Object? value) => value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return WeeklyAnalysisSettings(
      enabled: json['enabled'] == true,
      lastRun: date(json['lastRun']),
      lastAttempt: date(json['lastAttempt']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WeeklyAnalysisSettings &&
      other.enabled == enabled &&
      other.lastRun == lastRun &&
      other.lastAttempt == lastAttempt;

  @override
  int get hashCode => Object.hash(enabled, lastRun, lastAttempt);
}

abstract final class WeeklyAnalysis {
  /// Mindestabstand zwischen zwei Versuchen, wenn der letzte nicht geklappt hat (offline, KI ausgelastet).
  static const retryAfter = Duration(hours: 6);

  /// Fällig, wenn eingeschaltet, in dieser Kalenderwoche (ab Montag) noch keine Analyse lief und der letzte Versuch
  /// lange genug her ist.
  static bool isDue(WeeklyAnalysisSettings settings, {required DateTime now}) {
    if (!settings.enabled) return false;
    final today = CalendarDay.fromDate(now);
    final monday = today.adding(-today.weekdayIndex);
    if (settings.lastRun case final last? when CalendarDay.fromDate(last) >= monday) return false;
    if (settings.lastAttempt case final attempt? when now.difference(attempt) < retryAfter) return false;
    return true;
  }

  /// Text der Mitteilung nach einer Analyse mit neuen Empfehlungen.
  static String notificationBody(int added) => added == 1
      ? tr('1 neue Empfehlung – unter Heute › KI-Empfehlungen.')
      : tr('{0} neue Empfehlungen – unter Heute › KI-Empfehlungen.', [added]);
}
