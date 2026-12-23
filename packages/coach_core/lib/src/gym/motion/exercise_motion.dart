import 'figure_rig.dart';
import 'gym_shape.dart';
import 'vec3.dart';

/// Zeitlicher Ablauf: Abschnitte (von Phase, bis Phase, Sekunden); 0 ist die Ausgangs-, 1 die Endstellung.
final class MotionTempo {
  const MotionTempo(this.steps, {this.key = 1, this.eased = true});

  /// Durchlaufende Bewegung (Gehen, Bergsteiger): Die Phase springt von 1 nahtlos auf 0.
  MotionTempo.loop(double seconds, {double key = 0.25}) : this([(0, 1, seconds)], key: key, eased: false);

  /// Heben, kurz halten, langsamer ablassen.
  static const lift = MotionTempo([(0, 0, 0.35), (0, 1, 1.1), (1, 1, 0.35), (1, 0, 1.7)]);

  /// Zuerst ablassen (Kniebeuge, Bankdrücken), dann kräftig hoch.
  static const lower = MotionTempo([(0, 0, 0.35), (0, 1, 1.7), (1, 1, 0.2), (1, 0, 1.1)]);

  /// Schwungvoll.
  static const quick = MotionTempo([(0, 1, 0.65), (1, 0, 0.75)]);

  /// Halteübung: ruhige Atembewegung.
  static const hold = MotionTempo([(0, 1, 2), (1, 0, 2)]);

  final List<(double, double, double)> steps;

  /// Phase des Standbilds.
  final double key;
  final bool eased;

  double get cycle => steps.fold(0, (sum, step) => sum + step.$3);

  double phase(double seconds) {
    var t = seconds % cycle;
    for (final (from, to, length) in steps) {
      if (t < length) {
        final u = t / length;
        return lerp(from, to, eased ? u * u * (3 - 2 * u) : u);
      }
      t -= length;
    }
    return steps.last.$2;
  }
}

/// Bewegungsablauf einer Kraftübung als 3D-Gliederfigur mit Geräten. Reine Geometrie: Die Oberfläche der Figur baut
/// `FigureMesh`, gezeichnet wird in `lib/ui/figure_renderer.dart`.
final class ExerciseMotion {
  const ExerciseMotion(this.pose, {this.props = const [], this.view = 50, this.tempo = MotionTempo.lift});

  /// Haltung samt Handgeräten zur Phase 0–1.
  final Rig Function(double phase) pose;

  /// Feste Geräte (Bank, Kabelturm, Maschine).
  final List<GymShape> props;

  /// Anfangsblick: Grad um die Hochachse, 0 von vorn, 90 von der rechten Seite, 180 von hinten.
  final double view;
  final MotionTempo tempo;

  Rig at(double seconds) => pose(tempo.phase(seconds));

  ExerciseMotion seenFrom(double degrees) => ExerciseMotion(pose, props: props, view: degrees, tempo: tempo);
}

/// Zwischenwert aus Stützstellen (Phase, Wert), weich verbunden – für Übungen aus mehreren Teilbewegungen.
double keyed(double phase, List<(double, double)> keys) {
  if (phase <= keys.first.$1) return keys.first.$2;
  for (var index = 1; index < keys.length; index++) {
    final (end, value) = keys[index];
    if (phase <= end) {
      final (start, before) = keys[index - 1];
      final u = (phase - start) / (end - start);
      return lerp(before, value, u * u * (3 - 2 * u));
    }
  }
  return keys.last.$2;
}
