import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:health/health.dart';

import 'health_source.dart';

/// Fehler beim Speichern eines Workouts in Health.
enum WorkoutWriterError implements Exception {
  unavailable,
  notAuthorized,

  /// Der Installation fehlt das HealthKit-Entitlement (siehe `HealthNotEntitled`).
  notEntitled;

  String get message => switch (this) {
    unavailable => tr('Die Gesundheitsdaten des Telefons sind auf diesem Gerät nicht verfügbar.'),
    notAuthorized => notAuthorizedMessage(isAndroid: Platform.isAndroid),
    notEntitled => tr(
      'Dieser Installation fehlt die Berechtigung dafür (SideStore mit kostenloser Apple-ID entfernt sie).',
    ),
  };

  static String notAuthorizedMessage({required bool isAndroid}) => isAndroid
      ? tr(
          'Keine Schreibberechtigung für Training, Strecke und Kalorien. In Health Connect die Berechtigungen von '
          'AIronLudi prüfen.',
        )
      : tr(
          'Keine Schreibberechtigung für Trainings. In den Einstellungen des Geräts › Apps › Health › Datenzugriff & '
          'Geräte › AIronLudi prüfen.',
        );

  @override
  String toString() => message;
}

/// Speichert eine Krafteinheit als Workout in Health.
abstract interface class WorkoutSaving {
  Future<bool> get isAvailable;

  Future<void> save(GymSession session);
}

/// Speichert eine Fahrt in AIronQuads als Workout in Health.
abstract interface class RideSaving {
  Future<bool> get isAvailable;

  Future<void> saveRide(RideRecording ride);
}

/// Health ist optional (SideStore kann das Entitlement entfernen); Fehler landen als Text in der App.
final class HealthWorkoutWriter implements WorkoutSaving, RideSaving {
  HealthWorkoutWriter({Health? health, bool? isIOS})
    : _health = health ?? Health(),
      _isIOS = isIOS ?? Platform.isIOS,
      _isSupported = isIOS != null || Platform.isIOS || Platform.isAndroid;

  final Health _health;
  final bool _isIOS;
  final bool _isSupported;

  static const _workoutAccess = {HealthDataType.WORKOUT: HealthDataAccess.READ_WRITE};

  static const _healthConnectRideAccess = {
    ..._workoutAccess,
    HealthDataType.DISTANCE_DELTA: HealthDataAccess.WRITE,
    HealthDataType.TOTAL_CALORIES_BURNED: HealthDataAccess.WRITE,
  };

  @override
  Future<bool> get isAvailable async {
    if (!_isSupported) return false;
    try {
      await _health.configure();
      return await _health.isHealthConnectAvailable();
    } on Object {
      return false;
    }
  }

  @override
  Future<void> save(GymSession session) async {
    await _authorize(_workoutAccess);
    await _write(
      () => _health.writeWorkoutData(
        activityType: HealthWorkoutActivityType.TRADITIONAL_STRENGTH_TRAINING,
        start: session.start,
        end: session.end ?? DateTime.now(),
        title: session.title,
      ),
    );
    await _saveHeartRate(session);
  }

  /// Fahrt in AIronQuads: auf iOS Radfahren mit „drinnen“, in Health Connect Radfahren auf dem Ergometer; Strecke und
  /// Energie aus der Aufzeichnung. Die Kennung aus der Startzeit verhindert eine Kopie, wenn dieselbe Fahrt noch einmal
  /// gespeichert wird. Unterwegs mit dem Telefon aufgezeichnet: Laufen, Gehen oder Radfahren im Freien.
  @override
  Future<void> saveRide(RideRecording ride) async {
    await _authorize(_isIOS ? _workoutAccess : _healthConnectRideAccess);
    final id = 'aironludi-${ride.isOutdoor ? 'weg' : 'rolle'}-${ride.start.millisecondsSinceEpoch ~/ 1000}';
    await _write(
      () => _health.writeWorkoutData(
        activityType: switch (ride.sport) {
          TrackSport.run => HealthWorkoutActivityType.RUNNING,
          TrackSport.walk => HealthWorkoutActivityType.WALKING,
          TrackSport.bike => HealthWorkoutActivityType.BIKING,
          null => _isIOS ? HealthWorkoutActivityType.BIKING : HealthWorkoutActivityType.BIKING_STATIONARY,
        },
        start: ride.start,
        end: ride.end,
        totalEnergyBurned: ride.calories,
        totalDistance: ride.summary.distanceMeters.round(),
        title: ride.title,
        metadata: WorkoutMetadata(indoorWorkout: !ride.isOutdoor, syncIdentifier: id, syncVersion: 1),
        clientRecordId: id,
        clientRecordVersion: 1,
      ),
    );
  }

  Future<void> _authorize(Map<HealthDataType, HealthDataAccess> requested) async {
    if (!await isAvailable) throw WorkoutWriterError.unavailable;
    final types = requested.keys.toList();
    final access = requested.values.toList();
    // Auf iOS heißt `false` aus `requestAuthorization`, dass HealthKit die Anfrage nicht angenommen hat (siehe
    // `PluginHealthSource.requestAccess`).
    if (await _health.hasPermissions(types, permissions: access) != true &&
        !await _health.requestAuthorization(types, permissions: access) &&
        _isIOS &&
        await lacksHealthKitEntitlement(_health, types, access)) {
      throw WorkoutWriterError.notEntitled;
    }
  }

  static Future<void> _write(Future<bool> Function() write) async {
    final bool saved;
    try {
      saved = await write();
    } on Object catch (error) {
      if (HealthErrorInfo(domain: '${error.runtimeType}', code: 0, message: '$error').isMissingEntitlement) {
        throw WorkoutWriterError.notEntitled;
      }
      rethrow;
    }
    if (!saved) throw WorkoutWriterError.notAuthorized;
  }

  /// Minutenwerte vom Pulssender (Verbesserung 20) als Herzfrequenz. Das Workout ist zu diesem Zeitpunkt schon
  /// gespeichert; fehlt die Berechtigung oder klappt ein Wert nicht, bleibt es ohne Puls.
  Future<void> _saveHeartRate(GymSession session) async {
    final samples = session.heartRate?.samples(session.start) ?? const [];
    if (samples.isEmpty) return;
    try {
      const types = [HealthDataType.HEART_RATE];
      const access = [HealthDataAccess.WRITE];
      if (await _health.hasPermissions(types, permissions: access) != true &&
          !await _health.requestAuthorization(types, permissions: access)) {
        return;
      }
      for (final sample in samples) {
        await _health.writeHealthData(
          value: sample.bpm.toDouble(),
          unit: HealthDataUnit.BEATS_PER_MINUTE,
          type: HealthDataType.HEART_RATE,
          startTime: sample.at,
          endTime: sample.at,
        );
      }
    } on Object {
      // Puls ist eine Zugabe; das Workout steht.
    }
  }
}

/// Prüft, ob Health in dieser Installation funktioniert (wie `HealthKitProbe`): Rechte anfragen, Workouts der letzten
/// 30 Tage lesen und das Ergebnis mit `HealthAccessDiagnosis.evaluate` bewerten.
final class HealthProbe {
  HealthProbe({Health? health, bool? isIOS})
    : _health = health ?? Health(),
      _isIOS = isIOS ?? Platform.isIOS,
      _isSupported = isIOS != null || Platform.isIOS || Platform.isAndroid;

  final Health _health;
  final bool _isIOS;
  final bool _isSupported;

  List<HealthDataType> get _readTypes => [
    HealthDataType.WORKOUT,
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.HEART_RATE,
    HealthDataType.RESTING_HEART_RATE,
    _isIOS ? HealthDataType.HEART_RATE_VARIABILITY_SDNN : HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
  ];

  static HealthErrorInfo _info(Object error) =>
      HealthErrorInfo(domain: error.runtimeType.toString(), code: 0, message: '$error');

  Future<HealthAccessDiagnosis> run() async {
    if (!_isSupported) return HealthAccessDiagnosis.unavailable;
    try {
      await _health.configure();
      if (!await _health.isHealthConnectAvailable()) return HealthAccessDiagnosis.unavailable;
    } on Object {
      return HealthAccessDiagnosis.unavailable;
    }
    final types = _readTypes;
    HealthErrorInfo? authorizationError;
    try {
      await _health.requestAuthorization(
        types,
        permissions: [
          for (final type in types)
            type == HealthDataType.WORKOUT ? HealthDataAccess.READ_WRITE : HealthDataAccess.READ,
        ],
      );
    } on Object catch (error) {
      authorizationError = _info(error);
    }

    int? readableWorkouts;
    HealthErrorInfo? queryError;
    if (authorizationError == null) {
      try {
        final now = DateTime.now();
        readableWorkouts = (await _health.getHealthDataFromTypes(
          types: const [HealthDataType.WORKOUT],
          startTime: now.subtract(const Duration(days: 30)),
          endTime: now,
        )).length;
      } on Object catch (error) {
        queryError = _info(error);
      }
    }
    final share = await _health
        .hasPermissions(const [HealthDataType.WORKOUT], permissions: const [HealthDataAccess.WRITE])
        .catchError((Object _) => null);
    return HealthAccessDiagnosis.evaluate(
      isHealthDataAvailable: true,
      authorizationError: authorizationError,
      workoutShareStatus: switch (share) {
        true => WorkoutShareStatus.authorized,
        false => WorkoutShareStatus.denied,
        null => WorkoutShareStatus.notDetermined,
      },
      readableWorkouts: readableWorkouts,
      queryError: queryError,
    );
  }
}
