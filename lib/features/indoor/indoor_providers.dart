import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/user_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/fuel/fuel_diary_writer.dart';
import '../../services/providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../services/trainer/ride_export.dart';
import '../../services/trainer/ride_history.dart';
import '../../services/trainer/ride_log.dart';
import '../../services/trainer/ride_restore.dart';
import '../../services/widgets/widget_providers.dart';
import '../endurance/endurance_controller.dart';
import 'indoor_ride_controller.dart';
import 'ride_live_activity.dart';
import 'squad_controller.dart';

/// FTP, mit der AIronQuads rechnet: die nur für diese Fahrt gewählte ([rideFtpProvider]), sonst die aus dem Profil.
final indoorFtpProvider = Provider<int?>((ref) => ref.watch(rideFtpProvider) ?? ref.watch(profileFtpProvider));

/// Andere FTP nur für die nächste Fahrt (Wunsch vom 23.12.2026); `null` = wie im Profil. Nur im Speicher; endet mit der
/// Fahrt bzw. mit dem Verlassen von AIronQuads.
final rideFtpProvider = NotifierProvider<RideFtp, int?>(RideFtp.new);

class RideFtp extends Notifier<int?> {
  static const min = 50;
  static const max = 500;

  @override
  int? build() => null;

  void set(int? watts) => state = watts?.clamp(min, max);

  /// Zurück zum Profil, sobald der Bildschirm abgebaut ist.
  void clearLater() => unawaited(
    Future.microtask(() {
      if (ref.mounted) state = null;
    }),
  );
}

/// FTP aus dem Profil: im Saisonplan der Testwert, sonst die Schwelle des Ausdauerplans, ohne Plan der letzte eigene
/// FTP-Test; `null` = unbekannt.
final profileFtpProvider = Provider<int?>((ref) {
  final settings = ref.watch(coachSettingsProvider);
  if (settings.profile.mode == ProfileMode.season) return settings.season.ftpWatts;
  final planned = ref.watch(
    enduranceControllerProvider.select((controller) => controller.plan?.request.thresholds.ftpWatts),
  );
  return planned ?? TestHistory.latest(TestKind.ftp, settings.tests)?.value.round();
});

/// Körpergewicht für Physik und Trainer: letzte eigene Wägung, sonst 75 kg.
final indoorSetupProvider = Provider<RideSetup>((ref) {
  final weights = ref.watch(coachSettingsProvider.select((settings) => settings.weights));
  final latest = weights.isEmpty ? null : weights.reduce((a, b) => a.day >= b.day ? a : b);
  final bike = BikeType.parse(ref.watch(settingsStoreProvider).string(SettingsKeys.trainerBike));
  return RideSetup.forBike(bike, riderKg: latest?.kilograms ?? 75);
});

/// Radtyp auch am Trainer spüren (Entscheidung vom 22.12.2026, Standard an): Luft- und Rollwiderstand und Gewicht des
/// gewählten Rads gehen an den Trainer. Aus: feste Werte, der Radtyp ändert nur das Tempo.
final bikeFeelProvider = NotifierProvider<BikeFeel, bool>(BikeFeel.new);

class BikeFeel extends Notifier<bool> {
  @override
  bool build() {
    final store = ref.watch(settingsStoreProvider);
    return !store.contains(SettingsKeys.trainerBikeFeel) || store.boolValue(SettingsKeys.trainerBikeFeel);
  }

  void set(bool on) {
    state = on;
    final store = ref.read(settingsStoreProvider);
    unawaited(on ? store.remove(SettingsKeys.trainerBikeFeel) : store.setBool(SettingsKeys.trainerBikeFeel, false));
  }
}

/// Rad-Einheiten aus dem Plan für AIronQuads.
final indoorPlanOptionsProvider = Provider<List<IndoorPlanOption>>((ref) {
  final settings = ref.watch(coachSettingsProvider);
  final endurance = ref.watch(enduranceControllerProvider);
  final ftp = ref.watch(indoorFtpProvider) ?? 200;
  return IndoorPlan.options(
    seasonMode: settings.profile.mode == ProfileMode.season,
    today: endurance.today,
    ftp: ftp,
    plan: endurance.plan,
    schedule: ref.watch(seasonScheduleProvider),
    season: settings.season,
    decisions: settings.competitionDecisions,
  );
});

/// Neue FTP übernehmen: im Saisonplan als Testwert (mit Verlauf), sonst mit Datum bei den eigenen Tests und,
/// falls es einen Ausdauerplan gibt, als dessen Schwelle.
final indoorSaveFtpProvider = Provider<Future<void> Function(int ftp)>((ref) {
  return (ftp) async {
    final settings = ref.read(coachSettingsProvider);
    if (settings.profile.mode == ProfileMode.season) {
      settings.record(TestKind.ftp, ftp.toDouble());
      return;
    }
    // Ohne die Saisonwerte anzufassen; das Datum steuert auch die Erinnerung an den nächsten Test.
    final test = TestRecord(kind: TestKind.ftp, value: ftp.toDouble(), day: CalendarDay.today());
    settings.tests = TestHistory.adding(test, settings.tests);
    final endurance = ref.read(enduranceControllerProvider);
    final thresholds = endurance.plan?.request.thresholds;
    if (thresholds == null) return;
    await endurance.updateThresholds(
      AthleteThresholds(
        runThresholdPace: thresholds.runThresholdPace,
        ftpWatts: ftp,
        swimCss: thresholds.swimCss,
        runThresholdHeartRate: thresholds.runThresholdHeartRate,
        bikeThresholdHeartRate: thresholds.bikeThresholdHeartRate,
      ),
    );
  };
});

/// Eigene Workouts des Benutzers (`coach.trainerWorkouts`, Teil der Sicherung).
final customWorkoutsProvider = NotifierProvider<CustomWorkoutsController, List<CustomWorkout>>(
  CustomWorkoutsController.new,
);

class CustomWorkoutsController extends Notifier<List<CustomWorkout>> {
  @override
  List<CustomWorkout> build() =>
      CustomWorkout.listFromJson(ref.watch(settingsStoreProvider).json(SettingsKeys.trainerWorkouts));

  /// Neues Workout anhängen bzw. ein vorhandenes (gleiche Kennung) ersetzen.
  Future<void> save(CustomWorkout workout) async {
    final index = state.indexWhere((item) => item.id == workout.id);
    state = [for (final item in state) item.id == workout.id ? workout : item, if (index < 0) workout];
    await _store();
  }

  Future<void> delete(String id) async {
    state = [
      for (final workout in state)
        if (workout.id != id) workout,
    ];
    await _store();
  }

  Future<void> _store() =>
      ref.read(settingsStoreProvider).setJson(SettingsKeys.trainerWorkouts, CustomWorkout.listToJson(state));
}

/// Workout zum Fahren: Watt aus der FTP (ohne FTP 200 W), Pulszonen mit der maximalen Herzfrequenz.
final customTrainerWorkoutProvider = Provider<TrainerWorkout Function(CustomWorkout workout)>((ref) {
  final ftp = ref.watch(indoorFtpProvider) ?? 200;
  final maxHeartRate = ref.watch(maxHeartRateProvider).value?.value;
  return (workout) => workout.toTrainer(ftp: ftp, maxHeartRate: maxHeartRate);
});

/// Gespeicherte Strecken in AIronQuads; nach Import oder Löschen neu laden (`ref.invalidate`).
final indoorRoutesProvider = FutureProvider.autoDispose<List<SavedIndoorRoute>>(
  (ref) => ref.watch(indoorRouteStoreProvider).list(),
);

/// Geschätzte Fahrzeit („≈ 1:25 h“) aus Länge und Höhenmetern bei 75 % der FTP (ohne FTP 200 W).
final routeTimeProvider = Provider<String Function(double length, double gain)>((ref) {
  final ftp = ref.watch(indoorFtpProvider) ?? 200;
  final setup = ref.watch(indoorSetupProvider);
  return (length, gain) =>
      RouteEstimate.label(RouteEstimate.ofFacts(length: length, gain: gain, ftp: ftp, setup: setup));
});

/// Angefangene Strecken, die neueste zuerst.
final routeProgressProvider = NotifierProvider<RouteProgressController, List<RouteProgress>>(
  RouteProgressController.new,
);

class RouteProgressController extends Notifier<List<RouteProgress>> {
  @override
  List<RouteProgress> build() =>
      RouteProgress.listFromJson(ref.watch(settingsStoreProvider).json(SettingsKeys.trainerProgress));

  void update(RouteProgress progress) => _set(RouteProgress.updated(state, progress));

  void remove(String id) => _set([
    for (final entry in state)
      if (entry.id != id) entry,
  ]);

  void _set(List<RouteProgress> entries) {
    state = entries;
    unawaited(
      ref.read(settingsStoreProvider).setJson(SettingsKeys.trainerProgress, [
        for (final entry in entries) entry.toJson(),
      ]),
    );
  }
}

/// Rennen, dessen Seite zuletzt geöffnet wurde: Die nächste geladene Datei bekommt seinen Namen, auch wenn sie von
/// außen kommt („Öffnen in“, „Teilen › AIronLudi“). Nur im Speicher und je Benutzer.
final pendingRaceCourseProvider = NotifierProvider<PendingRaceCourse, RaceCourse?>(PendingRaceCourse.new);

class PendingRaceCourse extends Notifier<RaceCourse?> {
  @override
  RaceCourse? build() => null;

  void set(RaceCourse? course) => state = course;
}

/// Fahrt auf dem Sperrbildschirm (je Benutzer); „Mahlzeiten heute“ tritt so lange zurück.
final Provider<RideLiveActivity> rideLiveActivityProvider = Provider<RideLiveActivity>((ref) {
  final store = ref.watch(settingsStoreProvider);
  final live = RideLiveActivity(
    host: ref.watch(liveActivityHostProvider),
    enabled: () =>
        !store.contains(SettingsKeys.trainerLiveActivity) || store.boolValue(SettingsKeys.trainerLiveActivity),
    maxHeartRate: () => ref.read(maxHeartRateProvider).value?.value,
    onShownChanged: () => unawaited(ref.read(widgetPublisherProvider).publish()),
  );
  ref.onDispose(live.detach);
  return live;
});

/// Laufende Fahrt; endet mit der Seite.
final indoorRideProvider = ChangeNotifierProvider.autoDispose<IndoorRideController>((ref) {
  final store = ref.watch(settingsStoreProvider);
  final live = ref.watch(rideLiveActivityProvider);
  final heartRate = ref.watch(heartRateMonitorProvider.notifier);
  final stored = store.json(SettingsKeys.trainerShifting);
  final devices = ref.watch(trainerDevicesProvider.notifier);
  final voice = ref.watch(rideVoiceProvider);
  // Wer die Seite der Fahrt verlässt, will keine Ansage mehr hören.
  ref.onDispose(voice.stop);
  ref.listen(
    bikeFeelProvider,
    (_, on) => devices.bike = on ? ref.read(indoorSetupProvider) : null,
    fireImmediately: true,
  );
  final ride = IndoorRideController(
    devices: devices,
    heartRateMonitor: () => heartRate.beatsPerMinute,
    setup: ref.read(indoorSetupProvider),
    onBikeChanged: (bike) {
      unawaited(store.setString(SettingsKeys.trainerBike, bike.name));
      ref.invalidate(indoorSetupProvider);
      if (ref.read(bikeFeelProvider)) devices.bike = RideSetup.forBike(bike);
    },
    ftp: ref.read(indoorFtpProvider),
    currentFtp: () => ref.read(indoorFtpProvider),
    profileFtp: () => ref.read(profileFtpProvider),
    onProgress: (progress) => ref.read(routeProgressProvider.notifier).update(progress),
    log: ref.watch(rideLogProvider),
    onFinished: (recording) => unawaited(ref.read(rideHistoryProvider).finished(recording)),
    onFuelRequest: (index) => unawaited(_takeFuel(ref, index)),
    shifting: ShiftingMode.values.where((mode) => mode.name == stored).firstOrNull,
    onShiftingChanged: (mode) => mode == null
        ? store.remove(SettingsKeys.trainerShifting)
        : store.setJson(SettingsKeys.trainerShifting, mode.name),
    gradeFeel: store.intValue(SettingsKeys.trainerGradeFeel) ?? GradeFeel.standard,
    onGradeFeelChanged: (percent) => store.setInt(SettingsKeys.trainerGradeFeel, percent),
    gearHardness: store.intValue(SettingsKeys.trainerGearHardness) ?? GearHardness.standard,
    onGearHardnessChanged: (percent) => percent == GearHardness.standard
        ? store.remove(SettingsKeys.trainerGearHardness)
        : store.setInt(SettingsKeys.trainerGearHardness, percent),
    // Ohne Wahl der Vorschlag für den gekoppelten Trainer; 0 = ausdrücklich keine Grenze.
    maxGrade: switch (store.intValue(SettingsKeys.trainerMaxGrade)) {
      null => TrainerGradeLimit.suggested(devices.pairedTrainer?.name),
      0 => null,
      final percent => percent,
    },
    onMaxGradeChanged: (percent) => store.setInt(SettingsKeys.trainerMaxGrade, percent ?? 0),
    records: () => RideRecords.fromJson(store.json(SettingsKeys.trainerRecords)),
    onRecords: (records) => store.setJson(SettingsKeys.trainerRecords, records.toJson()),
    autoPause: !store.contains(SettingsKeys.trainerAutoPause) || store.boolValue(SettingsKeys.trainerAutoPause),
    onAutoPauseChanged: (on) => store.setBool(SettingsKeys.trainerAutoPause, on),
    cues:
        RideCueMode.values.where((mode) => mode.name == store.string(SettingsKeys.trainerCues)).firstOrNull ??
        RideCueMode.voice,
    onCuesChanged: (mode) => mode == RideCueMode.voice
        ? store.remove(SettingsKeys.trainerCues)
        : store.setString(SettingsKeys.trainerCues, mode.name),
    onCue: voice.play,
  );
  live.attach(ride);
  // Vor dem Aufräumen der Fahrt: Sperrbildschirm beenden.
  ref.onDispose(live.detach);
  return ride;
});

/// Einnahme vom Sperrbildschirm oder Controller abhaken, wenn die Karte der Verpflegung nicht zu sehen ist.
Future<void> _takeFuel(Ref ref, int index) async {
  final ride = ref.read(indoorRideProvider);
  final plan = ride.fuel;
  if (plan == null || ride.fuelStates[index] == RideFuelState.taken) return;
  ride.markFuel(index, RideFuelState.taken);
  try {
    await logFuelIntake(
      ref.read(mealRepositoryProvider),
      plan.intra[index],
      planID: ride.fuelPlanID ?? 'squads',
      title: ride.route?.title ?? AppTerms.indoor,
      at: DateTime.now(),
    );
  } on Object {
    // Nicht im Tagebuch: wieder offen, damit die Karte sie erneut zeigt.
    if (ref.mounted) ride.markFuel(index, RideFuelState.open);
  }
}

/// Zwischenstand der laufenden Fahrt (je Benutzer).
final rideLogProvider = Provider<RideLog>((ref) => RideLog(ref.watch(userDirectoryProvider)));

/// Fertige Fahrten in den Verlauf; lebt über den Bildschirm hinaus.
final rideHistoryProvider = ChangeNotifierProvider<RideHistory>(
  (ref) => RideHistory(export: () => ref.read(rideExportProvider), log: ref.watch(rideLogProvider)),
);

/// Fertige Fahrt speichern und übertragen.
final rideExportProvider = Provider<RideExport>((ref) {
  final transfer = ref.watch(seasonTransferProvider);
  return RideExport(
    activities: ref.watch(activityRepositoryProvider),
    reports: ref.watch(garminSyncServiceProvider).reportStore,
    garmin: ref.watch(garminConnectProvider),
    health: ref.watch(rideWriterProvider),
    intervals: transfer.intervals,
    intervalsAthlete: ref.watch(coachSettingsProvider).seasonPlan.intervalsAthlete,
    thresholds: () =>
        EnduranceController.thresholdsFor(ref.read(enduranceControllerProvider).plan, ref.read(coachSettingsProvider)),
  );
});

final rideRestoreProvider = Provider<RideRestore>(
  (ref) => RideRestore(export: ref.watch(rideExportProvider), settings: ref.watch(settingsStoreProvider)),
);

/// Fahrten, die im Verlauf fehlen und sich zurückholen lassen.
final lostRidesProvider = FutureProvider.autoDispose<List<LostRide>>((ref) => ref.watch(rideRestoreProvider).find());

/// Squad mit Freunden (je Benutzer); lebt über den Bildschirm hinaus, damit Wartebereich und Fahrt nicht abreißen.
final squadProvider = ChangeNotifierProvider<SquadController>(
  (ref) => SquadController(
    service: ref.watch(squadServiceProvider),
    settings: ref.watch(settingsStoreProvider),
    notifications: ref.watch(notificationCenterProvider),
    remindsOfEvents: () => ref.read(coachSettingsProvider).reminders.squadEvent,
  ),
);
