import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../garmin/garmin_activity.dart';
import '../health/health_import.dart';
import '../record/track_sport.dart';
import '../trainer/ride_recording.dart';
import '../util/fnv.dart';
import 'data_provider.dart';

/// Ergebnis der Zusammenführung von Tageswerten.
final class MetricsMergeResult {
  const MetricsMergeResult({required this.metrics, required this.sources});

  final DailyMetrics metrics;

  /// Welche Quelle je Datenart gewonnen hat.
  final Map<DataKind, DataProvider> sources;
}

/// Führt Tageswerte mehrerer Anbieter zusammen: je Datenart genau eine Quelle (die erste mit Werten in der
/// Reihenfolge der Einstellungen), immer als ganze Gruppe. So mischt die App nie Schlafdauer von WHOOP mit
/// Schlafphasen von Garmin, zählt Kalorien nicht doppelt und zeigt keine widersprüchlichen Werte nebeneinander.
abstract final class MetricsMerge {
  /// Datenarten, die Tageswerte tragen (Aktivitäten werden getrennt zusammengeführt).
  static const dailyKinds = [
    DataKind.sleep,
    DataKind.hrv,
    DataKind.restingHeartRate,
    DataKind.stress,
    DataKind.calories,
    DataKind.steps,
    DataKind.trainingLoad,
    DataKind.strain,
    DataKind.recovery,
    DataKind.body,
  ];

  static MetricsMergeResult merge(
    Map<DataProvider, DailyMetrics> perProvider, {
    required CalendarDay day,
    required SourcePreferences preferences,
  }) {
    final metrics = DailyMetrics(day);
    final sources = <DataKind, DataProvider>{};
    final connected = perProvider.keys.toSet();
    for (final kind in dailyKinds) {
      final order = preferences.order(kind, connected: connected);
      // Zählwerte des Tages (Schritte, Kalorien): eine 0 der bevorzugten Quelle heißt meist „Uhr noch nicht
      // synchronisiert“ – dann zählt die nächste Quelle mit einem echten Wert, sonst doch die 0.
      final provider =
          order.where((provider) => _counts(kind, perProvider[provider])).firstOrNull ??
          order
              .where((provider) => perProvider[provider] != null && hasValues(kind, perProvider[provider]!))
              .firstOrNull;
      if (provider == null) continue;
      copy(kind, from: perProvider[provider]!, into: metrics);
      sources[kind] = provider;
    }
    return MetricsMergeResult(metrics: metrics, sources: sources);
  }

  /// Werte, die mehr sind als eine 0 am Tagesbeginn (nur für Zählwerte; sonst wie [hasValues]).
  static bool _counts(DataKind kind, DailyMetrics? m) {
    if (m == null || !hasValues(kind, m)) return false;
    return switch (kind) {
      DataKind.steps => (m.steps ?? 0) > 0,
      DataKind.calories => (m.activeKilocalories ?? 0) > 0 || (m.totalKilocalories ?? 0) > 0,
      _ => true,
    };
  }

  static bool hasValues(DataKind kind, DailyMetrics m) => switch (kind) {
    DataKind.sleep => m.sleepSeconds != null || m.sleepScore != null || m.deepSleepSeconds != null,
    DataKind.hrv => m.hrvLastNightAverage != null || m.hrvWeeklyAverage != null || m.hrvStatus != null,
    DataKind.restingHeartRate => m.restingHeartRate != null,
    DataKind.stress => m.stressAverage != null,
    DataKind.calories => m.activeKilocalories != null || m.totalKilocalories != null || m.restingKilocalories != null,
    DataKind.steps => m.steps != null,
    DataKind.trainingLoad => m.acuteLoad != null || m.trainingStatus != null,
    DataKind.strain => m.dayStrain != null || (m.heartRateCurve?.isNotEmpty ?? false),
    DataKind.recovery =>
      m.bodyBatteryHigh != null ||
          m.bodyBatteryLatest != null ||
          m.bodyBatteryCurve != null ||
          m.trainingReadiness != null ||
          m.recoveryHours != null,
    DataKind.body =>
      m.vo2Max != null ||
          m.vo2MaxCycling != null ||
          m.fitnessAge != null ||
          m.enduranceScore != null ||
          m.spo2Average != null ||
          m.respirationWaking != null,
    DataKind.activities || DataKind.workoutHeartRate => false,
  };

  /// Kopiert die ganze Gruppe einer Datenart.
  static void copy(DataKind kind, {required DailyMetrics from, required DailyMetrics into}) {
    final (m, t) = (from, into);
    switch (kind) {
      case DataKind.sleep:
        t
          ..sleepSeconds = m.sleepSeconds
          ..sleepScore = m.sleepScore
          ..deepSleepSeconds = m.deepSleepSeconds
          ..lightSleepSeconds = m.lightSleepSeconds
          ..remSleepSeconds = m.remSleepSeconds
          ..awakeSleepSeconds = m.awakeSleepSeconds
          ..sleepStartMinutes = m.sleepStartMinutes
          ..sleepEndMinutes = m.sleepEndMinutes
          ..sleepStress = m.sleepStress
          ..respirationSleep = m.respirationSleep;
      case DataKind.hrv:
        t
          ..hrvLastNightAverage = m.hrvLastNightAverage
          ..hrvWeeklyAverage = m.hrvWeeklyAverage
          ..hrvStatus = m.hrvStatus
          ..hrvBaselineLow = m.hrvBaselineLow
          ..hrvBaselineHigh = m.hrvBaselineHigh;
      case DataKind.restingHeartRate:
        t
          ..restingHeartRate = m.restingHeartRate
          ..minHeartRate = m.minHeartRate
          ..maxHeartRate = m.maxHeartRate;
      case DataKind.stress:
        t.stressAverage = m.stressAverage;
      case DataKind.calories:
        t
          ..activeKilocalories = m.activeKilocalories
          ..totalKilocalories = m.totalKilocalories
          ..restingKilocalories = m.restingKilocalories;
      case DataKind.steps:
        t.steps = m.steps;
      case DataKind.trainingLoad:
        t
          ..acuteLoad = m.acuteLoad
          ..chronicLoad = m.chronicLoad
          ..trainingStatus = m.trainingStatus;
      case DataKind.strain:
        t
          ..dayStrain = m.dayStrain
          ..heartRateCurve = m.heartRateCurve;
      case DataKind.recovery:
        t
          ..bodyBatteryHigh = m.bodyBatteryHigh
          ..bodyBatteryLow = m.bodyBatteryLow
          ..bodyBatteryLatest = m.bodyBatteryLatest
          ..bodyBatteryCharged = m.bodyBatteryCharged
          ..bodyBatteryDrained = m.bodyBatteryDrained
          ..bodyBatteryAtWake = m.bodyBatteryAtWake
          ..bodyBatteryCurve = m.bodyBatteryCurve
          ..trainingReadiness = m.trainingReadiness
          ..trainingReadinessLevel = m.trainingReadinessLevel
          ..recoveryHours = m.recoveryHours;
      case DataKind.body:
        t
          ..vo2Max = m.vo2Max
          ..vo2MaxCycling = m.vo2MaxCycling
          ..fitnessAge = m.fitnessAge
          ..enduranceScore = m.enduranceScore
          ..spo2Average = m.spo2Average
          ..spo2Lowest = m.spo2Lowest
          ..respirationWaking = m.respirationWaking;
      case DataKind.activities || DataKind.workoutHeartRate:
        break;
    }
  }
}

/// Plan der Aktivitäten ohne Doppelte.
final class ActivityMergePlan {
  const ActivityMergePlan({required this.kept, required this.superseded, this.parallel = const {}});

  /// Hauptaufzeichnungen: zählen in Summen, Belastung und Kalorien.
  final List<GarminActivity> kept;

  /// Ersetzte Kopie (Apple Health / Health Connect gibt nur weiter, was ein Gerät geschrieben hat) → die behaltene.
  final Map<int, int> superseded;

  /// Zweitaufzeichnung eines anderen Geräts → Hauptaufzeichnung. Beide bleiben gespeichert und sichtbar.
  final Map<int, int> parallel;
}

typedef TimedActivity = ({GarminActivity activity, DateTime? start, DateTime? end});

/// Aktivitäten mehrerer Anbieter ohne Doppelte. Dieselbe Einheit (gleiche Sportart, Start höchstens 10 Minuten
/// auseinander oder mehr als die Hälfte überlappend) zählt nur einmal – von der bevorzugten Quelle, samt Kalorien,
/// Herzfrequenz und Trainingsbelastung.
///
/// Zwei echte Geräte (z. B. Garmin und WHOOP) zeichnen dieselbe Einheit unabhängig auf: Beide Aufzeichnungen bleiben
/// (Verlauf, Export), die nicht bevorzugte wird als Zweitaufzeichnung markiert ([ActivityMergePlan.parallel]). Nur
/// Kopien aus Apple Health / Health Connect, die bloß weitergeben, was ein Gerät geschrieben hat, werden als ersetzt
/// markiert und nicht gespeichert, damit ein späterer Abruf sie nicht wieder anlegt.
abstract final class ActivityMerge {
  /// Anbieter einer Aktivität. Ältere Einträge haben kein Feld: negative IDs kamen aus Apple Health.
  static DataProvider provider(GarminActivity activity) =>
      activity.provider ?? (activity.id < 0 ? DataProvider.appleHealth : DataProvider.garmin);

  /// In AIronQuads gefahren oder unterwegs mit dem Telefon aufgezeichnet: ein eigenes Gerät, keine Kopie aus Apple Health.
  static bool isOwnRide(GarminActivity activity) => activity.provider == null && RideRecording.isRide(activity.id);

  /// Unterwegs mit dem Telefon aufgezeichnet (`TrackRecorder`).
  static bool isOwnTrack(GarminActivity activity) => isOwnRide(activity) && TrackSport.ofActivity(activity) != null;

  /// Verschiedene Herkunft? Nur dann können zwei Einträge dieselbe Einheit sein.
  static bool _differs(GarminActivity a, GarminActivity b) =>
      provider(a) != provider(b) || isOwnRide(a) != isOwnRide(b);

  static bool _relayed(GarminActivity activity) => isRelay(provider(activity)) && !isOwnRide(activity);

  /// Ist [other] die zu Garmin hochgeladene Datei der Fahrt [ride]? Dann stimmen Start, Dauer und Leistung überein;
  /// die Uhr am Handgelenk hat keine Leistung oder eigene Zeiten.
  static bool _isUpload(TimedActivity other, TimedActivity ride) {
    if (provider(other.activity) != DataProvider.garmin) return false;
    final (start, rideStart) = (other.start, ride.start);
    if (start == null || rideStart == null || start.difference(rideStart).inSeconds.abs() > 120) return false;
    bool close(double? a, double? b, double slack) => a != null && b != null && (a - b).abs() <= slack;
    if (isOwnTrack(ride.activity)) {
      // Ohne Leistung sieht die Aufzeichnung einer Uhr ähnlich aus: nur bei fast gleichen Zahlen ist es die Kopie.
      final (seconds, meters) = (ride.activity.durationSeconds ?? 0, ride.activity.distanceMeters ?? 0);
      return start.difference(rideStart).inSeconds.abs() <= 5 &&
          close(other.activity.durationSeconds, seconds, 5) &&
          close(other.activity.distanceMeters, meters, math.max(10, meters * 0.005));
    }
    final (duration, power) = (ride.activity.durationSeconds ?? 0, ride.activity.averagePower ?? 0);
    return close(other.activity.durationSeconds, duration, math.max(30, duration * 0.03)) &&
        close(other.activity.averagePower, power, math.max(3, power * 0.03));
  }

  /// Gibt der Anbieter nur weiter, was Geräte geschrieben haben (Apple Health / Health Connect)?
  static bool isRelay(DataProvider provider) => provider == DataProvider.appleHealth;

  /// Ist [b] eine bloße Kopie von [a] (oder umgekehrt) und nicht die eigene Aufzeichnung eines zweiten Geräts?
  static bool _isCopy(GarminActivity a, GarminActivity b) => _relayed(a) || _relayed(b);

  /// [utcOffset] ersetzt für Tests die Zeitzone des Geräts (Swift: `TimeZone`).
  static ActivityMergePlan plan(
    List<GarminActivity> activities, {
    required SourcePreferences preferences,
    required Set<DataProvider> connected,
    Duration? utcOffset,
  }) {
    final order = preferences.order(DataKind.activities, connected: {...connected, ...activities.map(provider)});
    final superseded = <int, int>{};
    // Zu Garmin hochgeladene Fahrten zuerst: Die Kopie dort ersetzt die eigene Fahrt.
    final timedAll = [for (final activity in activities) _timed(activity, utcOffset)];
    for (final ride in timedAll.where((entry) => isOwnRide(entry.activity))) {
      final upload = timedAll.where((entry) => _isUpload(entry, ride)).firstOrNull;
      if (upload != null) superseded[ride.activity.id] = upload.activity.id;
    }
    final uploads = superseded.values.toSet();
    int rank(GarminActivity activity) {
      // Fahrten aus AIronQuads tragen Leistung und Strecke; Uhr und Band haben nur den Puls.
      if (uploads.contains(activity.id)) return -1;
      // Aufzeichnung mit dem Telefon: nach der Uhr (sie kennt Puls und Belastung), aber vor allem anderen.
      if (isOwnTrack(activity)) return order.firstOrNull == DataProvider.garmin ? 1 : -1;
      if (isOwnRide(activity)) return -1;
      final index = order.indexOf(provider(activity));
      return (index < 0 ? order.length : index) * 2;
    }

    // Bevorzugte Quelle zuerst, bei gleicher Quelle die längere (vollständigere) Aufzeichnung.
    final sorted = activities.where((activity) => !superseded.containsKey(activity.id)).toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        final byDuration = (b.durationSeconds ?? 0).compareTo(a.durationSeconds ?? 0);
        if (byDuration != 0) return byDuration;
        return a.id.compareTo(b.id);
      });
    final kept = <TimedActivity>[];
    final parallels = <TimedActivity>[];
    final parallel = <int, int>{};
    for (final activity in sorted) {
      final timed = _timed(activity, utcOffset);
      bool matches(TimedActivity other) => _differs(other.activity, activity) && sameSession(other, timed);
      final match = kept.where(matches).firstOrNull;
      if (match != null) {
        if (_isCopy(match.activity, activity)) {
          superseded[activity.id] = match.activity.id;
        } else {
          parallel[activity.id] = match.activity.id;
          parallels.add(timed);
        }
        continue;
      }
      // Eine Health-Kopie der Zweitaufzeichnung (z. B. WHOOP schreibt nach Apple Health) ist ebenfalls nur eine Kopie.
      final copied = _relayed(activity) ? parallels.where(matches).firstOrNull : null;
      if (copied != null) {
        superseded[activity.id] = copied.activity.id;
      } else {
        kept.add(timed);
      }
    }
    return ActivityMergePlan(
      kept: [for (final entry in kept) entry.activity],
      superseded: superseded,
      parallel: parallel,
    );
  }

  static TimedActivity _timed(GarminActivity activity, Duration? utcOffset) {
    final start = switch (activity.startLocal) {
      final text? => HealthImport.date(text, utcOffset: utcOffset),
      null => null,
    };
    final end = start?.add(Duration(microseconds: ((activity.durationSeconds ?? 0) * 1e6).round()));
    return (activity: activity, start: start, end: end);
  }

  /// Steht dieselbe Einheit als bloße Kopie (eine Seite Apple Health / Health Connect) von einem anderen Anbieter
  /// unter [others]? Ein als ersetzt markiertes Training bleibt nur ersetzt, solange das so ist – fehlt das Original
  /// (dort gelöscht), kommt es zurück. Die Aufzeichnung eines zweiten Geräts ist kein Doppel: Sie kommt immer zurück.
  static bool hasDuplicate(GarminActivity activity, Iterable<GarminActivity> others, {Duration? utcOffset}) {
    final timed = _timed(activity, utcOffset);
    return others.any(
      (other) => _differs(other, activity) && _isCopy(other, activity) && sameSession(_timed(other, utcOffset), timed),
    );
  }

  static bool sameSession(TimedActivity a, TimedActivity b) {
    final (aStart, aEnd, bStart, bEnd) = (a.start, a.end, b.start, b.end);
    if (aStart == null || aEnd == null || bStart == null || bEnd == null) return false;
    final (sportA, sportB) = (a.activity.sport, b.activity.sport);
    if (sportA != sportB && sportA != ActivitySport.other && sportB != ActivitySport.other) return false;
    double seconds(Duration duration) => duration.inMicroseconds / 1e6;
    if (seconds(aStart.difference(bStart)).abs() <= 600) return true;
    final earliestEnd = aEnd.isBefore(bEnd) ? aEnd : bEnd;
    final latestStart = aStart.isAfter(bStart) ? aStart : bStart;
    final overlap = seconds(earliestEnd.difference(latestStart));
    final shorter = math.min(seconds(aEnd.difference(aStart)), seconds(bEnd.difference(bStart)));
    return shorter > 0 && overlap > shorter / 2;
  }

  /// Stabile, negative ID für Aktivitäten ohne Garmin-ID (Garmin-IDs sind positiv). Je Anbieter ein eigener
  /// Bereich, damit gleiche externe IDs verschiedener Anbieter nicht kollidieren.
  static int localID({required DataProvider provider, required String externalID}) {
    final hash = fnv1a64Text('${provider.rawValue}:$externalID');
    return -(hash % BigInt.from(4000000000000000000)).toInt() - 1;
  }
}
