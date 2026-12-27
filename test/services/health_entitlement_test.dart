// Fehlendes HealthKit-Entitlement (SideStore mit kostenloser Apple-ID) gegen eine Nachbildung des Pakets `health`.
import 'package:aironludi/services/health/health_source.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';

final class FakeHealth implements Health {
  bool authorizationResult = true;
  bool? permitted = false;
  Object? statusError;
  Object? writeError;
  int statusCalls = 0;
  int writes = 0;
  final List<Map<HealthDataType, HealthDataAccess>> requests = [];
  bool historyAvailable = false;
  bool historyAuthorized = false;
  int historyRequests = 0;
  List<HealthDataPoint> points = [];
  final Map<HealthDataType, HealthErrorCode> readErrors = {};

  @override
  Future<void> configure() async {}

  @override
  bool isDataTypeAvailable(HealthDataType dataType) => true;

  @override
  Future<bool> isHealthConnectAvailable() async => true;

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types, {List<HealthDataAccess>? permissions}) async {
    requests.add({
      for (final (index, type) in types.indexed) type: permissions == null ? HealthDataAccess.READ : permissions[index],
    });
    return authorizationResult;
  }

  @override
  Future<bool> isHealthDataHistoryAvailable() async => historyAvailable;

  @override
  Future<bool> isHealthDataHistoryAuthorized() async => historyAuthorized;

  @override
  Future<bool> requestHealthDataHistoryAuthorization() async {
    historyRequests++;
    return false;
  }

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
    int? limit,
  }) async {
    for (final type in types) {
      if (readErrors[type] case final code?) throw HealthException(type, 'Test', errorCode: code);
    }
    return [
      for (final point in points)
        if (types.contains(point.type)) point,
    ];
  }

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types, {List<HealthDataAccess>? permissions}) async => permitted;

  @override
  Future<HealthAuthorizationRequestStatus?> getRequestStatusForAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    statusCalls++;
    if (statusError case final error?) throw error;
    return HealthAuthorizationRequestStatus.unnecessary;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #writeHealthData) return Future<bool>.value(true);
    if (invocation.memberName == #writeWorkoutData) {
      writes++;
      if (writeError case final error?) return Future<bool>.error(error);
      return Future<bool>.value(true);
    }
    return super.noSuchMethod(invocation);
  }
}

/// So meldet HealthKit eine Signatur ohne `com.apple.developer.healthkit` (Code 4).
final missingEntitlement = PlatformException(
  code: 'PERMISSION_ERROR',
  message: 'Missing com.apple.developer.healthkit entitlement.',
);

void main() {
  final start = DateTime(2026, 12, 10, 18);
  final session = GymSession(
    workoutKey: null,
    title: 'Push',
    start: start,
    end: start.add(const Duration(hours: 1)),
    exercises: const [],
  );

  group('Lesen (PluginHealthSource.requestAccess)', () {
    test('iOS ohne Entitlement: HealthNotEntitled mit Erklärung', () async {
      final health = FakeHealth()
        ..authorizationResult = false
        ..statusError = missingEntitlement;
      final source = PluginHealthSource(health: health, isIOS: true);
      await expectLater(source.requestAccess(), throwsA(isA<HealthNotEntitled>()));
      expect('${const HealthNotEntitled()}', contains('SideStore'));
    });

    test('iOS mit anderem Grund für false: still wie bisher', () async {
      final health = FakeHealth()..authorizationResult = false;
      await PluginHealthSource(health: health, isIOS: true).requestAccess();
      expect(health.statusCalls, 1);

      health.statusError = PlatformException(code: 'PERMISSION_ERROR', message: 'Authorization request in background');
      await PluginHealthSource(health: health, isIOS: true).requestAccess();
    });

    test('Anfrage angenommen: keine Statusabfrage', () async {
      final health = FakeHealth();
      await PluginHealthSource(health: health, isIOS: true).requestAccess();
      expect(health.statusCalls, 0);
    });

    test('Android lehnt erkennbar ab', () async {
      final health = FakeHealth()..authorizationResult = false;
      await expectLater(
        PluginHealthSource(health: health, isIOS: false).requestAccess(),
        throwsA(isA<HealthAccessDenied>()),
      );
      expect(health.statusCalls, 0);
    });
  });

  group('Schreiben (HealthWorkoutWriter.save)', () {
    test('iOS ohne Entitlement: eigene Meldung, kein Schreibversuch', () async {
      final health = FakeHealth()
        ..authorizationResult = false
        ..statusError = missingEntitlement;
      await expectLater(
        HealthWorkoutWriter(health: health, isIOS: true).save(session),
        throwsA(WorkoutWriterError.notEntitled),
      );
      expect(health.writes, 0);
      expect(WorkoutWriterError.notEntitled.message, contains('SideStore'));
    });

    test('Fehler beim Schreiben, der das Entitlement nennt, wird ebenso erklärt', () async {
      final health = FakeHealth()
        ..permitted = true
        ..writeError = missingEntitlement;
      await expectLater(
        HealthWorkoutWriter(health: health, isIOS: true).save(session),
        throwsA(WorkoutWriterError.notEntitled),
      );
    });

    test('mit Berechtigung: gespeichert', () async {
      final health = FakeHealth()..permitted = true;
      await HealthWorkoutWriter(health: health, isIOS: true).save(session);
      expect(health.writes, 1);
      expect(health.statusCalls, 0);
    });
  });

  test('Hinweis auf die Health-Freigabe nennt den Weg aus iOS 18', () {
    expect(
      HealthAccessDiagnosis.denied.detail,
      contains('Einstellungen des Geräts › Apps › Health › Datenzugriff & Geräte › AIronLudi'),
    );
    expect(HealthAccessDiagnosis.missingEntitlement.detail, contains('Datenzugriff & Geräte'));
  });
}
