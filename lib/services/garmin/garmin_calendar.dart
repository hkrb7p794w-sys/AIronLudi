import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import 'garmin_connect_session.dart';

typedef GarminJsonSend = Future<List<int>> Function({
  required String method,
  required String path,
  required List<int> json,
});

/// Workouts im Garmin-Kalender anlegen und entfernen – ein Weg für „An Uhr senden“, Saisonplan und Ausdauerplan.
abstract final class GarminCalendar {
  /// Legt das Workout an und plant es für [day] ein; `null`, wenn Garmin es nicht annimmt. Scheitert das Einplanen,
  /// wird es wieder gelöscht, sonst sammelten sich mit jedem Versuch Workouts ohne Termin.
  static Future<int?> create(GarminJsonSend send, {required Object payload, required CalendarDay day}) async {
    final response = decodeGarminJson(
      await send(method: 'POST', path: GarminWorkout.createPath, json: utf8.encode(jsonEncode(payload))),
    );
    final id = GarminWorkout.workoutID(response);
    if (id == null) return null;
    try {
      await send(
        method: 'POST',
        path: GarminWorkout.schedulePath(id),
        json: utf8.encode(jsonEncode(GarminWorkout.scheduleBody(day))),
      );
    } on Object {
      await delete(send, id).catchError((Object _) {});
      rethrow;
    }
    return id;
  }

  /// Löscht ein Workout samt Kalendereintrag. Gibt es das bei Garmin nicht mehr, ist das Ziel erreicht; jeder andere
  /// Fehler geht an den Aufrufer: Er merkt sich das Workout weiter, sonst bliebe es für immer doppelt stehen.
  static Future<void> delete(GarminJsonSend send, int id) async {
    try {
      await send(method: 'DELETE', path: GarminWorkout.workoutPath(id), json: const []);
    } on GarminRejectedRequest {
      // Schon gelöscht.
    }
  }
}
