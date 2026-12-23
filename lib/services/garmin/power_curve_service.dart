import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import 'activity_stores.dart';
import 'garmin_sync_service.dart';

/// Stand der Leistungskurve: Berichte der Fahrten und wie viele noch auszuwerten sind.
typedef PowerCurveState = ({List<ActivityReport> reports, int pending});

/// Füllt die Bestwerte je Dauer in den Aktivitätsberichten nach: aus schon geladenen Dateien der Uhr sofort, fehlende auf
/// Wunsch von Garmin (mit Pause und begrenzt je Durchgang, Garmin drosselt sonst).
final class PowerCurveService {
  PowerCurveService({
    required this.reports,
    required this.download,
    required this.isConnected,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future<void>.delayed;

  final ActivityReportStore reports;

  /// Datei der Uhr laden (nur mit Garmin-Konto, [isConnected]).
  final Future<Uint8List> Function(int id) download;
  final bool Function() isConnected;
  final Future<void> Function(Duration) _sleep;

  static const maxDownloads = 15;
  static const downloadPause = Duration(milliseconds: 1500);

  /// Schon geladene Dateien auswerten. `pending`: Fahrten, deren Datei erst geladen werden muss.
  Future<PowerCurveState> refresh(List<GarminActivity> activities, {required CalendarDay today}) =>
      _run(activities, today: today, downloads: 0);

  /// Zusätzlich fehlende Dateien laden, höchstens [maxDownloads]. Wirft, wenn schon der erste Abruf scheitert.
  Future<PowerCurveState> loadMissing(
    List<GarminActivity> activities, {
    required CalendarDay today,
    void Function(int done)? onProgress,
  }) => _run(activities, today: today, downloads: maxDownloads, onProgress: onProgress);

  Future<PowerCurveState> _run(
    List<GarminActivity> activities, {
    required CalendarDay today,
    required int downloads,
    void Function(int done)? onProgress,
  }) async {
    final since = today.adding(-ActivityReportStore.keepDays);
    final pending = PowerCurve.pending(activities, reports: reports.load(), since: since);
    final built = <int, ActivityReport>{};
    var waiting = 0;
    var loaded = 0;
    try {
      for (final activity in pending) {
        var data = reports.cachedFile(activity.id);
        if (data == null) {
          // Nur Aktivitäten aus Garmin (positive Kennung) haben eine Datei zum Laden.
          if (!isConnected() || activity.id < 0) continue;
          if (loaded >= downloads) {
            waiting += 1;
            continue;
          }
          if (loaded > 0) await _sleep(downloadPause);
          try {
            data = await download(activity.id);
          } on Object {
            if (loaded == 0) rethrow;
            waiting += 1;
            downloads = loaded;
            continue;
          }
          loaded += 1;
          onProgress?.call(loaded);
        }
        try {
          built[activity.id] = ActivityReportBuilder.build(activity, await GarminSyncService.decodeFit(data));
        } on Object catch (error) {
          debugPrint('Leistungskurve ${activity.id}: $error');
        }
      }
    } finally {
      // Erst jetzt neu lesen: Ein Abruf kann inzwischen eigene Berichte gespeichert haben.
      if (built.isNotEmpty) reports.save({...reports.load(), ...built}, today: today);
    }
    return (reports: reports.load().values.toList(), pending: waiting);
  }
}
