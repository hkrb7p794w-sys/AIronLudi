import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../gym/gym_screen.dart';
import '../indoor/indoor_providers.dart';
import '../indoor/indoor_screen.dart';
import '../record/record_screen.dart';

enum BikePlace {
  indoor,
  outdoor;

  static BikePlace named(String? name) => values.asNameMap()[name] ?? indoor;
}

/// Wohin eine Einheit aus dem Plan direkt führt: Kraft in die Gym-Vorschau, Rad-Workouts nach AIronQuads, Laufen in die
/// Aufzeichnung mit dem Telefon.
final class UnitStart {
  const UnitStart({
    required this.label,
    required this.icon,
    required this.open,
    this.overTabs = false,
    this.place,
    this.locked = false,
  });

  final String label;
  final IconData icon;
  final Widget Function() open;

  /// Über den Reitern öffnen (Karte im Vollbild).
  final bool overTabs;

  final BikePlace? place;
  final bool locked;

  void start(BuildContext context) =>
      unawaited(Navigator.of(context, rootNavigator: overTabs).push(MaterialPageRoute<void>(builder: (_) => open())));

  /// `null`, wenn die App die Einheit nicht selbst begleitet (Schwimmen, Ruhetag).
  /// [when]: Woche der Einheit für die Vorschau.
  static UnitStart? of(PlannedUnit unit, WidgetRef ref, {required String when}) {
    if (unit.gymWorkout case final workout?) {
      return gym(() => GymScreen(openWorkout: workout));
    }
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    final option = IndoorPlan.forUnit(unit, ftp: ftp, when: when);
    if (option == null) {
      return switch (unit.kind.sport) {
        ActivitySport.run => record(TrackSport.run, workout: workoutOf(unit)),
        ActivitySport.bike => record(TrackSport.bike),
        _ => null,
      };
    }
    return indoor(option: option);
  }

  static UnitStart gym(Widget Function() open) =>
      UnitStart(label: tr('Training vorbereiten'), icon: Icons.play_arrow, open: open);

  static UnitStart indoor({IndoorPlanOption? option, bool locked = false}) => UnitStart(
    label: option?.workout == null ? tr('AIronQuads öffnen') : tr('In AIronQuads fahren'),
    icon: option == null ? Icons.pedal_bike : Icons.play_arrow,
    open: () => IndoorScreen(openPlan: option),
    place: BikePlace.indoor,
    locked: locked,
  );

  /// Einheit des eigenen Wochenplans: Sie nennt nur Sportart und Intensität, darum der Bereich statt eines Workouts.
  static UnitStart? ofSlot(SessionSlot slot) => switch (slot.sport) {
    TrainingSport.strength => UnitStart(
      label: tr('Gym öffnen'),
      icon: Icons.fitness_center,
      open: () => const GymScreen(),
    ),
    TrainingSport.bike => indoor(),
    TrainingSport.run => record(TrackSport.run),
    _ => null,
  };

  /// Schritte aus dem Plantext, dieselben wie auf der Uhr.
  static TrackWorkout? workoutOf(PlannedUnit unit) => TrackWorkout.ofPlan(
    GarminWorkout.plan(name: unit.title, sport: WorkoutSport.run, text: unit.detail.isEmpty ? unit.title : unit.detail),
  );

  /// Aufzeichnung mit dem Telefon, auf Wunsch entlang der Schritte einer Einheit.
  static UnitStart record(TrackSport sport, {TrackWorkout? workout}) => UnitStart(
    label: sport.isBike ? tr('Ausfahrt aufzeichnen') : tr('Lauf aufzeichnen'),
    icon: Icons.radio_button_checked,
    open: () => RecordScreen(sport: sport, workout: workout),
    overTabs: true,
    place: sport.isBike ? BikePlace.outdoor : null,
  );
}

/// Großer Knopf auf der Seite einer Einheit.
class UnitStartSection extends StatelessWidget {
  const UnitStartSection({super.key, required this.start});

  final UnitStart start;

  static final ButtonStyle buttonStyle = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(50),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );

  @override
  Widget build(BuildContext context) => FormSection(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          style: buttonStyle,
          onPressed: () => start.start(context),
          icon: Icon(start.icon),
          label: Text(start.label, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
    ],
  );
}
