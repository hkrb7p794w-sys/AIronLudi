/// Wind und Steigungsgefühl für Strecken in AIronQuads (Entscheidung vom 13.12.2026): Gegenwind macht flache
/// Strecken wie Almere oder Kona schwer, das Steigungsgefühl verstärkt Anstiege.
library;

import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../routes/route_weather.dart';

/// Wind wie im Wetterbericht: Stärke in 10 m Höhe und Richtung, aus der er kommt.
final class RideWind {
  const RideWind({required this.speedKmh, required this.fromDegrees});

  static const calm = RideWind(speedKmh: 0, fromDegrees: 0);

  /// Anteil des Winds in 10 m Höhe, der in Fahrerhöhe ankommt (Grenzschicht, gemischtes Gelände; wie das
  /// Garmin-Datenfeld AIronLudi-Watt).
  static const exposure = 0.5;

  /// Stärkster Wind, mit dem gerechnet wird (km/h in 10 m Höhe).
  static const maxKmh = 80.0;

  /// Stärke in km/h (10 m Höhe).
  final double speedKmh;

  /// Richtung, aus der der Wind kommt, in Grad (0 = Nord, 90 = Ost).
  final double fromDegrees;

  bool get isCalm => speedKmh <= 0;

  /// Gegenwind in Fahrerhöhe (m/s) bei Fahrtrichtung [heading] (Grad); Rückenwind negativ, Seitenwind 0.
  double headwind(double heading) {
    if (isCalm) return 0;
    final speed = math.min(speedKmh, maxKmh) / 3.6 * exposure;
    return speed * math.cos((fromDegrees - heading) * math.pi / 180);
  }

  /// Himmelsrichtung, aus der der Wind kommt („NW“).
  String get compass => compassOf(fromDegrees);

  static const directions = ['N', 'NO', 'O', 'SO', 'S', 'SW', 'W', 'NW'];
  static const directionNames = ['Nord', 'Nordost', 'Ost', 'Südost', 'Süd', 'Südwest', 'West', 'Nordwest'];

  static int _sector(double degrees) => ((degrees % 360 + 360) % 360 / 45).round() % 8;

  static String compassOf(double degrees) => tr(directions[_sector(degrees)]);

  /// Ausgeschrieben („Südwest“).
  static String compassNameOf(double degrees) => tr(directionNames[_sector(degrees)]);

  /// „20 km/h aus West“.
  String get summary =>
      isCalm ? tr('Windstill') : tr('{0} km/h aus {1}', [speedKmh.round(), compassNameOf(fromDegrees)]);

  @override
  bool operator ==(Object other) => other is RideWind && other.speedKmh == speedKmh && other.fromDegrees == fromDegrees;

  @override
  int get hashCode => Object.hash(speedKmh, fromDegrees);

  @override
  String toString() => 'RideWind($speedKmh km/h aus $compass)';

  /// Wind der Stunde, die [now] am nächsten liegt (höchstens 90 Minuten entfernt); sonst `null`.
  static RideWind? fromForecast(List<WeatherHour> hours, DateTime now) {
    WeatherHour? best;
    for (final hour in hours) {
      final gap = hour.time.difference(now).inMinutes.abs();
      if (gap > 90) continue;
      if (best == null || gap < best.time.difference(now).inMinutes.abs()) best = hour;
    }
    return best == null ? null : RideWind(speedKmh: best.windSpeed, fromDegrees: best.windFrom);
  }
}

/// Woher der Wind auf der Strecke kommt.
enum WindMode {
  /// Kein Wind.
  off('Aus'),

  /// Aktueller Wind am Start der Strecke (Wettervorhersage).
  weather('Wetter am Start'),

  /// Selbst eingestellt.
  manual('Selbst einstellen');

  const WindMode(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Gespeicherte Wahl für den Wind (Einstellung `trainer.wind`).
final class WindSetting {
  const WindSetting({this.mode = WindMode.off, this.manual = const RideWind(speedKmh: 20, fromDegrees: 270)});

  final WindMode mode;

  /// Wind für [WindMode.manual].
  final RideWind manual;

  WindSetting copyWith({WindMode? mode, RideWind? manual}) =>
      WindSetting(mode: mode ?? this.mode, manual: manual ?? this.manual);

  Map<String, Object?> toJson() => {'mode': mode.name, 'kmh': manual.speedKmh, 'from': manual.fromDegrees};

  static WindSetting fromJson(Object? json) {
    if (json is! Map) return const WindSetting();
    final kmh = json['kmh'];
    final from = json['from'];
    return WindSetting(
      mode: WindMode.values.asNameMap()[json['mode']] ?? WindMode.off,
      manual: RideWind(
        speedKmh: kmh is num ? kmh.toDouble().clamp(0, RideWind.maxKmh) : 20,
        fromDegrees: from is num ? from.toDouble() % 360 : 270,
      ),
    );
  }

  @override
  bool operator ==(Object other) => other is WindSetting && other.mode == mode && other.manual == manual;

  @override
  int get hashCode => Object.hash(mode, manual);
}

/// Steigungsgefühl: Anstiege fühlen sich steiler (über 100 %) oder flacher an; bergab bleibt wie es ist, damit die
/// Strecke nur schwerer oder leichter wird und nicht zugleich bergab schneller. Das Tempo rechnet weiter mit der echten
/// Steigung (wie die Trainer-Schwierigkeit in Zwift).
abstract final class GradeFeel {
  static const min = 50;
  static const max = 150;
  static const standard = 100;
  static const step = 10;

  static int clamp(int percent) => percent.clamp(min, max);

  /// Steigung (Prozent), die der Trainer bekommt.
  static double apply(double gradePercent, int feel) =>
      gradePercent > 0 ? gradePercent * clamp(feel) / 100 : gradePercent;
}
