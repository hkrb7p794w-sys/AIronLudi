import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// Kachel mit Titel und Wert.
final class TrainingTile {
  const TrainingTile(this.title, this.value);

  final String title;
  final String value;

  @override
  bool operator ==(Object other) => other is TrainingTile && other.title == title && other.value == value;

  @override
  int get hashCode => Object.hash(title, value);

  @override
  String toString() => 'TrainingTile($title, $value)';
}

/// Verlauf einer Kennzahl über 28 Tage.
final class TrendCard {
  const TrendCard({
    required this.title,
    required this.unit,
    required this.digits,
    required this.higherIsBetter,
    required this.trend,
  });

  final String title;
  final String unit;
  final int digits;

  /// Höher ist besser (für die Farbe der Veränderung); `null` = neutral.
  final bool? higherIsBetter;
  final MetricTrend trend;
}

/// Verläufe und Kennzahlen wie im Home-Assistant-Dashboard (Erholung, Laufen/Rad/Schwimmen, Herzfrequenz).
/// Gerechnet wird in `coach_core`; hier wird nur zusammengestellt (Port von `TrainingViewModel`).
final class TrainingController extends ChangeNotifier {
  static const recoveryDays = 28;

  CalendarDay today = CalendarDay.today();
  List<TrendCard> recovery = const [];
  List<TrainingTile> tiles = const [];
  bool hasReadinessValues = false;
  bool hasLoaded = false;
  DailyMetrics? sleepStages;
  List<WeekVolume> weeks = const [];
  MetricTrend? vo2Run;
  MetricTrend? vo2Bike;
  HeartRateZoneReport? zones;

  /// FIT-Auswertungen (aerobe Kopplung, Runden für den Pace-Check).
  List<ActivityAnalysis> analyses = const [];
  double? restingHeartRate;

  void update({
    required List<DailyMetrics> days,
    required List<GarminActivity> activities,
    required GarminProfile? profile,
    required JsonValue? watchZones,
    required HeartRateOverrides overrides,
    List<ActivityAnalysis> analyses = const [],
    int? age,
    DateTime? now,
  }) {
    final today = CalendarDay.fromDate(now ?? DateTime.now());
    this.today = today;
    hasLoaded = true;
    final sorted = [...days]..sort((a, b) => a.day.compareTo(b.day));
    TrendCard card(
      String title,
      String unit,
      double? Function(DailyMetrics metrics) field, {
      int digits = 0,
      required bool? higherIsBetter,
    }) => TrendCard(
      title: title,
      unit: unit,
      digits: digits,
      higherIsBetter: higherIsBetter,
      trend: MetricTrend(MetricTrend.values(sorted, field), days: recoveryDays, today: today),
    );
    recovery = [
      card(tr('HRV · 7-Tage-Schnitt'), 'ms', (metrics) => metrics.hrvWeeklyAverage, higherIsBetter: null),
      card(tr('Ruhepuls'), 'bpm', (metrics) => metrics.restingHeartRate, higherIsBetter: false),
      card(tr('Schlaf'), 'h', (metrics) => metrics.sleepHours, digits: 1, higherIsBetter: null),
      card(
        tr('{0} (Höchstwert)', [AppTerms.bodyBattery]),
        '',
        (metrics) => metrics.bodyBatteryHigh,
        higherIsBetter: true,
      ),
    ].where((card) => card.trend.points.isNotEmpty).toList();

    DailyMetrics? lastWhere(bool Function(DailyMetrics metrics) test) => sorted.lastWhere(test, orElse: () => _none);
    DailyMetrics? found(DailyMetrics? value) => identical(value, _none) ? null : value;
    final latest =
        found(lastWhere((metrics) => metrics.day == today)) ??
        found(lastWhere((metrics) => metrics.day == today.adding(-1)));
    sleepStages = found(lastWhere((metrics) => metrics.deepSleepSeconds != null && metrics.day >= today.adding(-1)));
    // Tageswerte (Garmin maxmet, Health) zuerst: sie sind aktueller als das Profil (Wunsch vom 21.12.2026).
    final runVO2 = VO2MaxHistory.combined(activities, sorted, sport: ActivitySport.run);
    final bikeVO2 = VO2MaxHistory.combined(activities, sorted, sport: ActivitySport.bike);
    vo2Run = runVO2.isEmpty ? null : MetricTrend(runVO2, days: 180, today: today);
    vo2Bike = bikeVO2.isEmpty ? null : MetricTrend(bikeVO2, days: 180, today: today);
    final vo2 = runVO2.lastOrNull?.value ?? profile?.vo2MaxRunning;
    tiles = tilesFor(latest: latest, vo2Max: vo2, vo2MaxBike: bikeVO2.lastOrNull?.value ?? profile?.vo2MaxCycling);

    hasReadinessValues = WatchValues.recent(sorted, today: today).readiness;
    this.analyses = analyses;
    restingHeartRate = found(lastWhere((metrics) => metrics.restingHeartRate != null))?.restingHeartRate;
    weeks = WeekVolume.history(activities, today: today, weeks: 12);
    zones = HeartRateZoneCalculator.report(
      activities: activities,
      watchZonesJSON: watchZones,
      profile: profile,
      overrides: overrides,
      today: today,
      age: age,
    );
    notifyListeners();
  }

  static final _none = DailyMetrics(const CalendarDay(1, 1, 1));

  /// Pace-Check mit der eingestellten Schwellenpace; ohne Ruhepuls wie im Altbestand 50 bpm.
  PaceResult paceCheck({required int thresholdPace}) => PaceCheck.evaluate(
    ActivityAnalysisPlanner.paceSessions(analyses, today: today),
    thresholdPace: thresholdPace,
    lthr: zones?.run.lactateThreshold?.toDouble(),
    // Ohne Altersschätzung: sie weicht für eine Bewertung der Intervalle zu weit ab.
    maxHeartRate: zones?.measuredMaxHeartRate?.toDouble(),
    restingHeartRate: restingHeartRate ?? 50,
  );

  List<ActivityAnalysis> decoupled(DecouplingSport sport) => ActivityAnalysisPlanner.decoupled(analyses, sport: sport);

  List<ActivityAnalysis> get skippedDecoupling => ActivityAnalysisPlanner.skipped(analyses);

  /// Garmins Readiness-Stufen und WHOOPs Recovery-Farben auf Deutsch.
  static const readinessLevelGerman = {
    'PRIME': 'Top',
    'HIGH': 'Hoch',
    'MODERATE': 'Mittel',
    'LOW': 'Niedrig',
    'POOR': 'Schlecht',
    WhoopRecoveryLevel.green: 'Grün (WHOOP)',
    WhoopRecoveryLevel.yellow: 'Gelb (WHOOP)',
    WhoopRecoveryLevel.red: 'Rot (WHOOP)',
  };

  static List<TrainingTile> tilesFor({
    required DailyMetrics? latest,
    required double? vo2Max,
    required double? vo2MaxBike,
  }) {
    String? text(double? value, [String unit = '', int digits = 0]) {
      if (value == null) return null;
      // Wie `.number.precision(.fractionLength(digits))` in Swift: feste Nachkommastellen, deutsche Gruppierung.
      final number = NumberFormat.decimalPatternDigits(locale: L10n.locale, decimalDigits: digits).format(value);
      return unit.isEmpty ? number : '$number $unit';
    }

    final metrics = latest;
    final battery = switch (metrics?.bodyBatteryHigh) {
      final high? =>
        '${high.toInt()}${metrics?.bodyBatteryLow == null ? '' : ' / ${metrics!.bodyBatteryLow!.toInt()}'}',
      null => null,
    };
    final flow = metrics?.bodyBatteryCharged != null && metrics?.bodyBatteryDrained != null
        ? '+${metrics!.bodyBatteryCharged!.toInt()} / −${metrics.bodyBatteryDrained!.toInt()}'
        : null;
    final readiness = switch (metrics?.trainingReadiness) {
      final score? =>
        '${score.toInt()}${metrics?.trainingReadinessLevel == null ? '' : ' · ${tr(readinessLevelGerman[metrics!.trainingReadinessLevel!.toUpperCase()] ?? metrics.trainingReadinessLevel!)}'}',
      null => null,
    };
    final heart = metrics?.minHeartRate != null && metrics?.maxHeartRate != null
        ? tr('{0} / {1} bpm', [metrics!.minHeartRate!.toInt(), metrics.maxHeartRate!.toInt()])
        : null;
    final load = switch (metrics?.acuteLoad) {
      final acute? => '${acute.toInt()} / ${metrics?.chronicLoad == null ? '–' : '${metrics!.chronicLoad!.toInt()}'}',
      null => null,
    };
    final candidates = <(String, String?)>[
      (tr('Trainingsbereitschaft'), readiness),
      (
        tr('Trainingsstatus'),
        metrics?.trainingStatus == null ? null : GarminConnectMetrics.trainingStatusGerman(metrics!.trainingStatus!),
      ),
      (tr('Endurance Score'), text(metrics?.enduranceScore)),
      (tr('{0} (hoch / tief)', [AppTerms.bodyBattery]), battery),
      (tr('Geladen / verbraucht'), flow),
      (tr('Schlaf-Score'), text(metrics?.sleepScore)),
      (tr('HRV letzte Nacht'), text(metrics?.hrvLastNightAverage, 'ms')),
      ('HRV-Status', metrics?.hrvStatus == null ? null : RecoveryEvaluator.hrvStatusText(metrics!.hrvStatus!)),
      (tr('Stress (Ø)'), text(metrics?.stressAverage)),
      (tr('Atemfrequenz'), text(metrics?.respirationWaking ?? metrics?.respirationSleep, '/min', 1)),
      ('SpO2', text(metrics?.spo2Average, '%')),
      (tr('VO2max Laufen'), text(vo2Max, '', 1)),
      (tr('VO2max Rad'), text(vo2MaxBike, '', 1)),
      (tr('Fitnessalter'), text(metrics?.fitnessAge, tr('J.'), 1)),
      (tr('Schritte'), text(metrics?.steps)),
      (tr('Ruhekalorien'), text(metrics?.restingKilocalories, 'kcal')),
      (tr('Puls tief / hoch'), heart),
      (tr('Erholungszeit'), text(metrics?.recoveryHours, 'h')),
      (tr('Belastung akut / chronisch'), load),
    ];
    return [
      for (final (title, value) in candidates)
        if (value != null) TrainingTile(title, value),
    ];
  }
}
