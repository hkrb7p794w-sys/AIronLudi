import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';

import '../../ui/error_text.dart';
import '../garmin/garmin_connect_session.dart';

/// Sendet JSON an Garmin Connect (in der App: [GarminConnectSession.sendJson]).
typedef GarminJsonSender = Future<Uint8List> Function({
  required String method,
  required String path,
  required List<int> json,
});

/// Ergebnis von „Direkt an Garmin senden“.
sealed class GarminCourseResult {
  const GarminCourseResult(this.message);

  final String message;
}

final class GarminCourseSent extends GarminCourseResult {
  GarminCourseSent(this.courseID)
    : super(
        tr(
          'Der Kurs ist in Garmin Connect (Training › Strecken). Dort „An Gerät senden“ – auf der Uhr dann unter '
          'Navigation › Kurse.',
        ),
      );

  final int courseID;
}

/// Nicht angemeldet oder von Garmin abgelehnt – die App bietet dann das Teilen der FIT-Datei an.
final class GarminCourseFailed extends GarminCourseResult {
  const GarminCourseFailed(super.message, {this.needsLogin = false});

  final bool needsLogin;
}

/// Legt die Route als Kurs in Garmin Connect an (inoffizieller Zugang, wie die Workouts). Schickt man dieselbe Route
/// erneut, wird der alte Kurs ersetzt. Die Kurs-ID merkt sich die Route; speichern muss der Aufrufer.
abstract final class GarminCourseService {
  static Future<GarminCourseResult> send(
    PlannedRoute route, {
    required bool isLoggedIn,
    required GarminJsonSender sender,
  }) async {
    if (!isLoggedIn) {
      return GarminCourseFailed(
        tr(
          'Dafür ist die Anmeldung mit dem Garmin-Konto nötig (Ich › Training und Fitness › Garmin-Konto). Alternativ den FIT-Kurs teilen.',
        ),
        needsLogin: true,
      );
    }
    try {
      final body = utf8.encode(jsonEncode(GarminCourse.payload(route)));
      final response = decodeGarminJson(await sender(method: 'POST', path: GarminCourse.createPath, json: body));
      final id = GarminCourse.courseID(response.raw);
      if (id == null) return GarminCourseFailed(tr('Garmin hat den Kurs nicht angenommen. Teile ihn als FIT-Datei.'));
      final old = route.garminCourseID;
      route.garminCourseID = id;
      // Alten Kurs erst jetzt entfernen: Scheitert das Anlegen, ist er noch da.
      if (old != null) {
        try {
          await sender(method: 'DELETE', path: GarminCourse.coursePath(old), json: const []);
        } on Object {
          // In Garmin Connect schon gelöscht oder nicht erreichbar: bleibt eben stehen.
        }
      }
      return GarminCourseSent(id);
    } on Object catch (error) {
      final detail = userErrorText(error, tr('Der Kurs kam nicht bei Garmin an.'));
      return GarminCourseFailed(tr('{0} Du kannst den Kurs auch als FIT-Datei teilen.', [_sentence(detail)]));
    }
  }

  static String _sentence(String text) => RegExp(r'[.!?…]$').hasMatch(text) ? text : '$text.';
}

/// Zugang zum Garmin-Konto für Kurse; in Tests überschreibbar.
final class GarminCourseTarget {
  const GarminCourseTarget({required this.isLoggedIn, required this.sender});

  final bool Function() isLoggedIn;
  final GarminJsonSender sender;

  Future<GarminCourseResult> send(PlannedRoute route) =>
      GarminCourseService.send(route, isLoggedIn: isLoggedIn(), sender: sender);
}
