/// Fahrphysik und virtuelles Schalten für AIronQuads: Auf dem Zwift Cog liegt die Kette immer auf demselben Ritzel; die
/// Gänge entstehen in der App, die dem Trainer den passenden Widerstand schickt.
library;

import 'dart:math' as math;

import '../app/app_terms.dart';
import '../l10n/l10n.dart';
import '../util/german_format.dart';
import 'indoor_route.dart';
import 'ride_wind.dart';

/// Radtyp für die Fahrphysik (Wunsch vom 21.12.2026: „Auswahl für Gravelräder etc. für eine Annäherung an die
/// Fahrt draußen“). Luftwiderstandsfläche, Rollwiderstand und Gewicht typischer Räder (auf Asphalt, außer „auf Schotter“); Quellen der
/// Größenordnungen: Debraux et al. 2011 (CdA je Haltung), Messungen von Reifen-Rollwiderständen (bicyclerollingresistance)
/// – Richtwerte, keine Messung des eigenen Rads.
enum BikeType {
  road('Rennrad', 'Oberlenker, 28-mm-Reifen', cda: 0.32, crr: 0.0040, bikeKg: 9),
  aero('Aero-Rennrad', 'Unterlenker, schnelle Reifen', cda: 0.28, crr: 0.0035, bikeKg: 8.5),
  triathlon('Zeitfahr- / Triathlonrad', 'Aufleger, Aero-Laufräder', cda: 0.24, crr: 0.0035, bikeKg: 9.5),
  gravel('Gravelbike', '40-mm-Reifen, aufrechter', cda: 0.36, crr: 0.0055, bikeKg: 9.5),
  gravelOffroad('Gravelbike auf Schotter', 'wie draußen auf Waldwegen', cda: 0.36, crr: 0.0090, bikeKg: 9.5),
  mtb('Mountainbike', 'Stollenreifen, aufrecht', cda: 0.45, crr: 0.0080, bikeKg: 12.5),
  trekking('Trekking- / Stadtrad', 'aufrecht, Alltagsreifen', cda: 0.55, crr: 0.0070, bikeKg: 15);

  const BikeType(this._label, this._detail, {required this.cda, required this.crr, required this.bikeKg});

  final String _label;
  String get label => tr(_label);
  final String _detail;
  String get detail => tr(_detail);
  final double cda;
  final double crr;
  final double bikeKg;

  static BikeType parse(String? name) => values.where((type) => type.name == name).firstOrNull ?? road;
}

/// Fahrer und Rad für die Fahrphysik.
final class RideSetup {
  const RideSetup({
    this.bike = BikeType.road,
    this.riderKg = 75,
    this.bikeKg = 9,
    this.cda = 0.32,
    this.crr = 0.004,
    this.airDensity = 1.2,
    this.drivetrainLoss = 0.025,
  });

  /// Gewählter Radtyp (zur Anzeige; die Werte stehen in [cda], [crr] und [bikeKg]).
  final BikeType bike;
  final double riderKg;
  final double bikeKg;

  /// Luftwiderstandsfläche (cW · Stirnfläche) in m²; 0,32 entspricht Rennrad, Hände am Oberlenker.
  final double cda;

  /// Rollwiderstand (dimensionslos).
  final double crr;

  /// Luftdichte in kg/m³.
  final double airDensity;

  /// Verlust im Antrieb (Kette, Lager) als Anteil.
  final double drivetrainLoss;

  /// Aufbau für einen Radtyp mit dessen Luft-, Roll- und Gewichtswerten.
  factory RideSetup.forBike(BikeType bike, {double riderKg = 75}) =>
      RideSetup(bike: bike, riderKg: riderKg, bikeKg: bike.bikeKg, cda: bike.cda, crr: bike.crr);

  /// Gleicher Fahrer auf einem anderen Rad.
  RideSetup withBike(BikeType bike) => RideSetup.forBike(bike, riderKg: riderKg);

  double get totalKg => riderKg + bikeKg;

  /// ½ · Luftdichte · CdA in kg/m – so erwarten FTMS und Zwift den Luftwiderstand.
  double get cw => 0.5 * airDensity * cda;
}

/// Kräfte am Rad auf der Straße.
abstract final class CyclingPhysics {
  static const gravity = 9.81;

  /// Fahrwiderstand in Newton bei [speed] (m/s) und Steigung [grade] (Anteil: 0,05 = 5 %); bergab negativ.
  /// [headwind] ist der Gegenwind in Fahrerhöhe (m/s, Rückenwind negativ): Der Luftwiderstand hängt von der
  /// Anströmung ab, nicht vom Tempo allein.
  static double resistance(double speed, double grade, RideSetup setup, {double headwind = 0}) {
    final angle = math.atan(grade);
    final air = speed + headwind;
    return setup.totalKg * gravity * (math.sin(angle) + setup.crr * math.cos(angle)) + setup.cw * air * air.abs();
  }

  /// Leistung an den Pedalen, um [speed] zu halten (nie unter 0).
  static double power(double speed, double grade, RideSetup setup, {double headwind = 0}) =>
      math.max(0, resistance(speed, grade, setup, headwind: headwind) * speed / (1 - setup.drivetrainLoss));

  /// Tempo (m/s), bei dem [watts] den Widerstand genau ausgleichen.
  static double steadySpeed(double watts, double grade, RideSetup setup, {double headwind = 0}) {
    double excess(double speed) =>
        resistance(speed, grade, setup, headwind: headwind) * speed / (1 - setup.drivetrainLoss) - watts;
    var low = 0.0;
    var high = 40.0;
    if (excess(high) < 0) return high;
    for (var index = 0; index < 60; index++) {
      final middle = (low + high) / 2;
      if (excess(middle) < 0) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return (low + high) / 2;
  }

  /// Tempo nach [seconds] mit Trägheit: Wer aufhört zu treten, rollt aus; bergab wird es schneller.
  static double advance({
    required double speed,
    required double watts,
    required double grade,
    required double seconds,
    required RideSetup setup,
    double headwind = 0,
  }) {
    // Masse plus etwa 1,5 kg für die drehenden Laufräder.
    final mass = setup.totalKg + 1.5;
    const steps = 10;
    final dt = seconds / steps;
    var current = math.max(0.0, speed);
    for (var index = 0; index < steps; index++) {
      // Unter 1 m/s würde die Antriebskraft (Leistung ÷ Tempo) unendlich; dort genügt die Kraft bei 1 m/s.
      final drive = watts * (1 - setup.drivetrainLoss) / math.max(current, 1);
      final acceleration = (drive - resistance(current, grade, setup, headwind: headwind)) / mass;
      current = math.max(0, current + acceleration * dt);
    }
    return current;
  }
}

/// 24 virtuelle Gänge wie bei Zwift. Übersetzungen (Kettenblatt ÷ Ritzel) nach Incyclist (MIT-Lizenz, siehe
/// THIRD_PARTY_NOTICES.md).
abstract final class VirtualGears {
  static const ratios = [
    0.75, 0.87, 0.99, 1.11, 1.23, 1.38, 1.53, 1.68, 1.86, 2.04, 2.22, 2.40, //
    2.61, 2.82, 3.03, 3.24, 3.49, 3.74, 3.99, 4.24, 4.54, 4.84, 5.14, 5.49,
  ];

  static int get count => ratios.length;

  /// Startgang (1-basiert): mittlere Übersetzung, für die Ebene passend.
  static const startGear = 12;

  /// Abrollumfang eines 700×25C-Reifens in Metern.
  static const wheelCircumference = 2.105;

  static int clamp(int gear) => gear.clamp(1, ratios.length);

  /// Übersetzung im Gang [gear]; mit [hardness] über 100 % sind die oberen Gänge schwerer ([GearHardness]).
  static double ratio(int gear, {int hardness = GearHardness.standard}) =>
      ratios[clamp(gear) - 1] * GearHardness.factor(gear, hardness);

  /// Tempo (m/s) bei Trittfrequenz [cadence] im Gang [gear].
  static double speed(double cadence, int gear, {int hardness = GearHardness.standard}) =>
      cadence / 60 * ratio(gear, hardness: hardness) * wheelCircumference;
}

/// Wie schwer die oberen Gänge sind (Wunsch vom 16.12.2026: Gang 24 war nicht schwer genug). 100 % entspricht Zwift;
/// mehr streckt die Übersetzungen oberhalb des Startgangs gleichmäßig, sodass der oberste Gang bei gleicher
/// Trittfrequenz entsprechend mehr Widerstand verlangt. Bis zum Startgang bleibt alles wie gehabt.
abstract final class GearHardness {
  static const standard = 100;
  static const choices = [100, 120, 140, 160];

  static int clamp(int percent) => percent.clamp(choices.first, choices.last);

  /// Faktor für Gang [gear]: 1 bis zum Startgang, dann gleichmäßig steigend bis [percent] % im obersten Gang.
  static double factor(int gear, int percent) {
    final value = VirtualGears.clamp(gear);
    if (value <= VirtualGears.startGear) return 1;
    final share = (value - VirtualGears.startGear) / (VirtualGears.count - VirtualGears.startGear);
    return 1 + (clamp(percent) / 100 - 1) * share;
  }

  static String label(int percent) =>
      clamp(percent) == standard ? AppTerms.pick(tr('Wie Zwift'), 'Standard') : GermanFormat.percent(clamp(percent));
}

/// Wie die Gänge den Widerstand ändern.
enum ShiftingMode {
  /// Zwift-Ready-Trainer: Übersetzung und Steigung gehen an den Trainer, der den Widerstand selbst rechnet (wie in
  /// Zwift).
  trainer('Im Trainer'),

  /// Die App rechnet die Leistung für Gang, Trittfrequenz und Steigung und gibt sie dem Trainer im ERG vor
  /// (jeder FTMS-Trainer).
  simulated('Berechnet'),

  /// Je Gang 0,5 % mehr oder weniger Steigung (Rückfall, solange keine Trittfrequenz kommt).
  grade('Über die Steigung');

  const ShiftingMode(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Befehl an den Trainer.
sealed class TrainerCommand {
  const TrainerCommand();
}

/// ERG: Leistung halten.
final class SetTargetPower extends TrainerCommand {
  const SetTargetPower(this.watts);

  final int watts;

  @override
  bool operator ==(Object other) => other is SetTargetPower && other.watts == watts;

  @override
  int get hashCode => watts.hashCode;

  @override
  String toString() => 'SetTargetPower($watts)';
}

/// SIM über FTMS: Steigung und Gegenwind (Roll- und Luftwiderstand aus dem [RideSetup]).
final class SetSimulation extends TrainerCommand {
  const SetSimulation(this.gradePercent, {this.windSpeed = 0});

  final double gradePercent;

  /// Gegenwind in m/s (Rückenwind negativ); FTMS und Zwift rechnen ihn in den Luftwiderstand ein.
  final double windSpeed;

  @override
  bool operator ==(Object other) =>
      other is SetSimulation && other.gradePercent == gradePercent && other.windSpeed == windSpeed;

  @override
  int get hashCode => Object.hash(gradePercent, windSpeed);

  @override
  String toString() => windSpeed == 0 ? 'SetSimulation($gradePercent)' : 'SetSimulation($gradePercent, $windSpeed m/s)';
}

/// Gangschaltung im Trainer: Übersetzung und Steigung.
final class SetTrainerGear extends TrainerCommand {
  const SetTrainerGear({required this.ratio, required this.gradePercent, this.windSpeed = 0});

  final double ratio;
  final double gradePercent;

  /// Gegenwind in m/s (Rückenwind negativ).
  final double windSpeed;

  @override
  bool operator ==(Object other) =>
      other is SetTrainerGear &&
      other.ratio == ratio &&
      other.gradePercent == gradePercent &&
      other.windSpeed == windSpeed;

  @override
  int get hashCode => Object.hash(ratio, gradePercent, windSpeed);

  @override
  String toString() => windSpeed == 0
      ? 'SetTrainerGear($ratio, $gradePercent)'
      : 'SetTrainerGear($ratio, $gradePercent, $windSpeed m/s)';
}

/// Regeln des virtuellen Schaltens.
abstract final class VirtualShifting {
  /// Steigung je Gang in Prozentpunkten (Modus [ShiftingMode.grade]).
  static const gradePerGear = 0.5;

  /// Unter dieser Trittfrequenz gibt es keine sinnvolle berechnete Leistung (Anfahren, Ausrollen).
  static const minCadence = 30.0;

  /// Höchstleistung, die die App im Modus [ShiftingMode.simulated] vorgibt.
  static const maxWatts = 1200;

  /// Was der Trainer bei Gang [gear], Steigung [gradePercent], Trittfrequenz [cadence] und Gegenwind [headwind]
  /// (m/s in Fahrerhöhe, auf 0,5 m/s gerundet) bekommt. Im Modus [ShiftingMode.simulated] rechnet die App Steigung und
  /// Wind selbst ein – ohne die Steigungsgrenze des Trainers (der D100 schafft im SIM-Modus etwa 6 %).
  ///
  /// [maxGrade]: Steigung, die der Trainer im SIM-Modus schafft (`null` = keine Grenze). Läge die Steigung für den
  /// Trainer darüber, rechnet die App die Leistung selbst und gibt sie im ERG vor – mit dem Gewicht des Fahrers und dem
  /// Tempo des Trainers ([trainerSpeed], m/s), sonst dem des mittleren Gangs. Gilt für die Befehle über FTMS, nicht für
  /// die eingebaute Zwift-Schaltung ([gearsInTrainer]): dort rechnet der Trainer selbst.
  static TrainerCommand command({
    required ShiftingMode mode,
    required int gear,
    required double gradePercent,
    required double? cadence,
    required RideSetup setup,
    double headwind = 0,
    double? maxGrade,
    double? trainerSpeed,
    bool gearsInTrainer = true,
    int gearHardness = GearHardness.standard,
  }) {
    final wind = (headwind * 2).round() / 2;
    final pedaling = cadence != null && cadence >= minCadence;
    switch (mode) {
      case ShiftingMode.trainer:
        if (!gearsInTrainer && pedaling && maxGrade != null && gradePercent > maxGrade) {
          return _computed(
            trainerSpeed ?? VirtualGears.speed(cadence, VirtualGears.startGear),
            gradePercent,
            setup,
            wind,
          );
        }
        return SetTrainerGear(
          ratio: VirtualGears.ratio(gear, hardness: gearHardness),
          gradePercent: gradePercent,
          windSpeed: wind,
        );
      case ShiftingMode.simulated:
        if (!pedaling) return _byGrade(gear, gradePercent, wind, gearHardness);
        return _computed(VirtualGears.speed(cadence, gear, hardness: gearHardness), gradePercent, setup, wind);
      case ShiftingMode.grade:
        final felt = _byGrade(gear, gradePercent, wind, gearHardness);
        if (pedaling && maxGrade != null && felt.gradePercent > maxGrade) {
          return _computed(
            trainerSpeed ?? VirtualGears.speed(cadence, VirtualGears.startGear),
            felt.gradePercent,
            setup,
            wind,
          );
        }
        return felt;
    }
  }

  static SetTargetPower _computed(double speed, double gradePercent, RideSetup setup, double wind) {
    final watts = CyclingPhysics.power(speed, gradePercent / 100, setup, headwind: wind).round();
    return SetTargetPower(watts.clamp(0, maxWatts));
  }

  static SetSimulation _byGrade(int gear, double gradePercent, double wind, int hardness) {
    final steps = VirtualGears.clamp(gear) - VirtualGears.startGear;
    // Schwerere obere Gänge: oberhalb des Startgangs je Gang entsprechend mehr Steigung.
    final offset = steps * gradePerGear * (steps > 0 ? GearHardness.clamp(hardness) / 100 : 1);
    final grade = (gradePercent + offset).clamp(-10.0, 20.0);
    return SetSimulation((grade * 10).round() / 10, windSpeed: wind);
  }

  /// Glättet die berechnete Leistung, damit der Trainer nicht jedem Pedaltritt nachregelt: halber Weg zum neuen Wert,
  /// Änderungen unter 3 W gehen nicht raus (`null`).
  static int? smooth({required int? previous, required int target}) {
    if (previous == null) return target;
    final next = (previous + (target - previous) / 2).round();
    return (next - previous).abs() < 3 && (target - previous).abs() < 3 ? null : next;
  }
}

/// Steigung, die ein Trainer im SIM-Modus schafft.
abstract final class TrainerGradeLimit {
  /// Auswahl in Prozent; `null` heißt „keine Grenze“.
  static const choices = <int?>[null, 4, 5, 6, 7, 8, 10, 12, 15, 20];

  /// Van Rysel D100 (baugleich Magene T110) schafft etwa 6 %; bei anderen Trainern ist nichts bekannt.
  static int? suggested(String? trainerName) {
    final name = trainerName?.toLowerCase() ?? '';
    return name.contains('d100') || name.contains('t110') ? 6 : null;
  }

  static String label(int? percent) => percent == null ? tr('Keine Grenze') : '$percent %';

  /// Steilste Stelle bergauf in Prozent, wie sie der Trainer bekäme (mit Steigungsgefühl [gradeFeel]).
  static double steepestUphill(IndoorRoute route, {int gradeFeel = GradeFeel.standard}) {
    final steepest = route.points.fold(0.0, (steepest, point) => math.max(steepest, point.slope));
    return GradeFeel.apply(math.min(steepest, IndoorRoute.maxSlope), gradeFeel);
  }

  /// Die Strecke ist (um mehr als einen halben Prozentpunkt) steiler, als der Trainer im SIM-Modus schafft.
  static bool exceeded(IndoorRoute route, int? limit, {int gradeFeel = GradeFeel.standard}) =>
      limit != null && steepestUphill(route, gradeFeel: gradeFeel) > limit + 0.5;
}
