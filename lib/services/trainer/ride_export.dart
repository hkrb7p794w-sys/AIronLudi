import 'package:coach_core/coach_core.dart';

import '../../data/repositories/metrics_repository.dart';
import '../../ui/error_text.dart';
import '../endurance/intervals_client.dart';
import '../garmin/activity_stores.dart';
import '../garmin/garmin_connect_session.dart';
import '../health/health_writer.dart';
import '../http/http_transport.dart';

/// Fertige Fahrt in AIronQuads (Entscheidung vom 13.12.2026): in den Verlauf, nach Garmin Connect, in Apple Health bzw.
/// Health Connect und zu intervals.icu. Die Übertragungen geben eine Meldung für die Anzeige zurück.
final class RideExport {
  RideExport({
    required this.activities,
    required this.reports,
    required this.garmin,
    required this.health,
    required this.intervals,
    required this.intervalsAthlete,
    this.thresholds,
  });

  final ActivityRepository activities;
  final ActivityReportStore reports;
  final GarminConnectSession garmin;
  final RideSaving health;
  final IntervalsClient intervals;
  final String intervalsAthlete;

  /// Schwellen für die Belastung einer Aufzeichnung ohne Leistungsmesser (Pace oder Puls, sonst nach Dauer).
  final AthleteThresholds Function()? thresholds;

  bool get garminConnected => garmin.isLoggedIn;
  bool get intervalsConnected => intervals.isConfigured;

  /// Speichert die Fahrt im Verlauf; die FIT-Datei und der Bericht daraus liegen bei den Berichten der Aktivitäten,
  /// damit die Detailseite Verlauf, Runden und Abschnitte zeigt.
  Future<GarminActivity> saveToHistory(RideRecording ride) async {
    final activity = _withLoad(ride.activity());
    final fit = ride.fit();
    reports.cacheFile(fit, id: activity.id);
    reports.store(ActivityReportBuilder.build(activity, FitDecoder.decode(fit)), today: CalendarDay.today());
    await activities.upsert(activity);
    return activity;
  }

  GarminActivity _withLoad(GarminActivity activity) {
    if (activity.trainingLoad == null && ActivityMerge.isOwnTrack(activity)) {
      activity.trainingLoad = TrainingLoad.actual(activity, thresholds?.call() ?? const AthleteThresholds());
    }
    return activity;
  }

  Future<void> remove(GarminActivity activity) async {
    await activities.delete([activity.id]);
    reports.removeFile(activity.id);
  }

  /// Fahrt aus ihrer FIT-Datei wieder in den Verlauf stellen, mit ihrer bisherigen Kennung [id].
  Future<GarminActivity> restore(RideRecording ride, {required int id}) async {
    final activity = _withLoad(ride.activity(id: id));
    final fit = reports.cachedFile(id) ?? ride.fit();
    reports.store(ActivityReportBuilder.build(activity, FitDecoder.decode(fit)), today: CalendarDay.today());
    await activities.upsert(activity);
    return activity;
  }

  Future<String> uploadToGarmin(RideRecording ride) async {
    try {
      final created = await garmin.upload(fit: ride.fit(), fileName: ride.fileName);
      return created ? tr('Nach Garmin Connect übertragen.') : tr('War in Garmin Connect schon vorhanden.');
    } on GarminConnectError catch (error) {
      return tr('Garmin: {0}', [error.message]);
    } on Object catch (error) {
      return tr('Garmin: {0}', [userErrorText(error, tr('Nicht übertragen. Bitte versuche es noch einmal.'))]);
    }
  }

  Future<String> saveToHealth(RideRecording ride, {required String storeName}) async {
    if (!await health.isAvailable) return tr('{0} ist auf diesem Gerät nicht verfügbar.', [storeName]);
    try {
      await health.saveRide(ride);
      return tr('In {0} eingetragen.', [storeName]);
    } on Object catch (error) {
      return '$storeName: ${userErrorText(error, tr('Nicht eingetragen. Erlaube den Zugriff in den Einstellungen des Geräts.'))}';
    }
  }

  Future<String> uploadToIntervals(RideRecording ride) async {
    try {
      final created = await intervals.uploadActivity(
        athlete: intervalsAthlete,
        file: ride.fit(),
        fileName: ride.fileName,
        name: ride.title,
      );
      return created ? tr('Zu intervals.icu hochgeladen.') : tr('War bei intervals.icu schon vorhanden.');
    } on IntervalsError catch (error) {
      return tr('intervals.icu: {0}', [error.message]);
    } on HttpTransportException catch (error) {
      return tr('intervals.icu: {0}', [error.message]);
    } on Object catch (error) {
      return tr('intervals.icu: {0}', [userErrorText(error, tr('Nicht übertragen. Bitte versuche es noch einmal.'))]);
    }
  }
}
