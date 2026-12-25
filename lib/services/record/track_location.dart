import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:geolocator/geolocator.dart';

import '../routing/location_source.dart';

/// Ortung für die Aufzeichnung unterwegs: jede Sekunde eine Messung mit Genauigkeit, Höhe und Tempo.
abstract interface class TrackLocationSource {
  /// Messungen, solange jemand zuhört; Fehler als [LocationProblem]. [background]: auch bei gesperrtem Bildschirm (iOS
  /// mit blauer Standortanzeige, Android als Vordergrunddienst mit Mitteilung).
  Stream<TrackFix> watch({required bool background});

  /// „Genauer Standort“ ist erlaubt; ohne ihn liegt die Messung oft Kilometer daneben.
  Future<bool> isPrecise();
}

final class DeviceTrackLocationSource implements TrackLocationSource {
  const DeviceTrackLocationSource();

  @override
  Stream<TrackFix> watch({required bool background}) async* {
    await _ensurePermission();
    yield* Geolocator.getPositionStream(locationSettings: settings(background: background)).map(fix);
  }

  @override
  Future<bool> isPrecise() async {
    try {
      return await Geolocator.getLocationAccuracy() != LocationAccuracyStatus.reduced;
    } on Object {
      // Ältere Systeme kennen die Unterscheidung nicht.
      return true;
    }
  }

  static Future<void> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationProblem(
        tr('Die Ortungsdienste sind ausgeschaltet. Schalte sie in den Einstellungen des Telefons ein.'),
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw LocationProblem(
        tr(
          'Ohne Standortfreigabe kann AIronLudi deine Strecke nicht aufzeichnen. Erlaube den Standort in den '
          'Einstellungen.',
        ),
        canOpenSettings: true,
      );
    }
  }

  static TrackFix fix(Position position) => TrackFix(
    time: position.timestamp,
    latitude: position.latitude,
    longitude: position.longitude,
    // Ohne Angabe ist die Lage nicht zu beurteilen; [TrackFix.isUsable] verwirft sie.
    accuracy: position.hasAccuracy ? position.accuracy : 0,
    altitude: position.hasAltitude ? position.altitude : null,
    altitudeAccuracy: position.hasAltitudeAccuracy ? position.altitudeAccuracy : null,
    speed: position.hasSpeed && position.speed >= 0 ? position.speed : null,
  );

  /// Ohne Mindestabstand: Auch im Stehen kommen Messungen, sonst sähe eine Pause wie ein Tunnel aus.
  static LocationSettings settings({required bool background}) {
    if (Platform.isIOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        // iOS hielte die Ortung sonst nach längerem Stehen an und nähme sie nicht von selbst wieder auf.
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: background,
        showBackgroundLocationIndicator: background,
      );
    }
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        intervalDuration: const Duration(seconds: 1),
        // Höhe über dem Meer wie unter iOS statt über dem Ellipsoid (in Deutschland rund 45 m Unterschied).
        useMSLAltitude: true,
        foregroundNotificationConfig: background
            ? ForegroundNotificationConfig(
                notificationTitle: tr('Aufzeichnung läuft'),
                notificationText: tr('AIronLudi zeichnet deine Strecke auf – auch bei gesperrtem Bildschirm.'),
                notificationChannelName: tr('Aufzeichnung (Ortung)'),
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.best);
  }
}
