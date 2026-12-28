import 'package:coach_core/coach_core.dart';

import '../../data/repositories/gym_repository.dart';
import '../../services/garmin/garmin_connect_session.dart';
import '../../services/health/health_writer.dart';
import '../../ui/error_text.dart';
import '../../ui/platform_names.dart';

/// Fertige Gym-Einheit übertragen: als FIT-Datei nach Garmin Connect und in Apple Health bzw. Health Connect. Beide geben eine Meldung
/// für die Anzeige zurück und vermerken den Erfolg an der gespeicherten Einheit.
abstract final class GymExport {
  /// Überträgt die Einheit als FIT-Krafttraining (Übung, Wiederholungen, Gewicht je Satz) nach Garmin Connect.
  static Future<String> uploadToGarmin(
    GymSession session, {
    required GymRepository repository,
    required GarminConnectSession garmin,
  }) async {
    final fit = StrengthFitExport.fit(session);
    final name = 'coach-kraft-${session.day.iso}-${session.id.substring(0, 8)}.fit';
    try {
      final created = await garmin.upload(fit: fit, fileName: name);
      await repository.setUploadedToGarmin(session.id, value: true);
      return created ? tr('Nach Garmin Connect übertragen.') : tr('War in Garmin Connect schon vorhanden.');
    } on GarminConnectError catch (error) {
      return tr('Garmin: {0}', [error.message]);
    } on Object catch (error) {
      return tr('Garmin: {0}', [userErrorText(error, tr('Nicht übertragen. Bitte versuche es noch einmal.'))]);
    }
  }

  /// Gibt eine Meldung für die Anzeige zurück.
  static Future<String> saveToHealth(
    GymSession session, {
    required GymRepository repository,
    required WorkoutSaving writer,
  }) async {
    if (!await writer.isAvailable) {
      return tr('Gespeichert. {0} ist auf diesem Gerät nicht verfügbar.', [healthStoreName]);
    }
    try {
      await writer.save(session);
      await repository.setSavedToHealth(session.id, value: true);
      return tr('Gespeichert und in {0} eingetragen.', [healthStoreName]);
    } on Object catch (error) {
      return tr('Gespeichert. {0}: {1}', [
        healthStoreName,
        userErrorText(error, tr('Nicht eingetragen. Erlaube den Zugriff in den Einstellungen des Geräts.')),
      ]);
    }
  }
}
