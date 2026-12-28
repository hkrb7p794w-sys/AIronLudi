import 'package:coach_core/coach_core.dart';

import '../garmin/activity_stores.dart';
import '../garmin/garmin_sync_service.dart';

/// Alle Werte eines eigenen Trainings zum Teilen (`WorkoutDetail`): Kennzahlen der Aktivität, gespeicherte Auswertung
/// und – aus der zwischengespeicherten Datei der Uhr – die Strecke ohne Start und Ziel. Fehlt etwas, geht der Rest mit.
final class SocialDetailSource {
  SocialDetailSource(this._reports);

  final ActivityReportStore _reports;

  Future<WorkoutDetail> activity(
    GarminActivity activity, {
    GymSession? gym,
    FitActivity? fit,
    List<ExerciseInfo> custom = const [],
  }) async {
    var recording = fit;
    if (recording == null) {
      if (_reports.cachedFile(activity.id) case final data?) {
        try {
          recording = await GarminSyncService.decodeFit(data);
        } on Object {
          recording = null;
        }
      }
    }
    return WorkoutDetail.activityDetail(
      activity,
      report: _reports.report(activity.id),
      fit: recording,
      gym: gym,
      custom: custom,
    );
  }
}
