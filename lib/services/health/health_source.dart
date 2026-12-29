import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:health/health.dart';

import '../../data/settings/settings_store.dart';

/// Zahlenwerte aus Apple Health bzw. Health Connect.
enum HealthQuantity {
  steps('Schritte'),
  activeEnergy('Aktive Kalorien'),
  basalEnergy('Ruhekalorien'),
  restingHeartRate('Ruhepuls'),
  hrv('HRV'),
  respiratoryRate('Atemfrequenz'),
  oxygenSaturation('Sauerstoff'),
  heartRate('Puls'),
  bodyMass('Gewicht'),
  vo2Max('VO2max'),
  distanceWalkingRunning('Strecke Gehen/Laufen'),
  distanceCycling('Strecke Rad'),
  distanceSwimming('Strecke Schwimmen');

  const HealthQuantity(this._label);

  /// Deutsche Bezeichnung für Meldungen.
  final String _label;
  String get label => tr(_label);
}

/// Eine Probe mit Zeitraum, Wert (in der Einheit der App: kcal, ms, /min, Anteil, kg, m) und Quelle.
final class HealthQuantitySample {
  const HealthQuantitySample({required this.start, required this.end, required this.value, required this.source});

  final DateTime start;
  final DateTime end;
  final double value;
  final String source;
}

/// Zugriff auf die Gesundheitsdaten; in Tests durch eine Nachbildung ersetzt.
abstract interface class HealthSource {
  Future<bool> get isAvailable;

  bool get reportsBasalEnergyAsDailyRate;

  abstract bool wasInterrupted;

  /// Einmal Berechtigung anfragen (iOS zeigt die Abfrage nur für neue Datentypen).
  Future<void> requestAccess();

  Future<List<HealthQuantitySample>> quantities(HealthQuantity kind, {required DateTime from, required DateTime to});

  Future<List<SleepSample>> sleep({required DateTime from, required DateTime to});

  Future<List<HealthWorkout>> workouts({required DateTime from, required DateTime to});
}

/// Keine Berechtigung erteilt.
final class HealthAccessDenied implements Exception {
  const HealthAccessDenied();

  @override
  String toString() => tr('Zugriff auf die Gesundheitsdaten wurde nicht erlaubt.');
}

/// HealthKit nimmt keine Anfrage an, weil der installierten App das HealthKit-Entitlement fehlt (SideStore mit
/// kostenloser Apple-ID entfernt es, siehe `HealthAccessDiagnosis`). iOS trägt die App dann auch nicht unter
/// Health › Datenzugriff & Geräte ein, und daran ändert in der App nichts etwas.
final class HealthNotEntitled implements Exception {
  const HealthNotEntitled();

  @override
  String toString() => tr(
    'Dieser Installation fehlt die Berechtigung für Apple Health (SideStore mit kostenloser Apple-ID entfernt sie). '
    'Deshalb steht AIronLudi auch nicht in den Health-Einstellungen des Geräts. Die App funktioniert ohne Apple '
    'Health weiter.',
  );
}

/// Ob HealthKit Anfragen abweist, weil der Installation das Entitlement fehlt. Nur für iOS nach einem `false` von
/// `requestAuthorization`: Das Paket verschluckt dort den Fehler, die Statusabfrage (ohne Fenster) gibt ihn weiter.
Future<bool> lacksHealthKitEntitlement(
  Health health,
  List<HealthDataType> types,
  List<HealthDataAccess> permissions,
) async {
  try {
    await health.getRequestStatusForAuthorization(types, permissions: permissions);
    return false;
  } on Object catch (error) {
    return HealthErrorInfo(domain: '${error.runtimeType}', code: 0, message: '$error').isMissingEntitlement;
  }
}

/// Umsetzung mit dem Paket `health` (HealthKit auf iOS, Health Connect auf Android).
final class PluginHealthSource implements HealthSource {
  @override
  bool wasInterrupted = false;

  PluginHealthSource({Health? health, bool? isIOS, this._settings})
    : _health = health ?? Health(),
      _isIOS = isIOS ?? Platform.isIOS;

  final Health _health;
  final bool _isIOS;
  final SettingsStore? _settings;
  bool _configured = false;
  bool _askedForHistory = false;

  static const _quantityTypes = {
    HealthQuantity.steps: HealthDataType.STEPS,
    HealthQuantity.activeEnergy: HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthQuantity.basalEnergy: HealthDataType.BASAL_ENERGY_BURNED,
    HealthQuantity.restingHeartRate: HealthDataType.RESTING_HEART_RATE,
    HealthQuantity.hrv: HealthDataType.HEART_RATE_VARIABILITY_SDNN,
    HealthQuantity.respiratoryRate: HealthDataType.RESPIRATORY_RATE,
    HealthQuantity.oxygenSaturation: HealthDataType.BLOOD_OXYGEN,
    HealthQuantity.heartRate: HealthDataType.HEART_RATE,
    HealthQuantity.bodyMass: HealthDataType.WEIGHT,
    HealthQuantity.vo2Max: HealthDataType.VO2_MAX,
    HealthQuantity.distanceWalkingRunning: HealthDataType.DISTANCE_WALKING_RUNNING,
    HealthQuantity.distanceCycling: HealthDataType.DISTANCE_CYCLING,
    HealthQuantity.distanceSwimming: HealthDataType.DISTANCE_SWIMMING,
  };

  static const _healthConnectQuantityTypes = {
    HealthQuantity.hrv: HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
    HealthQuantity.distanceWalkingRunning: HealthDataType.DISTANCE_DELTA,
    HealthQuantity.distanceCycling: HealthDataType.DISTANCE_DELTA,
    HealthQuantity.distanceSwimming: HealthDataType.DISTANCE_DELTA,
  };

  static const _healthConnectWorkoutTotals = [HealthDataType.DISTANCE_DELTA, HealthDataType.TOTAL_CALORIES_BURNED];

  static const _sleepTypes = {
    HealthDataType.SLEEP_IN_BED: SleepStage.inBed,
    HealthDataType.SLEEP_ASLEEP: SleepStage.asleep,
    HealthDataType.SLEEP_AWAKE: SleepStage.awake,
    HealthDataType.SLEEP_LIGHT: SleepStage.core,
    HealthDataType.SLEEP_DEEP: SleepStage.deep,
    HealthDataType.SLEEP_REM: SleepStage.rem,
    HealthDataType.SLEEP_SESSION: SleepStage.asleep,
  };

  HealthDataType _typeOf(HealthQuantity kind) =>
      (_isIOS ? null : _healthConnectQuantityTypes[kind]) ?? _quantityTypes[kind]!;

  bool _isTypeAvailable(HealthDataType type) => (_isIOS ? dataTypeKeysIOS : dataTypeKeysAndroid).contains(type);

  List<HealthDataType> get _readTypes => {
    ...HealthQuantity.values.map(_typeOf),
    ..._sleepTypes.keys,
    HealthDataType.WORKOUT,
    if (!_isIOS) ..._healthConnectWorkoutTotals,
  }.where(_isTypeAvailable).toList();

  @override
  bool get reportsBasalEnergyAsDailyRate => !_isIOS;

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<bool> get isAvailable async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    try {
      await _configure();
      return await _health.isHealthConnectAvailable();
    } on Object {
      return false;
    }
  }

  @override
  Future<void> requestAccess() async {
    await _configure();
    final types = _readTypes;
    final permissions = [for (final _ in types) HealthDataAccess.READ];
    if (await _health.requestAuthorization(types, permissions: permissions)) {
      if (!_isIOS) await _requestHistoryAccess();
      return;
    }
    // Nur Android lehnt erkennbar ab. iOS meldet aus Datenschutzgründen nie, ob Lesen erlaubt wurde: `false` heißt
    // dort, HealthKit hat die Anfrage gar nicht angenommen. Ohne Entitlement klappt nie etwas; sonst (etwa eine
    // Anfrage im Hintergrund) bleibt es beim bisherigen Weg, die Abfragen melden dann selbst, was fehlt.
    if (!_isIOS) throw const HealthAccessDenied();
    if (await lacksHealthKitEntitlement(_health, types, permissions)) throw const HealthNotEntitled();
  }

  Future<void> _requestHistoryAccess() async {
    if (_askedForHistory || (_settings?.boolValue(SettingsKeys.healthHistoryDeclined) ?? false)) return;
    if (!await _health.isHealthDataHistoryAvailable()) return;
    if (await _health.isHealthDataHistoryAuthorized()) return;
    _askedForHistory = true;
    if (await _health.requestHealthDataHistoryAuthorization()) return;
    await _settings?.setBool(SettingsKeys.healthHistoryDeclined, true);
  }

  Future<List<HealthDataPoint>> _points(List<HealthDataType> types, DateTime from, DateTime to) async {
    await _configure();
    final available = types.where(_isTypeAvailable).toList();
    if (available.isEmpty) return const [];
    try {
      return await _health.getHealthDataFromTypes(types: available, startTime: from, endTime: to);
    } on HealthException catch (error) {
      if (await _isInterruption(error, available)) wasInterrupted = true;
      if (isSilentGap(error)) return const [];
      rethrow;
    }
  }

  Future<bool> _isInterruption(HealthException error, List<HealthDataType> types) async {
    if (error.errorCode == HealthErrorCode.deviceLocked) return true;
    if (_isIOS || error.errorCode != HealthErrorCode.permissionDenied) return false;
    final reads = [for (final _ in types) HealthDataAccess.READ];
    return await _health.hasPermissions(types, permissions: reads) ?? false;
  }

  /// Seit health 14 melden Lesefehler sich als Ausnahme (vorher eine leere Liste). Zwei Fälle bleiben wie bisher still,
  /// weil der nächste Abruf im Vordergrund die Daten holt: gesperrtes iPhone (Health gibt erst nach dem Entsperren
  /// Daten heraus) und fehlende Erlaubnis im Hintergrund (Health Connect liest im Hintergrund nur mit eigener
  /// Erlaubnis). Alles andere zählt als Fehler der Quelle.
  static bool isSilentGap(HealthException error) =>
      error.errorCode == HealthErrorCode.deviceLocked || error.errorCode == HealthErrorCode.permissionDenied;

  static String _sourceOf(HealthDataPoint point) => point.sourceId.isEmpty ? point.sourceName : point.sourceId;

  static double? _number(HealthDataPoint point) => switch (point.value) {
    NumericHealthValue(:final numericValue) => numericValue.toDouble(),
    _ => null,
  };

  @override
  Future<List<HealthQuantitySample>> quantities(
    HealthQuantity kind, {
    required DateTime from,
    required DateTime to,
  }) async {
    final type = _typeOf(kind);
    return [
      for (final point in await _points([type], from, to))
        if (_number(point) case final value?)
          HealthQuantitySample(start: point.dateFrom, end: point.dateTo, value: value, source: _sourceOf(point)),
    ];
  }

  @override
  Future<List<SleepSample>> sleep({required DateTime from, required DateTime to}) async => [
    for (final point in await _points(_sleepTypes.keys.toList(), from, to))
      if (_sleepTypes[point.type] case final stage?)
        SleepSample(
          start: point.dateFrom,
          end: point.dateTo,
          stage: stage,
          source: _sourceOf(point),
          isWholeSession: point.type == HealthDataType.SLEEP_SESSION,
        ),
  ];

  @override
  Future<List<HealthWorkout>> workouts({required DateTime from, required DateTime to}) async {
    final points = await _points([HealthDataType.WORKOUT], from, to);
    if (points.isEmpty) return const [];
    // Puls je Workout aus den Pulswerten im Zeitraum (das Paket liefert keine Workout-Statistik). Ohne Puls (Fehler
    // beim Lesen) kommen die Workouts trotzdem.
    final heart = await _points([HealthDataType.HEART_RATE], from, to).catchError((Object _) => <HealthDataPoint>[]);
    return [
      for (final point in points)
        if (point.value case final WorkoutHealthValue workout) _workout(point, workout, heart),
    ];
  }

  static HealthWorkout _workout(HealthDataPoint point, WorkoutHealthValue value, List<HealthDataPoint> heart) {
    final rates = [
      for (final sample in heart)
        if (!sample.dateFrom.isBefore(point.dateFrom) && !sample.dateFrom.isAfter(point.dateTo)) ?_number(sample),
    ];
    return HealthWorkout(
      uuid: uuidOf(point.uuid),
      typeKey: typeKey(value.workoutActivityType),
      start: point.dateFrom,
      end: point.dateTo,
      distanceMeters: value.totalDistance?.toDouble(),
      kilocalories: value.totalEnergyBurned?.toDouble(),
      averageHeartRate: rates.isEmpty ? null : rates.reduce((a, b) => a + b) / rates.length,
      maxHeartRate: rates.isEmpty ? null : rates.reduce((a, b) => a > b ? a : b),
      elevationGain: null,
      sourceName: point.sourceName,
      // Health Connect liefert keine Kennung, dafür als Namen den Paketnamen der App.
      sourceBundle: _sourceOf(point),
    );
  }

  static final _hexUuid = RegExp(r'^[0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12}$');

  /// Kennungen, die keine UUID sind (manche Health-Connect-Quellen), werden stabil in eine UUID-Form gebracht, damit die
  /// Aktivitäts-ID (`HealthImport.activityID`) daraus entsteht.
  static String uuidOf(String id) {
    if (_hexUuid.hasMatch(id)) return id;
    final a = fnv1a64Text(id).toRadixString(16).padLeft(16, '0');
    final b = fnv1a64Text('$id#').toRadixString(16).padLeft(16, '0');
    final hex = '$a$b';
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// Sportart als Garmin-Schlüssel (wie `HealthImportService.typeKey` in Swift).
  static String typeKey(HealthWorkoutActivityType type) => switch (type) {
    HealthWorkoutActivityType.RUNNING || HealthWorkoutActivityType.RUNNING_TREADMILL => 'running',
    HealthWorkoutActivityType.BIKING ||
    HealthWorkoutActivityType.HAND_CYCLING ||
    HealthWorkoutActivityType.BIKING_STATIONARY => 'cycling',
    HealthWorkoutActivityType.SWIMMING_OPEN_WATER => 'open_water_swimming',
    HealthWorkoutActivityType.SWIMMING || HealthWorkoutActivityType.SWIMMING_POOL => 'lap_swimming',
    HealthWorkoutActivityType.TRADITIONAL_STRENGTH_TRAINING ||
    HealthWorkoutActivityType.FUNCTIONAL_STRENGTH_TRAINING ||
    HealthWorkoutActivityType.STRENGTH_TRAINING ||
    HealthWorkoutActivityType.CORE_TRAINING => 'strength_training',
    HealthWorkoutActivityType.WALKING || HealthWorkoutActivityType.WALKING_TREADMILL => 'walking',
    HealthWorkoutActivityType.HIKING => 'hiking',
    HealthWorkoutActivityType.HIGH_INTENSITY_INTERVAL_TRAINING ||
    HealthWorkoutActivityType.MIXED_CARDIO ||
    HealthWorkoutActivityType.CROSS_TRAINING => 'hiit',
    HealthWorkoutActivityType.YOGA ||
    HealthWorkoutActivityType.PILATES ||
    HealthWorkoutActivityType.FLEXIBILITY ||
    HealthWorkoutActivityType.MIND_AND_BODY => 'yoga',
    HealthWorkoutActivityType.ROWING || HealthWorkoutActivityType.ROWING_MACHINE => 'indoor_rowing',
    HealthWorkoutActivityType.ELLIPTICAL => 'elliptical',
    // Bouldern landet bei Apple Health und Health Connect unter Klettern.
    HealthWorkoutActivityType.CLIMBING || HealthWorkoutActivityType.ROCK_CLIMBING => 'rock_climbing',
    HealthWorkoutActivityType.PADDLE_SPORTS => 'paddling',
    HealthWorkoutActivityType.DANCING => 'dance',
    HealthWorkoutActivityType.BOXING ||
    HealthWorkoutActivityType.KICKBOXING ||
    HealthWorkoutActivityType.MARTIAL_ARTS => 'boxing',
    HealthWorkoutActivityType.STAIR_CLIMBING || HealthWorkoutActivityType.STAIR_CLIMBING_MACHINE => 'stair_climbing',
    _ => 'other',
  };
}
