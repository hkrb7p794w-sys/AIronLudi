import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Workout im Squad (Auftrag vom 14.12.2026, Punkt 5): jede Person nach ihrer eigenen FTP.
void main() {
  group('Workout im Squad (SquadWorkout)', () {
    final sweetSpot = CustomWorkout.templates().firstWhere((workout) => workout.id == 'vorlage-sweetspot');

    test('In Promille der FTP: wer 300 W FTP hat, fährt anderthalbmal so viel wie bei 200 W', () {
      final host = sweetSpot.toTrainer(ftp: 200);
      final shared = SquadWorkout.from(host, ftp: 200);
      expect(shared.title, sweetSpot.title);
      expect(shared.totalSeconds, host.totalSeconds);
      expect(shared.segments, hasLength(host.segments.length));

      // Über JSON wie über den Worker.
      final back = SquadWorkout.fromJson(shared.toJson())!;
      final mine = back.toTrainer(ftp: 300);
      expect(mine.totalSeconds, host.totalSeconds);
      for (final (index, segment) in mine.segments.indexed) {
        final original = host.segments[index];
        expect(segment.startWatts, closeTo(original.startWatts * 1.5, 1), reason: '$index');
        expect(segment.endWatts, closeTo(original.endWatts * 1.5, 1), reason: '$index');
        expect(segment.kind, original.kind);
        expect(segment.label, original.label);
      }
      expect(back.segments.first.targetLabel, contains('% FTP'));
    });

    test('Pulszone bleibt Zone: Bereich nach dem eigenen Maximalpuls', () {
      const workout = CustomWorkout(
        id: 'puls',
        title: 'Grundlage nach Puls',
        blocks: [
          CustomBlock(
            steps: [
              CustomStep(kind: WorkoutStepKind.interval, seconds: 1800, target: CustomTarget.heartRateZone, value: 2),
            ],
          ),
        ],
      );
      final shared = SquadWorkout.from(workout.toTrainer(ftp: 250, maxHeartRate: 190), ftp: 250, maxHeartRate: 190);
      expect(shared.segments.single.zone, 2);
      expect(shared.segments.single.targetLabel, 'Zone 2');
      final mine = SquadWorkout.fromJson(shared.toJson())!.toTrainer(ftp: 200, maxHeartRate: 170);
      expect(mine.segments.single.heartRate, LiveHeartRateZone.range(2, 170));
      // Ohne eigenen Maximalpuls bleiben die Watt.
      expect(shared.toTrainer(ftp: 200).segments.single.heartRate, isNull);
      // Ohne Maximalpuls von wem den Squad erstellt: keine Zone.
      expect(SquadWorkout.from(workout.toTrainer(ftp: 250, maxHeartRate: 190), ftp: 250).segments.single.zone, isNull);
    });

    test('Grenzen und unlesbare Daten', () {
      final long = TrainerWorkout(
        title: 'Lang',
        segments: [
          for (var index = 0; index < 600; index++)
            const TrainerSegment(seconds: 60, startWatts: 200, kind: WorkoutStepKind.interval),
        ],
      );
      expect(SquadWorkout.from(long, ftp: 200).segments, hasLength(SquadWorkout.maxSegments));
      const tooLong = TrainerWorkout(
        title: 'Zu lang',
        segments: [
          TrainerSegment(seconds: 11 * 3600, startWatts: 150, kind: WorkoutStepKind.interval),
          TrainerSegment(seconds: 2 * 3600, startWatts: 150, kind: WorkoutStepKind.interval),
        ],
      );
      expect(
        SquadWorkout.from(tooLong, ftp: 200).totalSeconds,
        SquadWorkout.maxSeconds,
        reason: 'der Rest wird gekürzt',
      );
      expect(SquadWorkout.fromJson({'segments': <Object>[]}), isNull);
      expect(
        SquadWorkout.fromJson({
          'segments': [
            {'s': 60, 'a': 900, 'k': 'sprint'},
          ],
        }),
        isNull,
      );
      final minimal = SquadWorkout.fromJson({
        'segments': [
          {'s': 60, 'a': 900, 'k': 'interval'},
        ],
      })!;
      expect(minimal.title, 'Workout');
      expect(minimal.erg, isTrue);
      expect(minimal.segments.single.end, 900);
      expect(minimal.toTrainer(ftp: 250).segments.single.startWatts, 225);
    });
  });
}
