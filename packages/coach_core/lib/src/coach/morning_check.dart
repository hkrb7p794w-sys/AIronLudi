import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../health/body_battery.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import 'recovery_level.dart';

enum MorningFeeling implements RawEnum {
  exhausted('Erschöpft', RecoveryLevel.pause),
  tired('Müde', RecoveryLevel.locker),
  okay('Okay', RecoveryLevel.normal),
  good('Gut', RecoveryLevel.normal),
  fresh('Topfit', RecoveryLevel.normal);

  const MorningFeeling(this._label, this.level);

  final String _label;
  final RecoveryLevel level;

  String get label => tr(_label);

  @override
  String get rawValue => name;

  static MorningFeeling? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

final class MorningCheck {
  const MorningCheck({required this.day, required this.sleepMinutes, required this.feeling});

  static const stepMinutes = 15;
  static const maximumMinutes = 16 * 60;

  final CalendarDay day;
  final int sleepMinutes;
  final MorningFeeling feeling;

  String summary({required bool includesSleep}) =>
      includesSleep ? tr('{0} Schlaf · {1}', [durationText(sleepMinutes), feeling.label]) : feeling.label;

  String reason({required bool includesSleep}) => tr('Deine Angabe: {0}', [summary(includesSleep: includesSleep)]);

  static String durationText(int minutes) =>
      minutes >= 60 ? tr('{0} h {1} min', [minutes ~/ 60, minutes % 60]) : tr('{0} min', [minutes]);

  static int stepped(num minutes) => ((minutes / stepMinutes).round() * stepMinutes).clamp(0, maximumMinutes);

  Map<String, Object?> toJson() => {'day': day.iso, 'sleepMinutes': sleepMinutes, 'feeling': feeling.rawValue};

  static MorningCheck? fromJson(Object? json) {
    if (json is! Map) return null;
    final (rawDay, minutes, feeling) = (json['day'], json['sleepMinutes'], MorningFeeling.fromRaw(json['feeling']));
    final day = rawDay is String ? CalendarDay.tryParse(rawDay) : null;
    if (day == null || minutes is! int || minutes < 0 || minutes > maximumMinutes || feeling == null) return null;
    return MorningCheck(day: day, sleepMinutes: minutes, feeling: feeling);
  }

  @override
  bool operator ==(Object other) =>
      other is MorningCheck && other.day == day && other.sleepMinutes == sleepMinutes && other.feeling == feeling;

  @override
  int get hashCode => Object.hash(day, sleepMinutes, feeling);

  @override
  String toString() => 'MorningCheck($day, $sleepMinutes, ${feeling.name})';
}

final class MorningCheckLog {
  const MorningCheckLog({this.checks = const [], this.hiddenOn});

  static const keptDays = 60;

  final List<MorningCheck> checks;
  final CalendarDay? hiddenOn;

  MorningCheck? on(CalendarDay day) => checks.where((check) => check.day == day).firstOrNull;

  MorningCheckLog saving(MorningCheck check) => MorningCheckLog(
    checks: [
      for (final other in checks)
        if (other.day != check.day && other.day > check.day.adding(-keptDays)) other,
      check,
    ]..sort((a, b) => a.day.compareTo(b.day)),
    hiddenOn: hiddenOn,
  );

  MorningCheckLog hiding(CalendarDay day) => MorningCheckLog(checks: checks, hiddenOn: day);

  int suggestedSleepMinutes({required CalendarDay today, required double targetHours}) =>
      checks.where((check) => check.day <= today).lastOrNull?.sleepMinutes ?? MorningCheck.stepped(targetHours * 60);

  bool asks(List<DailyMetrics> days, {required CalendarDay today}) =>
      hiddenOn != today && on(today) == null && !days.any((metrics) => metrics.day == today && _isMeasured(metrics));

  static bool _isMeasured(DailyMetrics metrics) =>
      metrics.sleepSeconds != null ||
      metrics.trainingReadiness != null ||
      BodyBatteryAnalysis.wakeValue(metrics) != null;

  List<DailyMetrics> applyTo(List<DailyMetrics> days, {required CalendarDay today}) {
    final check = on(today);
    if (check == null) return days;
    if (!days.any((metrics) => metrics.day == today)) return [...days, _supplemented(DailyMetrics(today), check)];
    return [for (final metrics in days) metrics.day == today ? _supplemented(metrics, check) : metrics];
  }

  static DailyMetrics _supplemented(DailyMetrics metrics, MorningCheck check) {
    final copy = metrics.copy()..morningCheck = check;
    if (copy.sleepSeconds != null && !copy.sleepIsReported) return copy;
    return copy
      ..sleepSeconds = check.sleepMinutes * 60.0
      ..sleepIsReported = true;
  }

  Map<String, Object?> toJson() => {
    'checks': [for (final check in checks) check.toJson()],
    'hiddenOn': ?hiddenOn?.iso,
  };

  static MorningCheckLog? fromJson(Object? json) {
    if (json is! Map) return null;
    final (rawChecks, rawHidden) = (json['checks'], json['hiddenOn']);
    return MorningCheckLog(
      checks: [
        if (rawChecks is List)
          for (final item in rawChecks) ?MorningCheck.fromJson(item),
      ]..sort((a, b) => a.day.compareTo(b.day)),
      hiddenOn: rawHidden is String ? CalendarDay.tryParse(rawHidden) : null,
    );
  }
}

extension MorningCheckMetrics on DailyMetrics {
  String? get reportedReason => morningCheck?.reason(includesSleep: sleepIsReported);

  String? reportedContext({required bool includesNumbers}) {
    final check = morningCheck;
    if (check == null) return null;
    final feeling = L10n.inGerman(() => check.feeling.label);
    final hours = check.sleepMinutes / 60;
    final sleep = !sleepIsReported
        ? null
        : includesNumbers
        ? '${GermanFormat.decimal(hours)} h Schlaf'
        : hours < 5
        ? 'sehr kurzer Schlaf'
        : hours < 6
        ? 'kurzer Schlaf'
        : null;
    return 'eigene Angabe, nicht gemessen: ${[?sleep, 'Befinden „$feeling“'].join(', ')}';
  }
}
