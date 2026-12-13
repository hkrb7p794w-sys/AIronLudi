/// Fahrphysik und virtuelles Schalten für die Rolle: Auf dem Zwift Cog liegt die Kette immer auf demselben Ritzel; die
/// Gänge entstehen in der App, die dem Trainer den passenden Widerstand schickt.
library;

import 'dart:math' as math;

/// Fahrer und Rad für die Fahrphysik.
final class RideSetup {
  const RideSetup({
    this.riderKg = 75,
    this.bikeKg = 9,
    this.cda = 0.32,
    this.crr = 0.004,
    this.airDensity = 1.2,
    this.drivetrainLoss = 0.025,
  });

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

  double get totalKg => riderKg + bikeKg;

  /// ½ · Luftdichte · CdA in kg/m – so erwarten FTMS und Zwift den Luftwiderstand.
  double get cw => 0.5 * airDensity * cda;
}

/// Kräfte am Rad auf der Straße.
abstract final class CyclingPhysics {
  static const gravity = 9.81;

  /// Fahrwiderstand in Newton bei [speed] (m/s) und Steigung [grade] (Anteil: 0,05 = 5 %); bergab negativ.
  static double resistance(double speed, double grade, RideSetup setup) {
    final angle = math.atan(grade);
    return setup.totalKg * gravity * (math.sin(angle) + setup.crr * math.cos(angle)) + setup.cw * speed * speed;
  }

  /// Leistung an den Pedalen, um [speed] zu halten (nie unter 0).
  static double power(double speed, double grade, RideSetup setup) =>
      math.max(0, resistance(speed, grade, setup) * speed / (1 - setup.drivetrainLoss));

  /// Tempo (m/s), bei dem [watts] den Widerstand genau ausgleichen.
  static double steadySpeed(double watts, double grade, RideSetup setup) {
    double excess(double speed) => resistance(speed, grade, setup) * speed / (1 - setup.drivetrainLoss) - watts;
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
  }) {
    // Masse plus etwa 1,5 kg für die drehenden Laufräder.
    final mass = setup.totalKg + 1.5;
    const steps = 10;
    final dt = seconds / steps;
    var current = math.max(0.0, speed);
    for (var index = 0; index < steps; index++) {
      // Unter 1 m/s würde die Antriebskraft (Leistung ÷ Tempo) unendlich; dort genügt die Kraft bei 1 m/s.
      final drive = watts * (1 - setup.drivetrainLoss) / math.max(current, 1);
      final acceleration = (drive - resistance(current, grade, setup)) / mass;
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

  static double ratio(int gear) => ratios[clamp(gear) - 1];

  /// Tempo (m/s) bei Trittfrequenz [cadence] im Gang [gear].
  static double speed(double cadence, int gear) => cadence / 60 * ratio(gear) * wheelCircumference;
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

  const ShiftingMode(this.label);

  final String label;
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

/// SIM über FTMS: Steigung (Roll- und Luftwiderstand aus dem [RideSetup]).
final class SetSimulation extends TrainerCommand {
  const SetSimulation(this.gradePercent);

  final double gradePercent;

  @override
  bool operator ==(Object other) => other is SetSimulation && other.gradePercent == gradePercent;

  @override
  int get hashCode => gradePercent.hashCode;

  @override
  String toString() => 'SetSimulation($gradePercent)';
}

/// Gangschaltung im Trainer: Übersetzung und Steigung.
final class SetTrainerGear extends TrainerCommand {
  const SetTrainerGear({required this.ratio, required this.gradePercent});

  final double ratio;
  final double gradePercent;

  @override
  bool operator ==(Object other) =>
      other is SetTrainerGear && other.ratio == ratio && other.gradePercent == gradePercent;

  @override
  int get hashCode => Object.hash(ratio, gradePercent);

  @override
  String toString() => 'SetTrainerGear($ratio, $gradePercent)';
}

/// Regeln des virtuellen Schaltens.
abstract final class VirtualShifting {
  /// Steigung je Gang in Prozentpunkten (Modus [ShiftingMode.grade]).
  static const gradePerGear = 0.5;

  /// Unter dieser Trittfrequenz gibt es keine sinnvolle berechnete Leistung (Anfahren, Ausrollen).
  static const minCadence = 30.0;

  /// Höchstleistung, die die App im Modus [ShiftingMode.simulated] vorgibt.
  static const maxWatts = 1200;

  /// Was der Trainer bei Gang [gear], Steigung [gradePercent] und Trittfrequenz [cadence] bekommt.
  static TrainerCommand command({
    required ShiftingMode mode,
    required int gear,
    required double gradePercent,
    required double? cadence,
    required RideSetup setup,
  }) {
    switch (mode) {
      case ShiftingMode.trainer:
        return SetTrainerGear(ratio: VirtualGears.ratio(gear), gradePercent: gradePercent);
      case ShiftingMode.simulated:
        if (cadence == null || cadence < minCadence) return _byGrade(gear, gradePercent);
        final speed = VirtualGears.speed(cadence, gear);
        final watts = CyclingPhysics.power(speed, gradePercent / 100, setup).round();
        return SetTargetPower(watts.clamp(0, maxWatts));
      case ShiftingMode.grade:
        return _byGrade(gear, gradePercent);
    }
  }

  static SetSimulation _byGrade(int gear, double gradePercent) {
    final offset = (VirtualGears.clamp(gear) - VirtualGears.startGear) * gradePerGear;
    final grade = (gradePercent + offset).clamp(-10.0, 20.0);
    return SetSimulation((grade * 10).round() / 10);
  }

  /// Glättet die berechnete Leistung, damit der Trainer nicht jedem Pedaltritt nachregelt: halber Weg zum neuen Wert,
  /// Änderungen unter 3 W gehen nicht raus (`null`).
  static int? smooth({required int? previous, required int target}) {
    if (previous == null) return target;
    final next = (previous + (target - previous) / 2).round();
    return (next - previous).abs() < 3 && (target - previous).abs() < 3 ? null : next;
  }
}
