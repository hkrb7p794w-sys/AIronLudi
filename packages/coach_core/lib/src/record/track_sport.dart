/// Aufzeichnung unterwegs mit dem Telefon (Auftrag vom 23.12.2026): Sportarten, Höhenmeter und Energie.
library;

import '../garmin/garmin_activity.dart';
import '../l10n/l10n.dart';
import '../routes/route_planning.dart';
import '../util/enum_codec.dart';

/// Sportart der Aufzeichnung mit ihren Grenzwerten für die Ortung.
enum TrackSport implements RawEnum {
  run(
    'run',
    label: 'Laufen',
    title: 'Lauf',
    symbol: 'figure.run',
    typeKey: 'running',
    fitSport: 1,
    maxSpeed: 11,
    movingSpeed: 0.8,
    easySpeed: 2,
    lapChoices: [500, 1000, 2000, 5000],
    defaultLap: 1000,
  ),
  walk(
    'walk',
    label: 'Gehen',
    title: 'Spaziergang',
    symbol: 'figure.walk',
    typeKey: 'walking',
    fitSport: 11,
    maxSpeed: 5,
    movingSpeed: 0.6,
    easySpeed: 1.2,
    lapChoices: [500, 1000, 2000, 5000],
    defaultLap: 1000,
  ),
  bike(
    'bike',
    label: 'Radfahren',
    title: 'Radfahrt',
    symbol: 'figure.outdoor.cycle',
    typeKey: 'cycling',
    fitSport: 2,
    maxSpeed: 30,
    movingSpeed: 1.4,
    easySpeed: 3,
    lapChoices: [1000, 5000, 10000, 20000],
    defaultLap: 5000,
  );

  const TrackSport(
    this.rawValue, {
    required this._label,
    required this._title,
    required this.symbol,
    required this.typeKey,
    required this.fitSport,
    required this.maxSpeed,
    required this.movingSpeed,
    required this.easySpeed,
    required this.lapChoices,
    required this.defaultLap,
  });

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);

  /// Name der fertigen Aktivität („Lauf am Morgen“ entsteht daraus in [titleAt]).
  final String _title;
  String get title => tr(_title);
  final String symbol;
  final String typeKey;

  /// FIT-Sportart (Profil 21.x: 1 Laufen, 2 Rad, 11 Gehen).
  final int fitSport;

  /// Schneller (m/s) ist ein Sprung der Ortung, keine Bewegung.
  final double maxSpeed;

  /// Ab diesem Tempo (m/s) bewegt sich die Person.
  final double movingSpeed;

  /// Gemächliches Tempo (m/s): Beginn der Bewegung nach einer automatischen Pause zurückrechnen.
  final double easySpeed;

  /// Rundenlängen in Metern zur Wahl und die Vorgabe.
  final List<int> lapChoices;
  final int defaultLap;

  bool get isBike => this == bike;

  /// Zu Fuß zählt die Pace (min/km), auf dem Rad das Tempo (km/h).
  bool get usesPace => !isBike;

  /// Name nach Tageszeit: „Lauf am Morgen“.
  String titleAt(DateTime start) => switch (start.toLocal().hour) {
    >= 5 && < 11 => tr('{0} am Morgen', [title]),
    >= 11 && < 14 => tr('{0} am Mittag', [title]),
    >= 14 && < 18 => tr('{0} am Nachmittag', [title]),
    _ => tr('{0} am Abend', [title]),
  };

  static TrackSport ofRoute(RouteDiscipline discipline) => switch (discipline) {
    RouteDiscipline.run => run,
    RouteDiscipline.walk => walk,
    RouteDiscipline.roadBike || RouteDiscipline.gravel => bike,
  };

  /// Passt die Route zur Sportart? Laufen und Gehen teilen sich Fußwege.
  bool fits(RouteDiscipline discipline) => discipline.isBike == isBike;

  static TrackSport? ofFit(int? sport) => values.where((value) => value.fitSport == sport).firstOrNull;

  static TrackSport? ofActivity(GarminActivity activity) =>
      values.where((value) => value.typeKey == activity.typeKey).firstOrNull;
}

/// Höhenmeter aus den Höhen des Telefons: Das Signal schwankt, darum zählt ein Anstieg erst ab [threshold] Metern in
/// einer Richtung (wie bei Routen, `RouteStats.noiseThreshold`, etwas gröber).
final class ClimbCounter {
  static const threshold = 4.0;

  double ascent = 0;
  double descent = 0;
  double? _reference;

  void add(double? altitude) {
    if (altitude == null) return;
    final reference = _reference;
    if (reference == null) {
      _reference = altitude;
      return;
    }
    final delta = altitude - reference;
    if (delta.abs() < threshold) return;
    if (delta > 0) {
      ascent += delta;
    } else {
      descent -= delta;
    }
    _reference = altitude;
  }

  static ClimbCounter of(Iterable<double?> altitudes) {
    final counter = ClimbCounter();
    altitudes.forEach(counter.add);
    return counter;
  }
}

/// Energie ohne Leistungsmesser: zu Fuß je Kilogramm und Kilometer, auf dem Rad je Kilogramm und Stunde nach Tempo,
/// dazu die Höhenmeter. Grobe Schätzung (die Zahlen nur hier und in den Tests ändern).
abstract final class TrackEnergy {
  /// Ohne bekanntes Gewicht.
  static const defaultWeight = 75.0;

  static const _runPerKilometer = 1.036;
  static const _walkPerKilometer = 0.75;

  /// Hubarbeit bei 25 % Wirkungsgrad in kcal je kg und Meter.
  static const _climb = 9.81 / 4184 / 0.25;

  /// Metabolisches Äquivalent nach Tempo in km/h (Rad).
  static const _bike = [(12.0, 4.0), (17.0, 6.0), (21.0, 8.0), (25.0, 10.0), (30.0, 12.0)];

  static int kilocalories({
    required TrackSport sport,
    required double meters,
    required int seconds,
    double ascent = 0,
    double? weight,
  }) {
    if (seconds <= 0 || meters <= 0) return 0;
    final kilograms = weight == null || weight <= 0 ? defaultWeight : weight;
    final climb = ascent * _climb * kilograms;
    final base = switch (sport) {
      TrackSport.run => _runPerKilometer * kilograms * meters / 1000 + climb,
      TrackSport.walk => _walkPerKilometer * kilograms * meters / 1000 + climb,
      TrackSport.bike => _bikeMet(meters / seconds * 3.6) * kilograms * seconds / 3600,
    };
    return base.round();
  }

  static double _bikeMet(double speed) {
    if (speed <= _bike.first.$1) return _bike.first.$2;
    for (var index = 1; index < _bike.length; index++) {
      final (from, low) = _bike[index - 1];
      final (to, high) = _bike[index];
      if (speed <= to) return low + (high - low) * (speed - from) / (to - from);
    }
    return _bike.last.$2;
  }
}
