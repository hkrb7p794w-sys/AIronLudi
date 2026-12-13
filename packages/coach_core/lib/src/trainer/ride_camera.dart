/// Blick der Karte während einer Fahrt in AIronSquads (Entscheidung vom 13.12.2026): wie eine Navigation zeigt die Karte
/// in Fahrtrichtung und folgt dem Fahrer.
library;

import 'dart:math' as math;

import '../routes/geo.dart';
import 'indoor_route.dart';

/// Stelle und Blickrichtung (Grad, 0 = Norden, im Uhrzeigersinn) auf der Strecke.
typedef RideCameraPosition = ({double latitude, double longitude, double bearing, double lapDistance});

abstract final class RideCamera {
  /// Blickrichtung zu einem Punkt so weit voraus (m): Kurven drehen die Karte weich statt ruckartig.
  static const lookAhead = 80.0;

  /// Kamera bei [distance] Metern seit dem Start: auf dem Fahrer, Blick zum Punkt [lookAhead] Meter voraus. Im Ziel
  /// einer Strecke ohne Runde zählt die letzte Richtung.
  static RideCameraPosition at(IndoorRoute route, double distance) {
    final here = route.at(distance);
    final remaining = route.isLoop ? double.infinity : route.length - here.lapDistance;
    var bearing = here.heading;
    if (remaining > 1) {
      final ahead = route.at(distance + math.min(lookAhead, remaining));
      final from = GeoPoint(here.latitude, here.longitude);
      final to = GeoPoint(ahead.latitude, ahead.longitude);
      if (Geo.distance(from, to) > 1) bearing = Geo.bearing(from, to);
    }
    return (
      latitude: here.latitude,
      longitude: here.longitude,
      bearing: normalized(bearing),
      lapDistance: here.lapDistance,
    );
  }

  /// Richtung auf 0 bis unter 360 Grad.
  static double normalized(double degrees) => (degrees % 360 + 360) % 360;

  /// Zwischenwert zweier Richtungen auf dem kürzeren Weg (350° → 10° über Norden); [t] von 0 bis 1.
  static double turn(double from, double to, double t) {
    var delta = normalized(to) - normalized(from);
    if (delta > 180) delta -= 360;
    if (delta < -180) delta += 360;
    return normalized(from + delta * t);
  }
}
