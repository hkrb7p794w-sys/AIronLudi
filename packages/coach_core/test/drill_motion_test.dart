import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('DrillMotions', () {
    test('jede Mobility-Übung hat einen Bewegungsablauf', () {
      for (final drill in MobilityLibrary.drills) {
        expect(DrillMotions.of(drill), isNotNull, reason: drill.id);
      }
      expect(DrillMotions.all.keys.toSet(), MobilityLibrary.drills.map((drill) => drill.id).toSet());
    });

    test('Haltungen sind erreichbar: Glieder ohne Mittelgelenk behalten ihre Länge', () {
      final far = <String>[];
      for (final MapEntry(key: id, value: motion) in DrillMotions.all.entries) {
        for (final (index, frame) in motion.frames.indexed) {
          final skeleton = motion.pose(frame.pose);
          void check(DrillBone upper, DrillBone lower, DrillLimb limb, double a, double b) {
            if (limb.explicit) return;
            final root = skeleton.segments.firstWhere((s) => s.bone == upper).from;
            final reach = DrillMotion.distance(root, (x: limb.x, y: limb.y));
            if (reach > a + b + 0.03) far.add('$id Bild $index $upper: ${reach.toStringAsFixed(2)}');
          }

          check(
            DrillBone.upperArmNear,
            DrillBone.forearmNear,
            frame.pose.handNear,
            DrillMotion.upperArm,
            DrillMotion.forearm,
          );
          check(
            DrillBone.upperArmFar,
            DrillBone.forearmFar,
            frame.pose.handFar,
            DrillMotion.upperArm,
            DrillMotion.forearm,
          );
          check(DrillBone.thighNear, DrillBone.shinNear, frame.pose.footNear, DrillMotion.thigh, DrillMotion.shin);
          check(DrillBone.thighFar, DrillBone.shinFar, frame.pose.footFar, DrillMotion.thigh, DrillMotion.shin);
        }
      }
      expect(far, isEmpty);
    });

    test('ein Glied nutzt in allen Bildern dieselbe Art (frei oder mit Mittelgelenk)', () {
      for (final MapEntry(key: id, value: motion) in DrillMotions.all.entries) {
        for (final limb in <DrillLimb Function(DrillPose)>[
          (pose) => pose.handNear,
          (pose) => pose.handFar,
          (pose) => pose.footNear,
          (pose) => pose.footFar,
        ]) {
          expect(motion.frames.map((frame) => limb(frame.pose).explicit).toSet(), hasLength(1), reason: id);
        }
      }
    });

    test('nichts sinkt in den Boden', () {
      for (final MapEntry(key: id, value: motion) in DrillMotions.all.entries) {
        if (motion.view == DrillView.top) continue;
        for (var step = 0; step <= motion.cycle * 10; step++) {
          final skeleton = motion.sample(step / 10);
          for (final point in skeleton.points) {
            expect(point.y, greaterThan(-0.06), reason: '$id bei ${step / 10} s');
          }
        }
      }
    });

    test('Gelenke ohne Mittelgelenk-Vorgabe: feste Längen bei der inversen Kinematik', () {
      const root = (x: 0.0, y: 0.9);
      const target = (x: 0.2, y: 0.1);
      final knee = DrillMotion.solve(root, target, DrillMotion.thigh, DrillMotion.shin, 1);
      expect(DrillMotion.distance(root, knee), closeTo(DrillMotion.thigh, 1e-9));
      expect(DrillMotion.distance(knee, target), closeTo(DrillMotion.shin, 1e-9));
      // Knie zeigt nach vorne (rechts).
      expect(knee.x, greaterThan(0.1));
      // Zu weit: gestreckt in Richtung Ziel.
      final straight = DrillMotion.solve(root, (x: 0, y: -1), DrillMotion.thigh, DrillMotion.shin, 1);
      expect(straight.x, closeTo(0, 1e-3));
      expect(straight.y, closeTo(0.9 - DrillMotion.thigh, 1e-3));
    });

    test('Ablauf wiederholt sich und hält die Zielhaltung am längsten', () {
      final motion = DrillMotions.all['calf_wall_stretch']!;
      expect(motion.cycle, closeTo(0.6 + 2.5 + 2 * motion.move, 1e-9));
      expect(motion.keyPose, same(motion.frames[1].pose));
      final a = motion.sample(0.3).end(DrillBone.shinNear);
      final b = motion.sample(0.3 + motion.cycle).end(DrillBone.shinNear);
      expect(a.x, closeTo(b.x, 1e-9));
      // Beim Umsetzen hebt der Fuß ab.
      final lifted = motion.sample(0.6 + motion.move / 2).end(DrillBone.shinNear);
      expect(lifted.y, greaterThan(0.08));
    });
  });
}
