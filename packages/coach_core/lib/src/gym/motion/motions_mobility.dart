import 'dart:math' as math;

import '../../mobility/mobility.dart';
import '../muscle_load.dart';
import 'exercise_motion.dart';
import 'figure_rig.dart';
import 'gym_gear.dart';
import 'gym_shape.dart';
import 'stances.dart';
import 'vec3.dart';

/// Bewegungsabläufe aller Übungen aus `MobilityLibrary`. Einseitige Übungen zeigen die rechte Seite.
abstract final class MobilityMotions {
  static final _cache = <String, ExerciseMotion>{};

  static ExerciseMotion? of(MobilityDrill drill) {
    if (_cache[drill.id] case final known?) return known;
    final build = table[drill.id];
    return build == null ? null : _cache[drill.id] = build();
  }

  /// In die Dehnung hinein, halten, lösen.
  static const _stretch = MotionTempo([(0, 0, 0.6), (0, 1, 1.6), (1, 1, 2.5), (1, 0, 1.4)]);

  /// Ruhig hin und her.
  static const _flow = MotionTempo([(0, 0, 0.4), (0, 1, 1.3), (1, 1, 0.5), (1, 0, 1.3)]);

  static const table = <String, ExerciseMotion Function()>{
    'knee_to_wall_rocks': _kneeToWall,
    'calf_wall_stretch': _calfStretch,
    'ankle_circles': _ankleCircles,
    'world_greatest': _worldGreatest,
    'half_kneeling_hip_flexor': _halfKneeling,
    'couch_stretch': _couch,
    'leg_swings': _legSwings,
    'hamstring_sweeps': _sweeps,
    'seated_hamstring': _seatedHamstring,
    'ninety_ninety': _ninetyNinety,
    'pigeon': _figureFour,
    'deep_squat_hold': _deepSquat,
    'cat_cow': _catCow,
    'thread_needle': _threadNeedle,
    'open_book': _openBook,
    'doorway_pec': _doorway,
    'wall_slides': _wallSlides,
    'lat_stretch_bench': _latBench,
    'child_pose': _childPose,
    'hip_hinge_good_morning': _hinge,
  };

  /// Wo die Übung wirkt (Dehnung bzw. Bewegung), für die Einfärbung.
  static const focus = <String, Map<Muscle, double>>{
    'knee_to_wall_rocks': {Muscle.calves: 1},
    'calf_wall_stretch': {Muscle.calves: 1},
    'ankle_circles': {Muscle.calves: 1},
    'world_greatest': {Muscle.quads: 0.8, Muscle.glutes: 0.8, Muscle.obliques: 1, Muscle.chest: 0.5},
    'half_kneeling_hip_flexor': {Muscle.quads: 1},
    'couch_stretch': {Muscle.quads: 1},
    'leg_swings': {Muscle.quads: 0.8, Muscle.hamstrings: 1, Muscle.glutes: 0.6},
    'hamstring_sweeps': {Muscle.hamstrings: 1, Muscle.calves: 0.5},
    'seated_hamstring': {Muscle.hamstrings: 1, Muscle.lowerBack: 0.6},
    'ninety_ninety': {Muscle.glutes: 1, Muscle.adductors: 0.8},
    'pigeon': {Muscle.glutes: 1, Muscle.lowerBack: 0.5},
    'deep_squat_hold': {Muscle.adductors: 1, Muscle.glutes: 0.8, Muscle.calves: 0.6},
    'cat_cow': {Muscle.lowerBack: 1, Muscle.traps: 0.6, Muscle.abs: 0.5},
    'thread_needle': {Muscle.rearDelts: 1, Muscle.traps: 0.7, Muscle.obliques: 0.8},
    'open_book': {Muscle.chest: 1, Muscle.frontDelts: 0.7, Muscle.obliques: 0.8},
    'doorway_pec': {Muscle.chest: 1, Muscle.frontDelts: 0.8},
    'wall_slides': {Muscle.frontDelts: 0.8, Muscle.sideDelts: 0.8, Muscle.traps: 0.8, Muscle.lats: 0.6},
    'lat_stretch_bench': {Muscle.lats: 1, Muscle.triceps: 0.6},
    'child_pose': {Muscle.lowerBack: 1, Muscle.lats: 0.7, Muscle.glutes: 0.6},
    'hip_hinge_good_morning': {Muscle.hamstrings: 1, Muscle.lowerBack: 0.5},
  };

  /// Wand quer zur Blickrichtung der Figur bei [x].
  static GymShape _wall(double x, {double width = 1.1, double height = 1.75}) =>
      Slab.box(GymMaterial.wood, V3(x, height / 2, 0), 0.05, height, width);

  /// Wand links neben der Figur.
  static GymShape _sideWall(double z) => Slab.box(GymMaterial.wood, V3(0, 0.8, z), 1.1, 1.6, 0.05);

  static void _handOnFloor(Rig rig, int s, double x, double z, {double bend = 0.3}) =>
      rig.arm3(s, V3(x, 0.03, z), pole: V3(-1, 0.2, s * bend), handDirection: const V3(1, -0.05, 0), flat: true);

  static void _handsOnWall(Rig rig, double x, double y) => rig.arms(
    (s) => rig.arm3(s, V3(x, y, s * 0.2), pole: V3(-0.2, -1, s * 0.4), handDirection: const V3(0.1, 1, 0), flat: true),
  );

  // Sprunggelenke und Waden.

  static ExerciseMotion _kneeToWall() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(lerp(-0.12, 0.02, u), lerp(0.8, 0.7, u), 0), lean: lerp(6, 4, u));
      rig
        ..plant(1, 0.2, 0.1, out: 0)
        ..plant(-1, -0.45, 0.1, heel: lerp(20, 34, u), out: 4);
      _handsOnWall(rig, 0.5, 1.22);
      return rig;
    },
    view: 108,
    tempo: _flow,
    props: [_wall(0.555)],
  );

  static ExerciseMotion _calfStretch() => ExerciseMotion(
    (u) {
      final step = math.min(1.0, u * 1.6);
      final rig = Rig(pelvis: V3(lerp(0, -0.12, step), lerp(0.92, 0.775, step), 0), lean: lerp(3, 20, u), head: -8 * u);
      rig
        ..plant(-1, 0, 0.1, out: 4)
        ..plant(1, lerp(0, -0.6, step), 0.1, y: 0.1 * math.sin(math.pi * step), out: 2);
      _handsOnWall(rig, 0.45, lerp(1.3, 1.22, u));
      return rig;
    },
    view: 108,
    tempo: _stretch,
    props: [_wall(0.505)],
  );

  static ExerciseMotion _ankleCircles() => ExerciseMotion(
    (phase) {
      final a = 2 * math.pi * phase;
      final rig = Stance.stand(lean: 0, shin: 0, thigh: 0, width: 0.1, out: 4);
      rig.leg3(1, const V3(0.3, 0.3, 0.13), toe: V3(1, 0.05 + 0.6 * math.sin(a), 0.5 * math.cos(a)));
      Stance.onHip(rig, 1);
      _steady(rig);
      return rig;
    },
    view: 50,
    tempo: MotionTempo.loop(1.8),
    props: [_sideWall(-0.6)],
  );

  /// Linke Hand an der Seitenwand.
  static void _steady(Rig rig) => rig.arm3(
    -1,
    V3(rig.top.x + 0.14, rig.top.y - 0.12, -0.56),
    pole: const V3(-0.4, -1, 0),
    handDirection: const V3(0.6, 0.8, 0),
    flat: true,
  );

  // Hüfte.

  static ExerciseMotion _worldGreatest() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.42, 0), lean: 70, twist: lerp(0, 62, u), headTurn: 45 * u, head: -6);
      rig
        ..plant(1, 0.4, 0.2, out: 4, pole: const V3(0.6, 1, 0.25))
        ..leg3(-1, const V3(-0.79, 0.13, -0.1), pole: const V3(0.3, -1, 0), toe: const V3(0.3, -1, 0));
      _handOnFloor(rig, -1, 0.42, -0.14);
      final up = rig.shoulder(1) + rig.chest.r * 0.59;
      rig.arm3(
        1,
        const V3(0.44, 0.03, 0.04).to(up, u) + V3(0.3, 0, 0.35) * math.sin(math.pi * u),
        pole: V3(-1, 0.2, 0.3),
        handDirection: arc(V3.forward, V3.up, u),
        flat: true,
        free: u > 0,
      );
      return rig;
    },
    view: 62,
    tempo: _flow,
  );

  static ExerciseMotion _halfKneeling() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(lerp(0, 0.14, u), lerp(0.48, 0.455, u), 0), lean: lerp(4, -5, u));
      Stance.kneelLeg(rig, 1);
      rig.plant(-1, 0.42, 0.1, out: 4);
      rig.arms((s) => Stance.onHip(rig, s));
      return rig;
    },
    view: 66,
    tempo: _stretch,
    props: [Gym.mat(-0.75, 0.75)],
  );

  static ExerciseMotion _couch() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(-0.2, 0.455, 0), lean: lerp(42, 0, u), head: lerp(-10, 0, u));
      rig
        ..leg3(1, const V3(-0.44, 0.48, 0.1), pole: const V3(0.1, -1, 0), toe: const V3(-0.15, 1, 0))
        ..plant(-1, 0.3, 0.1, out: 4);
      final knee = rig.legAt(-1).knee;
      rig.arms((s) => rig.arm3(s, knee + V3(-0.03, 0.08, s * 0.05), pole: V3(-0.6, -0.6, s.toDouble()), flat: true));
      return rig;
    },
    view: 70,
    tempo: _stretch,
    props: [_wall(-0.56), Gym.mat(-0.5, 0.6)],
  );

  static ExerciseMotion _legSwings() => ExerciseMotion(
    (u) {
      final angle = lerp(-30, 52, u);
      final rig = Stance.stand(lean: lerp(8, -5, u), shin: 0, thigh: 0, width: 0.1, out: 4);
      rig.legBent(1, V3(sinDeg(angle), -cosDeg(angle), 0.03), lerp(10, 34, math.max(0, 1 - angle.abs() / 26)));
      Stance.onHip(rig, 1);
      _steady(rig);
      return rig;
    },
    view: 58,
    tempo: const MotionTempo([(0, 1, 0.75), (1, 0, 0.75)]),
    props: [_sideWall(-0.6)],
  );

  static ExerciseMotion _ninetyNinety() => ExerciseMotion(
    (u) {
      final tip = lerp(80, -80, u);
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -14, twist: tip * 0.14, head: 8);
      rig
        ..legs(
          (s) => rig.leg3(
            s,
            V3(0.44, 0.08, s * 0.27),
            pole: V3(0, cosDeg(tip), sinDeg(tip)),
            toe: V3(1, 0.2 * cosDeg(tip), 0.6 * sinDeg(tip)),
          ),
        )
        ..arms(
          (s) => rig.arm3(
            s,
            V3(-0.34, 0.03, s * 0.24),
            pole: V3(-1, 0, s * 0.5),
            handDirection: V3(-1, -0.05, s * 0.4),
            flat: true,
          ),
        );
      return rig;
    },
    view: 28,
    tempo: _flow,
    props: [Slab.box(GymMaterial.pad, const V3(0.1, 0.006, 0), 1.2, 0.012, 1.2)],
  );

  static ExerciseMotion _figureFour() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: -90, head: 6);
      rig.leg3(
        -1,
        const V3(0.46, 0.08, -0.11).to(const V3(0.27, 0.62, -0.1), u),
        pole: V3.up,
        toe: arc(V3.forward, const V3(0.4, 1, 0), u),
      );
      final knee = rig.legAt(-1).knee;
      final behind = rig.legAt(-1).hip.to(knee, 0.62);
      rig
        ..leg3(1, knee + V3(0.02, 0.07, 0.09), pole: const V3(0.3, -0.1, 1), toe: const V3(0.35, 1, -0.1))
        ..arms((s) {
          final floor = V3(-0.02, 0.04, s * 0.32);
          final hold = behind + V3(0.09, -0.01, s * 0.05);
          final reach = math.min(1.0, u * 1.5);
          rig.arm3(s, floor.to(hold, reach), pole: V3(-0.2, -0.3, s.toDouble()), flat: true);
        });
      return rig;
    },
    view: 58,
    tempo: _stretch,
    props: [Gym.mat(-0.95, 0.65)],
  );

  static ExerciseMotion _deepSquat() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(
        lean: lerp(2, 24, u),
        shin: lerp(2, 34, u),
        thigh: lerp(3, 112, u),
        width: 0.22,
        out: 24,
        head: -14 * u,
      );
      rig.arms(
        (s) => rig.arm3(
          s,
          rig.top + V3(0.3, -0.13, s * 0.03),
          pole: V3(0.1, -1, s * 0.75),
          thumb: V3.up,
          flat: true,
          handDirection: V3(0.3, 1, -s * 0.2),
        ),
      );
      return rig;
    },
    view: 42,
    tempo: _stretch,
  );

  // Rücken.

  static ExerciseMotion _catCow() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: const V3(0, 0.49, 0),
        lean: lerp(62, 106, u),
        flex: lerp(58, -36, u),
        head: lerp(34, -34, u),
      );
      rig
        ..legs((s) => Stance.kneelLeg(rig, s))
        ..arms((s) => _handOnFloor(rig, s, 0.47, s * 0.19));
      return rig;
    },
    view: 74,
    tempo: _flow,
    props: [Gym.mat(-0.65, 0.85)],
  );

  static ExerciseMotion _threadNeedle() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: const V3(0, 0.49, 0),
        lean: lerp(94, 86, u),
        twist: lerp(-34, 58, u),
        head: -6,
        headTurn: lerp(-10, 40, u),
      );
      rig.legs((s) => Stance.kneelLeg(rig, s));
      _handOnFloor(rig, -1, 0.5, -0.2);
      final sweep = lerp(-158, 84, u);
      final goal = rig.shoulder(1) + V3(0.02, sinDeg(sweep), cosDeg(sweep)) * 0.58;
      rig.arm3(1, V3(goal.x, math.max(0.06, goal.y), goal.z), pole: const V3(-1, 0.3, 0.2), flat: true, free: true);
      return rig;
    },
    view: 48,
    tempo: _flow,
    props: [Gym.mat(-0.65, 0.85, width: 0.9)],
  );

  static ExerciseMotion _openBook() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: const V3(0, 0.165, 0),
        basis: Basis.of(f: V3.right, u: V3.forward),
        side: 6,
        twist: 68 * u,
        headTurn: 40 * u,
      );
      rig.legs((s) => rig.legBent(s, V3(0.15, s * -0.06, 1), 95, front: V3.forward));
      final sweep = lerp(-8, 168, u);
      final goal = rig.shoulder(1) + V3(0.03, sinDeg(sweep), cosDeg(sweep)) * 0.58;
      rig
        ..arm3(-1, const V3(0.5, 0.05, 0.6), pole: const V3(-1, 0.2, 0), flat: true, free: true)
        ..arm3(1, V3(goal.x, math.max(0.08, goal.y), goal.z), pole: const V3(-1, 0.2, 0), flat: true, free: true);
      return rig;
    },
    view: 52,
    tempo: _flow,
    props: [Slab.box(GymMaterial.pad, const V3(0.1, 0.006, 0.05), 1.5, 0.012, 1.3)],
  );

  static ExerciseMotion _childPose() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: V3(lerp(0, -0.36, u), lerp(0.49, 0.3, u), 0),
        lean: lerp(88, 78, u),
        flex: 32 * u,
        head: lerp(-8, 6, u),
      );
      rig
        ..legs((s) => Stance.kneelLeg(rig, s))
        ..arms((s) => _handOnFloor(rig, s, lerp(0.5, 0.63, u), s * 0.18));
      return rig;
    },
    view: 72,
    tempo: _stretch,
    props: [Gym.mat(-0.7, 0.9)],
  );

  // Beinrückseite.

  static ExerciseMotion _sweeps() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: V3(lerp(0, -0.16, u), lerp(0.88, 0.78, u), 0), lean: lerp(2, 70, u), head: -10 * u);
      rig
        ..plant(-1, -0.04, 0.1)
        ..leg3(1, const V3(0.32, 0.09, 0.1), toe: const V3(0.5, 0.85, 0))
        ..arms((s) {
          final hang = V3(rig.top.x + 0.06, rig.top.y - 0.6, s * 0.22);
          rig.arm3(s, hang.to(V3(0.36, 0.38, 0.1 + s * 0.13), u), pole: V3(-1, 0, s * 0.3), flat: true, free: true);
        });
      return rig;
    },
    view: 70,
    tempo: _flow,
  );

  static ExerciseMotion _seatedHamstring() => ExerciseMotion(
    (u) {
      final rig = Rig(pelvis: const V3(0, 0.12, 0), lean: lerp(0, 42, u), flex: lerp(0, 16, u), head: -6 * u);
      rig
        ..leg3(1, const V3(0.84, 0.09, 0.11), pole: V3.up, toe: const V3(0.2, 1, 0))
        ..leg3(-1, const V3(0.4, 0.07, 0), pole: const V3(0.2, 0.15, -1), toe: const V3(0.8, 0.1, 0.6))
        ..arms((s) {
          final near = V3(0.36, 0.2, 0.11 + s * 0.08);
          final far = V3(0.76, 0.17, 0.11 + s * 0.08);
          rig.arm3(s, near.to(far, u), pole: V3(-0.4, -0.3, s.toDouble()), flat: true);
        });
      return rig;
    },
    view: 58,
    tempo: _stretch,
    props: [Gym.mat(-0.4, 1.05, width: 0.95)],
  );

  static ExerciseMotion _hinge() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: lerp(2, 74, u), shin: lerp(2, 4, u), thigh: lerp(3, 34, u), head: -14 * u);
      return rig..arms((s) => Stance.onHip(rig, s));
    },
    view: 72,
    tempo: _flow,
  );

  // Schultern und Brust.

  static ExerciseMotion _doorway() => ExerciseMotion(
    (u) {
      final rig = Rig(
        pelvis: V3(lerp(-0.04, 0.17, u), lerp(0.88, 0.86, u), 0),
        lean: 4,
        twist: -32 * u,
        headTurn: 10 * u,
      );
      rig
        ..plant(-1, 0.32, 0.1)
        ..plant(1, -0.28, 0.1, heel: lerp(12, 24, u))
        ..arm3(1, const V3(0, 1.64, 0.48), pole: const V3(0.05, -1, 0.35), handDirection: V3.up, flat: true);
      Stance.rest(rig, -1);
      return rig;
    },
    view: 44,
    tempo: _stretch,
    props: [
      for (final z in const [0.52, -0.58]) Slab.box(GymMaterial.wood, V3(0.1, 1.02, z), 0.12, 2.04, 0.08),
      Slab.box(GymMaterial.wood, const V3(0.1, 2.08, -0.03), 0.12, 0.08, 1.18),
    ],
  );

  static ExerciseMotion _wallSlides() => ExerciseMotion(
    (u) {
      final rig = Stance.stand(lean: 0, shin: -6, thigh: -4, width: 0.12, x: 0.09);
      return rig..arms(
        (s) => rig.arm3(
          s,
          rig.top + V3(-0.03, lerp(0.2, 0.55, u), s * lerp(0.42, 0.3, u)),
          pole: V3(0, -1, s * 0.5),
          handDirection: V3(0, 1, s * 0.05),
          flat: true,
        ),
      );
    },
    view: 24,
    tempo: _flow,
    props: [_wall(-0.2, width: 1.3, height: 2.15)],
  );

  static ExerciseMotion _latBench() => ExerciseMotion(
    (u) {
      final rig = Stance.kneel(thigh: lerp(0, 36, u), lean: lerp(50, 80, u), head: lerp(0, 4, u));
      return rig..arms(
        (s) => rig.armBent(
          s,
          V3(0.5, 0.5, 0) - V3(rig.shoulder(s).x, rig.shoulder(s).y, 0),
          const V3(-0.3, 1, 0),
          lerp(125, 105, u),
        ),
      );
    },
    view: 64,
    tempo: _stretch,
    props: [Gym.mat(-0.65, 0.35), ...Gym.crossBench(0.62, depth: 0.42)],
  );
}
