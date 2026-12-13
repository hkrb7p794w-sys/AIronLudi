import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('Eigene Workouts', () {
    const ftp = 250;

    test('Wiederholungen ausgeschrieben, Watt aus % FTP, Rampen, Trittfrequenz', () {
      final workout = CustomWorkout.templates().firstWhere((workout) => workout.id == 'vorlage-sweetspot');
      final trainer = workout.toTrainer(ftp: ftp);
      // Aufwärmen, 3 × (10 min + 5 min), Ausklang.
      expect(trainer.segments, hasLength(8));
      expect(trainer.totalSeconds, 600 + 3 * 900 + 600);
      expect(workout.totalSeconds, trainer.totalSeconds);
      final warmup = trainer.segments.first;
      expect((warmup.startWatts, warmup.endWatts), (125, 188));
      expect(warmup.isRamp, isTrue);
      expect(warmup.label, 'Aufwärmen');
      expect(warmup.target, '50–75 % FTP');
      final interval = trainer.segments[1];
      expect(interval.startWatts, 225);
      expect(interval.label, 'Intervall 1/3');
      expect(trainer.segments[6].label, 'Erholung 3/3');
      expect(trainer.segments.last.kind, WorkoutStepKind.cooldown);
      final vo2 = CustomWorkout.templates().firstWhere((workout) => workout.id == 'vorlage-vo2max');
      expect(vo2.toTrainer(ftp: ftp).segments[1].cadence, 95);
    });

    test('Watt fest, Pulszone mit Bereich aus der maximalen Herzfrequenz', () {
      const workout = CustomWorkout(
        id: 'x',
        title: 'Test',
        blocks: [
          CustomBlock(
            steps: [
              CustomStep(kind: WorkoutStepKind.interval, seconds: 300, target: CustomTarget.watts, value: 280),
              CustomStep(kind: WorkoutStepKind.interval, seconds: 600, target: CustomTarget.heartRateZone, value: 2),
            ],
          ),
        ],
      );
      final trainer = workout.toTrainer(ftp: ftp, maxHeartRate: 190);
      expect(trainer.segments.first.startWatts, 280);
      expect(trainer.segments.first.target, '', reason: 'Watt stehen schon in der Anzeige');
      final zone = trainer.segments.last;
      expect(zone.target, 'Zone 2');
      expect(zone.heartRate, (low: 114, high: 132));
      expect(zone.startWatts, (ftp * 0.65).round(), reason: 'Startwert aus der Mitte der Zone');
      expect(workout.toTrainer(ftp: ftp).segments.last.heartRate, isNull, reason: 'ohne HFmax kein Bereich');
    });

    test('Ziel wechseln rechnet den Wert um', () {
      const step = CustomStep(kind: WorkoutStepKind.interval, seconds: 300, value: 80, endValue: 100);
      final watts = step.withTarget(CustomTarget.watts, ftp: ftp);
      expect((watts.value, watts.endValue), (200, 250));
      expect(watts.targetLabel, '200–250 W');
      final zone = step.withTarget(CustomTarget.heartRateZone, ftp: ftp);
      expect(zone.value, 3);
      expect(zone.endValue, isNull);
      expect(zone.withTarget(CustomTarget.ftpPercent, ftp: ftp).value, 82);
    });

    test('JSON hin und zurück; Unlesbares fällt weg, Werte begrenzt', () {
      final workouts = CustomWorkout.templates();
      final json = CustomWorkout.listToJson(workouts);
      final back = CustomWorkout.listFromJson(json);
      expect(back.map((workout) => workout.title), workouts.map((workout) => workout.title));
      expect(back.first.steps, workouts.first.steps);
      expect(back.first.blocks[1].repeat, 3);
      final broken = CustomWorkout.listFromJson([
        {'id': '', 'blocks': <Object?>[]},
        'Unsinn',
        {
          'id': 'a',
          'title': ' ',
          'blocks': [
            {
              'repeat': 99,
              'steps': [
                {'kind': 'interval', 'seconds': 1, 'target': 'watts', 'value': 5000},
                {'kind': 'gibt-es-nicht', 'seconds': 60, 'target': 'watts', 'value': 100},
              ],
            },
          ],
        },
      ]);
      expect(broken, hasLength(1));
      expect(broken.single.title, 'Workout');
      expect(broken.single.blocks.single.repeat, CustomBlock.maxRepeat);
      expect(
        broken.single.steps.first,
        const CustomStep(
          kind: WorkoutStepKind.interval,
          seconds: CustomStep.minSeconds,
          target: CustomTarget.watts,
          value: 1000,
        ),
      );
    });

    test('Dauer und mittlere Leistung für die Liste', () {
      final grundlage = CustomWorkout.templates().last;
      expect(CustomWorkout.durationLabel(grundlage.totalSeconds), '1:00 h');
      expect(CustomWorkout.durationLabel(45 * 60), '45 min');
      final sweetspot = CustomWorkout.templates().first;
      // (600 · 62,5 + 1800 · 90 + 900 · 55 + 600 · 55) / 3900
      expect(sweetspot.averagePercent(), closeTo(72.3, 0.1));
      expect(sweetspot.peakPercent, 90);
    });

    test('Pulszone im ERG: erst nach einer Minute, alle 15 s um 5 W', () {
      const range = (low: 120, high: 135);
      int adjust(int offset, int secondsIn, int? heartRate) =>
          HeartRateErg.adjust(offset: offset, secondsIn: secondsIn, heartRate: heartRate, range: range);
      expect(adjust(0, 30, 150), 0, reason: 'erste Minute abwarten');
      expect(adjust(0, 60, 150), -5);
      expect(adjust(-5, 61, 150), -5, reason: 'nur alle 15 s');
      expect(adjust(-5, 75, 110), 0);
      expect(adjust(0, 90, 128), 0, reason: 'im Bereich');
      expect(adjust(0, 90, null), 0, reason: 'ohne Puls');
      expect(adjust(-150, 90, 170), -150, reason: 'höchstens 150 W');
      expect(LiveHeartRateZone.range(5, 190), (low: 171, high: 190));
    });
  });
}
