import '../calendar/calendar_day.dart';
import '../garmin/garmin_activity.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import 'heart_rate_zones.dart';

/// Woher die maximale Herzfrequenz stammt – in der Reihenfolge des Vorrangs (bis auf Messwert und Uhr, siehe
/// [MaxHeartRate.resolve]).
enum MaxHeartRateSource {
  own('eigener Wert'),
  measured('bestätigter Messwert (12 Monate)'),
  watch('Einstellung der Uhr'),
  peak('unbestätigter Höchstwert'),
  estimate('geschätzt aus dem Alter');

  const MaxHeartRateSource(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Maximale Herzfrequenz mit ihrer Herkunft.
typedef ResolvedMaxHeartRate = ({int value, MaxHeartRateSource source});

/// Eine Regel für die maximale Herzfrequenz – gemeinsam für die Herzfrequenz-Seite, die Belastung und den Live-Puls
/// (vorher drei verschiedene Regeln, `docs/inkonsistenzen.md` I-1).
abstract final class MaxHeartRate {
  /// Werte der Uhr außerhalb dieses Bereichs sind Platzhalter oder Fehler (Garmin schickt teils 0).
  static const plausibleWatch = (100, 230);

  /// Altersbereich, in dem die Schätzung nach Tanaka gilt.
  static const ageRange = (10, 100);

  /// 208 − 0,7 × Alter (Tanaka 2001; genauer als 220 − Alter, besonders ab 40); `null` ohne Alter.
  static int? estimate(int? age) =>
      age != null && age >= ageRange.$1 && age <= ageRange.$2 ? (208 - 0.7 * age).round() : null;

  /// Eigener Wert (ab [HeartRateOverrides.minimum]), sonst der größere von bestätigtem Messwert und Wert der Uhr
  /// (Gleichstand: Messwert, wie `max(by:)` in Swift), sonst der unbestätigte Höchstwert, sonst geschätzt aus dem
  /// Alter, sonst `null`.
  static ResolvedMaxHeartRate? resolve({int? own, int? confirmed, int? watch, int? peak, int? age}) {
    if (own != null && own >= HeartRateOverrides.minimum) return (value: own, source: MaxHeartRateSource.own);
    final fromWatch = watch != null && watch >= plausibleWatch.$1 && watch <= plausibleWatch.$2 ? watch : null;
    if (confirmed != null && (fromWatch == null || confirmed >= fromWatch)) {
      return (value: confirmed, source: MaxHeartRateSource.measured);
    }
    if (fromWatch != null) return (value: fromWatch, source: MaxHeartRateSource.watch);
    if (peak != null) return (value: peak, source: MaxHeartRateSource.peak);
    if (estimate(age) case final value?) return (value: value, source: MaxHeartRateSource.estimate);
    return null;
  }

  /// Aus den Rohdaten: eigener Wert (Einstellungen), Lauf- und Radeinheiten der letzten 12 Monate
  /// ([HeartRateZoneCalculator.observedMax]), Zonen der Uhr (Garmin `heartRateZones`) und Alter.
  static ResolvedMaxHeartRate? of({
    required HeartRateOverrides overrides,
    required List<GarminActivity> activities,
    required JsonValue? watchZonesJSON,
    required CalendarDay today,
    int? age,
  }) {
    final observed = HeartRateZoneCalculator.observedMax(activities, today: today);
    return resolve(
      own: overrides.valid(overrides.maxHeartRate),
      confirmed: observed.confirmed,
      watch: watchZonesJSON == null ? null : watchMax(HeartRateZoneCalculator.watchZones(watchZonesJSON)),
      peak: observed.peak,
      age: age,
    );
  }

  /// HFmax aus den Zonen der Uhr (erste Sportart mit Wert).
  static int? watchMax(List<WatchZones> zones) => zones.map((zones) => zones.maxHeartRate).nonNulls.firstOrNull;
}
