// Import aus Apple Health bzw. Health Connect gegen eine nachgebildete Quelle.
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/repositories/source_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/settings/settings_sections.dart' show healthImportFooter;
import 'package:aironludi/services/garmin/activity_stores.dart';
import 'package:aironludi/services/health/health_import_service.dart';
import 'package:aironludi/services/health/health_source.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';

import 'health_entitlement_test.dart' show FakeHealth;

final class FakeHealthSource implements HealthSource {
  @override
  bool wasInterrupted = false;

  /// Gesperrtes iPhone: Jede Abfrage liefert nichts.
  bool locked = false;

  final Map<HealthQuantity, List<HealthQuantitySample>> samples = {};
  List<SleepSample> nights = [];
  List<HealthWorkout> workoutList = [];
  final Set<HealthQuantity> failing = {};
  Object? accessError;

  @override
  bool reportsBasalEnergyAsDailyRate = false;

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<void> requestAccess() async {
    if (accessError case final error?) throw error;
  }

  @override
  Future<List<HealthQuantitySample>> quantities(
    HealthQuantity kind, {
    required DateTime from,
    required DateTime to,
  }) async {
    if (failing.contains(kind)) throw StateError('kaputt');
    if (locked) wasInterrupted = true;
    if (locked) return const [];
    return [
      for (final sample in samples[kind] ?? const <HealthQuantitySample>[])
        if (!sample.start.isBefore(from) && !sample.start.isAfter(to)) sample,
    ];
  }

  @override
  Future<List<SleepSample>> sleep({required DateTime from, required DateTime to}) async => [
    // Wie HealthKit mit `strictStartDate`: nur Phasen, die im Zeitraum beginnen.
    for (final night in nights)
      if (!night.start.isBefore(from) && !night.start.isAfter(to)) night,
  ];

  @override
  Future<List<HealthWorkout>> workouts({required DateTime from, required DateTime to}) async => workoutList;
}

HealthQuantitySample sample(DateTime start, double value, {String source = 'watch'}) =>
    HealthQuantitySample(start: start, end: start.add(const Duration(minutes: 1)), value: value, source: source);

final class _AvailableSource implements HealthSource {
  _AvailableSource(this._source);

  final HealthSource _source;

  @override
  Future<bool> get isAvailable async => true;

  @override
  bool get wasInterrupted => _source.wasInterrupted;

  @override
  set wasInterrupted(bool value) => _source.wasInterrupted = value;

  @override
  bool get reportsBasalEnergyAsDailyRate => _source.reportsBasalEnergyAsDailyRate;

  @override
  Future<void> requestAccess() => _source.requestAccess();

  @override
  Future<List<HealthQuantitySample>> quantities(HealthQuantity kind, {required DateTime from, required DateTime to}) =>
      _source.quantities(kind, from: from, to: to);

  @override
  Future<List<SleepSample>> sleep({required DateTime from, required DateTime to}) => _source.sleep(from: from, to: to);

  @override
  Future<List<HealthWorkout>> workouts({required DateTime from, required DateTime to}) =>
      _source.workouts(from: from, to: to);
}

const _healthConnectPermissions = {
  HealthDataType.WORKOUT: 'EXERCISE',
  HealthDataType.DISTANCE_DELTA: 'DISTANCE',
  HealthDataType.TOTAL_CALORIES_BURNED: 'TOTAL_CALORIES_BURNED',
  HealthDataType.ACTIVE_ENERGY_BURNED: 'ACTIVE_CALORIES_BURNED',
  HealthDataType.BASAL_ENERGY_BURNED: 'BASAL_METABOLIC_RATE',
  HealthDataType.STEPS: 'STEPS',
  HealthDataType.HEART_RATE: 'HEART_RATE',
  HealthDataType.RESTING_HEART_RATE: 'RESTING_HEART_RATE',
  HealthDataType.HEART_RATE_VARIABILITY_RMSSD: 'HEART_RATE_VARIABILITY',
  HealthDataType.RESPIRATORY_RATE: 'RESPIRATORY_RATE',
  HealthDataType.BLOOD_OXYGEN: 'OXYGEN_SATURATION',
  HealthDataType.VO2_MAX: 'VO2_MAX',
  HealthDataType.WEIGHT: 'WEIGHT',
  HealthDataType.SLEEP_ASLEEP: 'SLEEP',
  HealthDataType.SLEEP_AWAKE: 'SLEEP',
  HealthDataType.SLEEP_LIGHT: 'SLEEP',
  HealthDataType.SLEEP_DEEP: 'SLEEP',
  HealthDataType.SLEEP_REM: 'SLEEP',
  HealthDataType.SLEEP_SESSION: 'SLEEP',
};

Set<String> _permissionsOf(Map<HealthDataType, HealthDataAccess> request) => {
  for (final MapEntry(key: type, value: access) in request.entries) ...[
    if (access != HealthDataAccess.WRITE) 'READ_${_healthConnectPermissions[type]}',
    if (access != HealthDataAccess.READ) 'WRITE_${_healthConnectPermissions[type]}',
  ],
};

Set<String> _manifestPermissions() => {
  for (final match in RegExp(
    r'<uses-permission android:name="android\.permission\.health\.(\w+)"',
  ).allMatches(File('android/app/src/main/AndroidManifest.xml').readAsStringSync()))
    match[1]!,
};

RideRecording _track(TrackSport? sport) => RideRecording(
  title: 'Runde',
  route: true,
  sport: sport,
  samples: [
    for (var second = 1; second <= 60; second++)
      RideSample(
        power: 200,
        speed: 5,
        distance: second * 5.0,
        time: DateTime(2026, 11, 12, 18).add(Duration(seconds: second)),
      ),
  ],
);

final _strengthSession = GymSession(
  workoutKey: null,
  title: 'Push',
  start: DateTime(2026, 11, 12, 18),
  end: DateTime(2026, 11, 12, 19),
  exercises: const [],
  heartRate: const HeartRateSummary(averageBpm: 120, maximumBpm: 140, seconds: 60, minutes: [120]),
);

HealthDataPoint _connectPoint(HealthDataType type, DateTime start, HealthValue value, {String app = 'com.uhr'}) =>
    HealthDataPoint(
      uuid: '$type-$start-$app',
      value: value,
      type: type,
      unit: HealthDataUnit.NO_UNIT,
      dateFrom: start,
      dateTo: start.add(const Duration(minutes: 30)),
      sourcePlatform: HealthPlatformType.googleHealthConnect,
      sourceDeviceId: '',
      sourceId: '',
      sourceName: app,
    );

void main() {
  late CoachDatabase db;
  late SettingsStore settings;
  final now = DateTime(2026, 11, 13, 9);
  final yesterday = DateTime(2026, 11, 12, 10);

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    settings = await SettingsStore.open(db);
  });

  tearDown(() async {
    await settings.close();
    await db.close();
  });

  test('Tagesstatistik: Summe ohne doppelte Quellen, Mittel und Minimum', () {
    final samples = [
      sample(yesterday, 4000, source: 'iphone'),
      sample(yesterday, 5000, source: 'watch'),
      sample(yesterday.add(const Duration(hours: 2)), 1000, source: 'watch'),
    ];
    const day = CalendarDay(2026, 11, 12);
    expect(HealthImportService.cumulativeSum(samples)[day], 6000);
    expect(HealthImportService.average(samples)[day], closeTo(3333.3, 0.1));
    expect(HealthImportService.minimum(samples)[day], 1000);
  });

  test('Import: Tageswerte, Workouts ohne eigene, Gewicht, Meldung mit Problemen', () async {
    final source = FakeHealthSource()
      ..samples[HealthQuantity.steps] = [sample(yesterday, 8000)]
      ..samples[HealthQuantity.restingHeartRate] = [sample(yesterday, 52), sample(yesterday, 54)]
      ..samples[HealthQuantity.bodyMass] = [sample(yesterday, 71.5)]
      ..failing.add(HealthQuantity.respiratoryRate)
      ..workoutList = [
        HealthWorkout(
          uuid: newUuid(),
          typeKey: 'running',
          start: DateTime(2026, 11, 12, 18),
          end: DateTime(2026, 11, 12, 18, 45),
          distanceMeters: 8000,
          sourceName: 'Apple Watch',
          sourceBundle: 'com.apple.health',
        ),
        HealthWorkout(
          uuid: newUuid(),
          typeKey: 'strength_training',
          start: DateTime(2026, 11, 12, 7),
          end: DateTime(2026, 11, 12, 8),
          sourceName: 'Coach',
          sourceBundle: 'io.github.hkrb7p794w.coach',
        ),
      ];
    final service = HealthImportService(
      source: source,
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
      reportStore: ActivityReportStore(),
    )..isEnabled = true;
    await service.importNow(garminConnected: true, now: now);

    final metrics = await MetricsRepository(db).day(const CalendarDay(2026, 11, 12));
    expect(metrics?.steps, 8000);
    expect(metrics?.restingHeartRate, 53);
    final activities = await ActivityRepository(db).all();
    expect(activities.map((activity) => activity.typeKey), ['running']);
    expect(activities.single.id, isNegative);
    expect(service.weights.single.kilograms, 71.5);
    expect(service.lastImport, now);
    expect(service.lastResult, startsWith('1 Tage, 1 neue Aktivitäten aus den Gesundheitsdaten'));
    expect(service.lastProblem, 'Nicht lesbar: Atemfrequenz');
  });

  test('Tageswerte lassen sich nicht speichern: der nächste Import läuft wieder', () async {
    final service = HealthImportService(
      source: FakeHealthSource()..samples[HealthQuantity.steps] = [sample(yesterday, 8000)],
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await db.customStatement(
      "CREATE TRIGGER voll BEFORE INSERT ON daily_metrics_records BEGIN SELECT RAISE(ABORT, 'voll'); END",
    );
    await expectLater(service.importNow(garminConnected: false, now: now), throwsA(anything));
    expect(service.isImporting, isFalse);
    await db.customStatement('DROP TRIGGER voll');
    await service.importNow(garminConnected: false, now: now);
    expect(service.lastImport, now);
  });

  test('tägliche Abrufe kürzen den Schlaf nicht', () async {
    final source = FakeHealthSource()
      ..nights = [
        for (var day = 1; day <= 12; day++)
          for (var part = 0; part < 8; part++)
            SleepSample(
              start: DateTime(2026, 11, day, 23 + part),
              end: DateTime(2026, 11, day, 24 + part),
              stage: SleepStage.core,
              source: 'watch',
            ),
      ];
    final service = HealthImportService(
      source: source,
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
      sources: SourceStore(db, settings),
    )..isEnabled = true;
    for (var day = 3; day <= 13; day++) {
      await service.importNow(garminConnected: false, now: DateTime(2026, 11, day, 9));
    }
    final hours = [for (final day in await MetricsRepository(db).all()) (day.sleepSeconds ?? 0) / 3600];
    expect(hours, hasLength(12));
    expect(hours, everyElement(8.0));
  });

  test('gesperrtes iPhone: Gewichte und Zeitpunkt des letzten Abrufs bleiben', () async {
    final source = FakeHealthSource()..samples[HealthQuantity.bodyMass] = [sample(yesterday, 71.5)];
    final service = HealthImportService(
      source: source,
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await service.importNow(garminConnected: false, now: now);
    final last = service.lastImport;
    source.locked = true;
    await service.importNow(garminConnected: false, now: now.add(const Duration(hours: 1)));
    expect(service.weights, hasLength(1));
    expect(service.lastImport, last);
    source.locked = false;
    await service.importNow(garminConnected: false, now: now.add(const Duration(hours: 2)));
    expect(service.lastImport, isNot(last));
  });

  test('ausgeschaltet: kein Import', () async {
    final service = HealthImportService(
      source: FakeHealthSource()..samples[HealthQuantity.steps] = [sample(yesterday, 8000)],
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    );
    await service.importNow(garminConnected: false, now: now);
    expect(await MetricsRepository(db).all(), isEmpty);
    expect(service.lastResult, isNull);
  });

  test('ohne HealthKit-Entitlement: abschalten und erklären statt Fehler bei jedem Abruf', () async {
    final service = HealthImportService(
      source: FakeHealthSource()
        ..accessError = const HealthNotEntitled()
        ..samples[HealthQuantity.steps] = [sample(yesterday, 8000)],
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await service.importNow(garminConnected: false, now: now);
    expect(service.isEnabled, isFalse);
    expect(settings.boolValue(HealthImportService.enabledKey), isFalse);
    expect(service.lastResult, contains('SideStore'));
    expect(service.lastResult, contains('Health-Einstellungen'));
    expect(service.lastProblem, isNull);
    expect(service.lastImport, isNull);
    expect(await MetricsRepository(db).all(), isEmpty);
  });

  test('andere Fehler bei der Anfrage: bleibt an und meldet das Problem', () async {
    final service = HealthImportService(
      source: FakeHealthSource()..accessError = const HealthAccessDenied(),
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await service.importNow(garminConnected: false, now: now);
    expect(service.isEnabled, isTrue);
    expect(service.lastProblem, 'Keine Berechtigung: Zugriff auf die Gesundheitsdaten wurde nicht erlaubt.');
  });

  test('health 14: gesperrtes iPhone und fehlende Hintergrund-Erlaubnis bleiben still, andere Lesefehler nicht', () {
    HealthException error(HealthErrorCode code) => HealthException(HealthDataType.STEPS, 'Test', errorCode: code);
    expect(PluginHealthSource.isSilentGap(error(HealthErrorCode.deviceLocked)), isTrue);
    expect(PluginHealthSource.isSilentGap(error(HealthErrorCode.permissionDenied)), isTrue);
    expect(PluginHealthSource.isSilentGap(error(HealthErrorCode.rateLimitExceeded)), isFalse);
    expect(PluginHealthSource.isSilentGap(error(HealthErrorCode.unavailable)), isFalse);
    expect(PluginHealthSource.isSilentGap(error(HealthErrorCode.unknown)), isFalse);
  });

  test('Kennungen ohne UUID-Form werden stabil umgewandelt', () {
    expect(PluginHealthSource.uuidOf('8f14e45f-ceea-467a-9575-3c3c2d1a0b11'), '8f14e45f-ceea-467a-9575-3c3c2d1a0b11');
    final converted = PluginHealthSource.uuidOf('hc:12345');
    expect(converted, PluginHealthSource.uuidOf('hc:12345'));
    expect(HealthImport.activityID(converted), isNegative);
  });

  group('Typen und Rechte je Plattform', () {
    Future<Set<HealthDataType>> requested({required bool isIOS}) async {
      final health = FakeHealth();
      await PluginHealthSource(health: health, isIOS: isIOS).requestAccess();
      expect(health.requests.single.values, everyElement(HealthDataAccess.READ));
      return health.requests.single.keys.toSet();
    }

    test('Android fragt die Typen von Health Connect an', () async {
      expect(await requested(isIOS: false), _healthConnectPermissions.keys.toSet());
    });

    test('iOS fragt die bisherigen Typen und VO2max an', () async {
      expect(await requested(isIOS: true), {
        HealthDataType.STEPS,
        HealthDataType.ACTIVE_ENERGY_BURNED,
        HealthDataType.BASAL_ENERGY_BURNED,
        HealthDataType.RESTING_HEART_RATE,
        HealthDataType.HEART_RATE_VARIABILITY_SDNN,
        HealthDataType.RESPIRATORY_RATE,
        HealthDataType.BLOOD_OXYGEN,
        HealthDataType.HEART_RATE,
        HealthDataType.WEIGHT,
        HealthDataType.VO2_MAX,
        HealthDataType.DISTANCE_WALKING_RUNNING,
        HealthDataType.DISTANCE_CYCLING,
        HealthDataType.DISTANCE_SWIMMING,
        HealthDataType.SLEEP_IN_BED,
        HealthDataType.SLEEP_ASLEEP,
        HealthDataType.SLEEP_AWAKE,
        HealthDataType.SLEEP_LIGHT,
        HealthDataType.SLEEP_DEEP,
        HealthDataType.SLEEP_REM,
        HealthDataType.WORKOUT,
      });
    });

    test('Manifest und Store-Angaben nennen genau die angefragten Rechte', () async {
      final health = FakeHealth()..historyAvailable = true;
      await PluginHealthSource(health: health, isIOS: false).requestAccess();
      await HealthProbe(health: health, isIOS: false).run();
      final writer = HealthWorkoutWriter(health: health, isIOS: false);
      await writer.save(_strengthSession);
      await writer.saveRide(_track(TrackSport.run));
      final permissions = {
        ...health.requests.expand(_permissionsOf),
        if (health.historyRequests > 0) 'READ_HEALTH_DATA_HISTORY',
      };
      expect(_manifestPermissions(), permissions);
      final listed = RegExp(
        r'^\| `((?:READ|WRITE)_\w+)` \|',
        multiLine: true,
      ).allMatches(File('store/listing/angaben.md').readAsStringSync());
      expect(listed.map((match) => match[1]).toList()..sort(), permissions.toList()..sort());
    });

    test('Android: Fahrten und Läufe brauchen Schreibrechte für Training, Strecke und Kalorien', () async {
      for (final sport in [null, ...TrackSport.values]) {
        final health = FakeHealth();
        await HealthWorkoutWriter(health: health, isIOS: false).saveRide(_track(sport));
        expect(health.requests.map(_permissionsOf), [
          {'READ_EXERCISE', 'WRITE_EXERCISE', 'WRITE_DISTANCE', 'WRITE_TOTAL_CALORIES_BURNED'},
        ]);
        expect(health.writes, 1);
      }
    });

    test('iOS fragt vor dem Speichern einer Fahrt wie bisher nur das Training an', () async {
      final health = FakeHealth();
      await HealthWorkoutWriter(health: health, isIOS: true).saveRide(_track(null));
      expect(health.requests, [
        {HealthDataType.WORKOUT: HealthDataAccess.READ_WRITE},
      ]);
    });

    test('ältere Daten: nach einer Ablehnung auch nach dem Neustart nicht erneut anfragen', () async {
      for (var start = 0; start < 2; start++) {
        final health = FakeHealth()..historyAvailable = true;
        await PluginHealthSource(health: health, isIOS: false, settings: settings).requestAccess();
        expect(health.historyRequests, start == 0 ? 1 : 0);
      }
    });

    test('ältere Daten: einmal je Start anfragen, nur auf Android und nur wenn nötig', () async {
      final health = FakeHealth()..historyAvailable = true;
      final source = PluginHealthSource(health: health, isIOS: false);
      await source.requestAccess();
      await source.requestAccess();
      expect(health.historyRequests, 1);

      final granted = FakeHealth()
        ..historyAvailable = true
        ..historyAuthorized = true;
      await PluginHealthSource(health: granted, isIOS: false).requestAccess();
      final missing = FakeHealth();
      await PluginHealthSource(health: missing, isIOS: false).requestAccess();
      final apple = FakeHealth()..historyAvailable = true;
      await PluginHealthSource(health: apple, isIOS: true).requestAccess();
      expect([granted, missing, apple].map((health) => health.historyRequests), everyElement(0));
    });
  });

  test('Health Connect: Training mit Strecke, Kalorien und Verlauf, Tageswerte ohne doppelte Quellen', () async {
    NumericHealthValue number(num value) => NumericHealthValue(numericValue: value);
    final start = DateTime(2026, 11, 12, 18);
    final health = FakeHealth()
      ..points = [
        _connectPoint(
          HealthDataType.WORKOUT,
          start,
          WorkoutHealthValue(
            workoutActivityType: HealthWorkoutActivityType.BIKING,
            totalDistance: 15000,
            totalEnergyBurned: 420,
          ),
        ),
        _connectPoint(HealthDataType.DISTANCE_DELTA, start, number(15000)),
        _connectPoint(HealthDataType.DISTANCE_DELTA, start, number(14000), app: 'com.telefon'),
        _connectPoint(HealthDataType.STEPS, yesterday, number(6000)),
        _connectPoint(HealthDataType.STEPS, yesterday, number(5000), app: 'com.telefon'),
        _connectPoint(HealthDataType.HEART_RATE_VARIABILITY_RMSSD, yesterday, number(40)),
        _connectPoint(HealthDataType.HEART_RATE_VARIABILITY_RMSSD, yesterday, number(50)),
        _connectPoint(HealthDataType.BASAL_ENERGY_BURNED, yesterday, number(1700)),
        _connectPoint(HealthDataType.BASAL_ENERGY_BURNED, yesterday, number(1720)),
      ];
    final source = PluginHealthSource(health: health, isIOS: false);
    final service = HealthImportService(
      source: _AvailableSource(source),
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await service.importNow(garminConnected: false, now: now);

    final activity = (await ActivityRepository(db).all()).single;
    expect(activity.distanceMeters, 15000);
    expect(activity.calories, 420);
    final workout = (await source.workouts(from: start, to: now)).single;
    expect((await service.recordingInput(workout)).distance.single.value, 15000);
    final metrics = await MetricsRepository(db).day(const CalendarDay(2026, 11, 12));
    expect(metrics?.steps, 6000);
    expect(metrics?.hrvLastNightAverage, 45);
    expect(metrics?.restingKilocalories, 1710);
  });

  test('Health Connect: Schlafsitzung zählt nur ohne Phasen derselben Quelle', () async {
    HealthDataPoint point(HealthDataType type, DateTime start, DateTime end) =>
        _connectPoint(type, start, NumericHealthValue(numericValue: 0))..dateTo = end;
    final evening = DateTime(2026, 11, 12, 23);
    final morning = DateTime(2026, 11, 13, 7);
    final health = FakeHealth()..points = [point(HealthDataType.SLEEP_SESSION, evening, morning)];
    final source = PluginHealthSource(health: health, isIOS: false);
    Future<DailyMetrics?> night() async =>
        HealthImport.sleep(await source.sleep(from: yesterday, to: now))[const CalendarDay(2026, 11, 13)];

    expect((await night())?.sleepSeconds, 8 * 3600);
    final waking = DateTime(2026, 11, 13, 6);
    health.points.addAll([
      point(HealthDataType.SLEEP_LIGHT, evening, waking),
      point(HealthDataType.SLEEP_AWAKE, waking, morning),
    ]);
    expect((await night())?.sleepSeconds, 7 * 3600);
    expect((await night())?.awakeSleepSeconds, 3600);
  });

  test('Android: App-Wechsel mitten im Import lässt Gespeichertes und Merker stehen, Ablehnung nicht', () async {
    NumericHealthValue number(num value) => NumericHealthValue(numericValue: value);
    final health = FakeHealth()
      ..permitted = true
      ..points = [
        _connectPoint(HealthDataType.WEIGHT, yesterday, number(71.5)),
        _connectPoint(
          HealthDataType.WORKOUT,
          yesterday,
          WorkoutHealthValue(workoutActivityType: HealthWorkoutActivityType.RUNNING, totalDistance: 8000),
        ),
        _connectPoint(HealthDataType.HEART_RATE, yesterday, number(140)),
      ];
    final service = HealthImportService(
      source: _AvailableSource(PluginHealthSource(health: health, isIOS: false)),
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
      reportStore: ActivityReportStore(),
    )..isEnabled = true;
    await service.importNow(garminConnected: false, now: now);

    health.readErrors.addAll({
      HealthDataType.HEART_RATE: HealthErrorCode.permissionDenied,
      HealthDataType.WEIGHT: HealthErrorCode.permissionDenied,
    });
    final later = now.add(const Duration(hours: 2));
    await service.importNow(garminConnected: false, now: later);
    expect((await ActivityRepository(db).all()).single.averageHeartRate, 140);
    await settings.remove(HealthImportService.backfilledKey);
    await service.importNow(garminConnected: false, now: later);
    expect(service.weights.single.kilograms, 71.5);
    expect((await ActivityRepository(db).all()).single.averageHeartRate, 140);
    expect(service.lastImport, now);
    expect(settings.boolValue(HealthImportService.backfilledKey), isFalse);
    expect(settings.json(HealthImportService.failedRecordingsKey) ?? const <int>[], isEmpty);
    expect(service.lastProblem, isNull);

    health.permitted = false;
    await service.importNow(garminConnected: false, now: later);
    expect(service.lastImport, later);
    expect(settings.boolValue(HealthImportService.backfilledKey), isTrue);
  });

  test('iOS summiert die Ruhekalorien, VO2max ist das Tagesmittel, HRV fehlt mit Garmin', () async {
    final source = FakeHealthSource()
      ..samples[HealthQuantity.basalEnergy] = [sample(yesterday, 900), sample(yesterday, 800)]
      ..samples[HealthQuantity.vo2Max] = [sample(yesterday, 50), sample(yesterday, 52)]
      ..samples[HealthQuantity.hrv] = [sample(yesterday, 45)];
    final service = HealthImportService(
      source: source,
      settings: settings,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
    )..isEnabled = true;
    await service.importNow(garminConnected: true, now: now);
    final metrics = await MetricsRepository(db).day(const CalendarDay(2026, 11, 12));
    expect(metrics?.restingKilocalories, 1700);
    expect(metrics?.vo2Max, 51);
    expect(metrics?.hrvLastNightAverage, isNull);
    expect(PluginHealthSource(health: FakeHealth(), isIOS: true).reportsBasalEnergyAsDailyRate, isFalse);
  });

  group('Einmaliges Nachlesen nach dem Update', () {
    final oldStart = DateTime(2026, 10, 20, 18);
    final oldDay = CalendarDay.fromDate(oldStart);
    const recentDay = CalendarDay(2026, 11, 12);
    final oldID = newUuid();
    final recentID = newUuid();
    late FakeHealthSource source;
    late HealthImportService service;
    late SourceStore store;

    HealthWorkout workout(String uuid, DateTime start, {double? distance, double? heartRate}) => HealthWorkout(
      uuid: uuid,
      typeKey: 'running',
      start: start,
      end: start.add(const Duration(minutes: 40)),
      distanceMeters: distance,
      averageHeartRate: heartRate,
      sourceName: 'Uhr',
      sourceBundle: 'com.uhr',
    );

    Future<List<GarminActivity>> activities() => ActivityRepository(db).all(includeParallel: true);

    setUp(() async {
      source = FakeHealthSource()
        ..workoutList = [
          workout(oldID, oldStart, heartRate: 140),
          workout(recentID, DateTime(2026, 11, 12, 18), heartRate: 150),
        ];
      store = SourceStore(db, settings);
      service = HealthImportService(
        source: source,
        settings: settings,
        metrics: MetricsRepository(db),
        activities: ActivityRepository(db),
        sources: store,
        reportStore: ActivityReportStore(),
      )..isEnabled = true;
      await service.importNow(garminConnected: false, now: now);
      await settings.remove(HealthImportService.backfilledKey);
      source
        ..workoutList = [
          workout(oldID, oldStart, distance: 8000),
          workout(recentID, DateTime(2026, 11, 12, 18), distance: 9000),
        ]
        ..samples[HealthQuantity.vo2Max] = [sample(oldStart, 50)]
        ..samples[HealthQuantity.hrv] = [sample(oldStart, 45)];
    });

    test('ergänzt ältere Tage und Trainings, ohne sie zu verdoppeln, und nur einmal', () async {
      await service.importNow(garminConnected: false, now: now);
      final metrics = await MetricsRepository(db).day(oldDay);
      expect(metrics?.vo2Max, 50);
      expect(metrics?.hrvLastNightAverage, 45);
      final stored = await activities();
      expect(stored.map((activity) => activity.distanceMeters), [8000, 9000]);
      expect(stored.map((activity) => activity.averageHeartRate), [140, 150]);
      expect(service.lastResult, contains('0 neue Aktivitäten'));

      source.samples[HealthQuantity.vo2Max] = [sample(oldStart, 60)];
      await service.importNow(garminConnected: false, now: now);
      expect((await MetricsRepository(db).day(oldDay))?.vo2Max, 50);
    });

    test('nicht mehr lesbare ältere Trainings bleiben erhalten', () async {
      source.workoutList = [source.workoutList.last];
      await service.importNow(garminConnected: false, now: now);
      expect(await activities(), hasLength(2));
      expect((await activities()).last.day, recentDay);
    });

    test('Trainings ohne Verlauf werden einmal erneut versucht', () async {
      final id = HealthImport.activityID(recentID);
      expect(settings.json(HealthImportService.failedRecordingsKey), contains(id));
      source.samples[HealthQuantity.distanceWalkingRunning] = [sample(DateTime(2026, 11, 12, 18, 5), 9000)];
      await service.importNow(garminConnected: false, now: now);
      expect(settings.json(HealthImportService.failedRecordingsKey), isNot(contains(id)));
      expect(service.lastResult, contains('1 mit Verlauf'));
    });

    test('nach drei Versuchen mit Lesefehlern gilt das Nachlesen als erledigt, Unterbrechungen zählen nicht', () async {
      source.locked = true;
      for (var attempt = 0; attempt < 3; attempt++) {
        await service.importNow(garminConnected: false, now: now);
      }
      source
        ..locked = false
        ..failing.add(HealthQuantity.vo2Max);
      for (var attempt = 1; attempt <= 3; attempt++) {
        expect(settings.boolValue(HealthImportService.backfilledKey), isFalse);
        await service.importNow(garminConnected: false, now: now);
      }
      expect(settings.boolValue(HealthImportService.backfilledKey), isTrue);
      source.failing.clear();
      await service.importNow(garminConnected: false, now: now);
      expect((await MetricsRepository(db).day(oldDay))?.vo2Max, isNull);
    });

    test('nach einem Lesefehler holt der nächste Abruf den vollen Zeitraum nach', () async {
      source.failing.add(HealthQuantity.vo2Max);
      await service.importNow(garminConnected: false, now: now);
      expect((await MetricsRepository(db).day(oldDay))?.vo2Max, isNull);
      source.failing.clear();
      await service.importNow(garminConnected: false, now: now);
      expect((await MetricsRepository(db).day(oldDay))?.vo2Max, 50);
    });
  });

  test('fehlende Schreibrechte: Android nennt Training, Strecke und Kalorien', () {
    expect(
      WorkoutWriterError.notAuthorizedMessage(isAndroid: true),
      startsWith('Keine Schreibberechtigung für Training, Strecke und Kalorien. In Health Connect'),
    );
    expect(
      WorkoutWriterError.notAuthorizedMessage(isAndroid: false),
      startsWith('Keine Schreibberechtigung für Trainings.'),
    );
  });

  test('Hinweis zur HRV passt zur Plattform', () {
    expect(healthImportFooter(isAndroid: false), contains('SDNN statt RMSSD'));
    expect(healthImportFooter(isAndroid: true), isNot(contains('SDNN')));
    expect(healthImportFooter(isAndroid: true), contains('HRV'));
  });

  test('iOS-Text zum Schreiben nennt alle gespeicherten Trainings', () {
    final german = File('ios/Runner/Info.plist').readAsStringSync();
    for (final word in ['Krafttrainings', 'Läufe', 'Spaziergänge', 'Fahrten', 'Strecke', 'Energie', 'Puls']) {
      expect(RegExp('speichert deine [^<]*$word').hasMatch(german), isTrue, reason: word);
    }
    final english = File('ios/Runner/en.lproj/InfoPlist.strings').readAsStringSync();
    for (final word in ['strength workouts', 'runs', 'walks', 'rides', 'distance', 'energy', 'heart rate']) {
      expect(RegExp('saves your [^"]*$word').hasMatch(english), isTrue, reason: word);
    }
  });
}
