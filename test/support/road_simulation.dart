import 'package:coach_core/coach_core.dart';

/// Simulationsbefehl für das Rennrad (Vorgabe): Der Radtyp geht seit dem 22.12.2026 an den Trainer.
List<int> roadSimulation(double gradePercent) {
  final road = RideSetup.forBike(BikeType.road);
  return Ftms.simulation(gradePercent: gradePercent, crr: road.crr, cw: road.cw);
}
