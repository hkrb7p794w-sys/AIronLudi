import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const phases = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0];

  Iterable<(String, ExerciseMotion)> motions() => [
    for (final id in ExerciseMotions.table.keys) (id, ExerciseMotions.of(id)!),
    for (final drill in MobilityLibrary.drills) (drill.id, MobilityMotions.of(drill)!),
  ];

  group('ExerciseMotions', () {
    test('jede Übung der Bibliothek hat einen Bewegungsablauf', () {
      expect(ExerciseMotions.table.keys.toSet(), ExerciseLibrary.all.map((info) => info.id).toSet());
      for (final info in ExerciseLibrary.all) {
        final match = ExerciseMotions.match(info.id, name: info.name, info: info);
        expect(match, isNotNull, reason: info.id);
        expect(match!.similarTo, isNull, reason: info.id);
      }
    });

    test('jede Mobility-Übung hat einen Bewegungsablauf mit Wirkbereich', () {
      final ids = MobilityLibrary.drills.map((drill) => drill.id).toSet();
      expect(MobilityMotions.table.keys.toSet(), ids);
      expect(MobilityMotions.focus.keys.toSet(), ids);
    });

    test('Haltungen sind vollständig und erreichbar', () {
      final faults = <String>[];
      for (final (id, motion) in motions()) {
        for (final phase in phases) {
          final rig = motion.pose(phase);
          if (!rig.complete) faults.add('$id $phase: Glieder fehlen');
          if (rig.strain > 0.04) faults.add('$id $phase: ${rig.strain.toStringAsFixed(3)} m zu weit');
        }
      }
      expect(faults, isEmpty, reason: faults.join('\n'));
    });

    test('Figur steht auf dem Boden, nicht darin', () {
      final faults = <String>[];
      for (final (id, motion) in motions()) {
        for (final phase in phases) {
          final rig = motion.pose(phase);
          final low = [
            rig.pelvis.y - 0.05,
            rig.head.y - 0.05,
            for (final s in const [-1, 1]) ...[
              rig.armAt(s).elbow.y,
              rig.armAt(s).grip.y,
              rig.legAt(s).knee.y,
              rig.legAt(s).ankle.y,
            ],
          ].reduce((a, b) => a < b ? a : b);
          if (low < 0) faults.add('$id $phase: ${low.toStringAsFixed(3)}');
        }
      }
      expect(faults, isEmpty, reason: faults.join('\n'));
    });

    test('Bewegungen laufen ohne Sprünge', () {
      final faults = <String>[];
      for (final (id, motion) in motions()) {
        const step = 1 / 30;
        var before = motion.at(0).joints.toList();
        for (var t = step; t <= motion.tempo.cycle + step; t += step) {
          final now = motion.at(t).joints.toList();
          for (var i = 0; i < now.length; i++) {
            final way = (now[i] - before[i]).length;
            if (way > 0.3) faults.add('$id ${t.toStringAsFixed(2)} s Gelenk $i: ${way.toStringAsFixed(2)} m');
          }
          before = now;
        }
      }
      expect(faults, isEmpty, reason: faults.join('\n'));
    });

    test('Übungen bewegen sich, Halteübungen ruhig', () {
      for (final (id, motion) in motions()) {
        final a = motion.at(0).joints.toList();
        var most = 0.0;
        for (var t = 0.0; t < motion.tempo.cycle; t += 0.1) {
          final b = motion.at(t).joints.toList();
          for (var i = 0; i < a.length; i++) {
            final way = (a[i] - b[i]).length;
            if (way > most) most = way;
          }
        }
        expect(most, greaterThan(motion.tempo == MotionTempo.hold ? 0.002 : 0.02), reason: id);
      }
    });

    test('Eigene Übungen bekommen eine ähnliche Bewegung über Name oder Muskelgruppe', () {
      final byName = ExerciseMotions.match('eigene_1', name: 'Bankdrücken');
      expect(byName, isNotNull);
      final byGroup = ExerciseMotions.match(
        'eigene_2',
        name: 'Mein Spezialding',
        info: ExerciseInfo.custom(
          name: 'Mein Spezialding',
          group: MuscleGroup.legs,
          equipment: Equipment.barbell,
          tracking: ExerciseTracking.weightReps,
        ),
      );
      expect(byGroup?.similarTo, isNotNull);
    });
  });

  test('FigureMesh: endliche Punkte, gültige Dreiecke, Muskeln eingefärbt', () {
    for (final (id, motion) in motions()) {
      final involvement =
          MobilityMotions.focus[id] ?? MuscleMap.involvement(id, group: ExerciseLibrary.byID[id]!.group);
      final mesh = FigureMesh(involvement).build(motion.pose(0.5));
      expect(mesh.points.every((value) => value.isFinite), isTrue, reason: id);
      expect(mesh.triangles.every((index) => index < mesh.length), isTrue, reason: id);
      expect(mesh.length + FigureMesh.props(motion.props).length, lessThan(65536), reason: id);
      expect(mesh.effort.any((value) => value > 0.3), isTrue, reason: id);
    }
  });

  test('MotionTempo: Phase läuft von 0 bis 1 und zurück', () {
    expect(MotionTempo.lift.phase(0), 0);
    expect(MotionTempo.lift.phase(1.5), 1);
    expect(MotionTempo.lift.phase(MotionTempo.lift.cycle - 0.001), closeTo(0, 0.01));
    expect(MotionTempo.lift.phase(MotionTempo.lift.cycle + 1.5), 1);
  });
}
