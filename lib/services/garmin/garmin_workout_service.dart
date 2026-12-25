import 'package:coach_core/coach_core.dart';

import '../../data/settings/coach_settings.dart';
import 'garmin_calendar.dart';
import 'garmin_connect_session.dart';

/// Sendet eine Einheit als Workout in den Garmin-Connect-Kalender; von dort kommt sie beim nächsten Synchronisieren auf
/// die Uhr. Nur auf ausdrücklichen Wunsch je Einheit. Schickt man dieselbe Einheit für denselben Tag erneut, wird das
/// alte Workout gelöscht und ersetzt.
abstract final class GarminWorkoutService {
  static Future<String> send(
    WorkoutPlan plan, {
    required CalendarDay day,
    required GarminConnectSession? connect,
    required CoachSettings settings,
    DateTime? now,
  }) async {
    if (connect == null || !connect.isLoggedIn) {
      return tr('Dafür ist die Anmeldung mit dem Garmin-Konto nötig (Ich › Training und Fitness › Garmin-Konto).');
    }
    final key = SentWorkouts.key(name: plan.name, day: day);
    try {
      if (settings.sentWorkouts.ids[key] case final old?) {
        // Altes Workout entfernen (samt Kalendereintrag); scheitert das, bleibt es das eine und gesendet wird später.
        await GarminCalendar.delete(connect.sendJson, old);
      }
      final id = await GarminCalendar.create(connect.sendJson, payload: GarminWorkout.payload(plan), day: day);
      if (id == null) return tr('Garmin hat die Einheit nicht angenommen.');
      final sent = SentWorkouts(ids: {...settings.sentWorkouts.ids})
        ..prune(CalendarDay.fromDate(now ?? DateTime.now()));
      sent.ids[key] = id;
      settings.sentWorkouts = sent;
      return tr('Im Garmin-Kalender am {0}. Auf die Uhr kommt es beim nächsten Synchronisieren.', [
        GermanFormat.date(day),
      ]);
    } on Object catch (error) {
      final detail = switch (error) {
        GarminAPIError(:final message) || GarminConnectError(:final message) => message,
        _ => '$error',
      };
      return tr('Senden hat nicht geklappt: {0}', [detail]);
    }
  }
}
