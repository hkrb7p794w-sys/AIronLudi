// Geführte Einheiten, Zielpace, Fortsetzen und Auswertung der Aufzeichnung (Vergleich mit anderen Lauf-Apps, 23.12.2026).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

final _start = DateTime(2026, 12, 23, 8);

/// Gleichmäßige Bewegung: je Sekunde [speed] Meter nach Norden.
TrackRecorder _run(TrackRecorder recorder, {required int from, required int seconds, double speed = 2.5}) {
  for (var second = from + 1; second <= from + seconds; second++) {
    final now = _start.add(Duration(seconds: second));
    final point = Geo.destination(const GeoPoint(52.52, 13.405), 0, second * speed);
    recorder.addFix(
      TrackFix(
        time: now,
        latitude: point.latitude,
        longitude: point.longitude,
        accuracy: 5,
        altitude: 40,
        speed: speed,
      ),
      now: now,
    );
  }
  return recorder;
}

List<RideSample> _samples(int count, double Function(int second) distance, {double Function(double meters)? height}) =>
    [
      for (var second = 1; second <= count; second++)
        RideSample(
          time: _start.add(Duration(seconds: second)),
          distance: distance(second),
          altitude: height?.call(distance(second)),
        ),
    ];

void main() {
  group('Einheit aus dem Plan', () {
    TrackWorkout? plan(String text) =>
        TrackWorkout.ofPlan(GarminWorkout.plan(name: 'Lauf', sport: WorkoutSport.run, text: text));

    test('Wiederholungen mit Zielpace und Erholung', () {
      final workout = plan('4×2 km @ 4:20 /km, 90 s Trab')!;
      expect(workout.steps, hasLength(10));
      expect(workout.steps.first.kind, WorkoutStepKind.warmup);
      final work = workout.steps[1];
      expect(work.meters, 2000);
      expect(work.name, 'Intervall 1 von 4');
      expect(work.pace, TrackPace.perKilometer(260));
      expect(workout.steps[2].seconds, 90);
      expect(workout.steps[2].pace, isNull);
      expect(workout.steps[7].name, 'Intervall 4 von 4');
      expect(workout.summary, contains('4 × 2 km'));
    });

    test('Ohne zählbare Angabe keine Einheit', () => expect(plan('Nach Gefühl'), isNull));

    test('Pace nur, wenn sie den ganzen Schritt meint', () {
      expect(TrackPace.parse('50 min locker, letzte 10 min @ 4:20 /km'), isNull);
      expect(TrackPace.parse('2 km @ 4:20 /km, dann 1 km @ 4:00 /km'), isNull);
      expect(TrackPace.parse('Zone 2'), isNull);
      final range = TrackPace.parse('1 km @ 3:57–4:02 /km')!;
      expect(range.fastest, closeTo(1000 / 229, 1e-9));
      expect(range.slowest, closeTo(1000 / 250, 1e-9));
    });

    test('Adaptiver Ausdauerplan: Schritte mit Pace-Zielen, Schwimmen nicht', () {
      EnduranceWorkout build(EnduranceSport sport) => EnduranceWorkouts.build(
        sport: sport,
        type: EnduranceWorkoutType.threshold,
        minutes: 50,
        thresholds: const AthleteThresholds(runThresholdPace: 270),
      );
      final workout = TrackWorkout.ofEndurance(build(EnduranceSport.run))!;
      final work = workout.steps.where((step) => step.kind == WorkoutStepKind.interval).toList();
      expect(work.length, greaterThan(1));
      expect(work.first.pace, isNotNull);
      expect(work.first.pace!.slowest, lessThan(work.first.pace!.fastest));
      expect(workout.steps.first.pace, isNull);
      expect(TrackWorkout.ofEndurance(build(EnduranceSport.swim)), isNull);
    });
  });

  test('Eigene Intervalle: Erholung nur dazwischen, bleiben gespeichert', () {
    const intervals = TrackIntervals(count: 3, workMeters: 400, restSeconds: 60, warmupMinutes: 0, pace: 270);
    final workout = intervals.workout(TrackSport.run);
    expect(workout.name, '3 × 400 m');
    expect(workout.steps.map((step) => step.kind.name), [
      'interval', 'recovery', 'interval', 'recovery', 'interval', 'cooldown', //
    ]);
    expect(intervals.workout(TrackSport.bike).steps.first.pace, isNull);
    final settings = TrackSettings.fromJson(
      const TrackSettings(intervals: intervals, countdown: false, showsMap: false).toJson(),
    );
    expect(settings.intervals.toJson(), intervals.toJson());
    expect(settings.countdown, isFalse);
    expect(settings.showsMap, isFalse);
    // Unbekanntes fällt auf die Vorgabe zurück.
    expect(TrackIntervals.fromJson({'count': 900, 'meters': 7, 'pace': 1}).toJson(), {
      ...const TrackIntervals().toJson(),
      'count': TrackIntervals.maxCount,
    });
  });

  test('Ablauf: Wechsel nach Strecke und Zeit, Countdown, Ergebnis und Ende', () {
    final runner = TrackWorkoutRunner(
      const TrackIntervals(
        count: 2,
        workMeters: 1000,
        restSeconds: 60,
        warmupMinutes: 0,
        cooldownMinutes: 0,
        pace: 300,
      ).workout(TrackSport.run),
    );
    expect(runner.announce(TrackSport.run).speech, startsWith('Intervall 1 von 2: 1 Kilometer. Ziel Pace 5 Minuten'));
    expect(runner.remaining(seconds: 100, meters: 355), 'noch 650 m');
    expect(runner.isDue(seconds: 299, meters: 999), isFalse);
    expect(runner.cues(seconds: 245, meters: 820).single.speech, 'Noch 200 Meter.');
    expect(runner.cues(seconds: 246, meters: 824), isEmpty);
    expect(runner.isDue(seconds: 300, meters: 1000), isTrue);
    runner.advance(seconds: 300, meters: 1001);
    const lap = TrackLap(number: 1, meters: 1000, seconds: 300, totalMeters: 1000, totalSeconds: 300);
    expect(
      runner.announce(TrackSport.run, finished: lap).speech,
      'Geschafft in 5 Minuten, Pace 5 Minuten. Erholung: 1 Minute.',
    );
    expect(runner.remaining(seconds: 330, meters: 1050), 'noch 0:30');
    expect([357, 358, 359].map((second) => runner.cues(seconds: second, meters: 1100).single.tone), [
      CueTone.countdown, CueTone.countdown, CueTone.countdown, //
    ]);
    expect(runner.isDue(seconds: 360, meters: 1100), isTrue);
    runner
      ..advance(seconds: 360, meters: 1100)
      ..advance(seconds: 660, meters: 2100);
    expect(runner.isDone, isTrue);
    expect(runner.announce(TrackSport.run).tone, CueTone.done);
    expect(runner.isDue(seconds: 900, meters: 5000), isFalse);
  });

  test('Zielpace: erst nach Eingewöhnung, mit Geduld und höchstens jede Minute', () {
    final guard = TrackPaceGuard();
    final target = TrackPace.perKilometer(300);
    final said = <int, String>{
      for (var second = 0; second <= 150; second++)
        if (guard.update(target: target, speed: 1000 / 340, seconds: second) case final cue?) second: cue.speech!,
    };
    expect(said.keys, [37, 97]);
    expect(said[37], 'Etwas schneller. Pace 5 Minuten 40 Sekunden.');
    // Innerhalb des Spielraums bleibt es still.
    final calm = TrackPaceGuard();
    for (var second = 0; second <= 150; second++) {
      expect(calm.update(target: target, speed: 1000 / 306, seconds: second), isNull);
    }
    expect(TrackPaceGuard.side(target, 1000 / 280), 1);
  });

  test('Fortsetzen: aus dem Zwischenstand weiter mit denselben Runden und ohne Strecke aus der Lücke', () {
    final before = TrackRecorder(sport: TrackSport.run, lapMeters: 1000)..start(_start);
    _run(before, from: 0, seconds: 500);
    final lines = [
      RideLogFormat.header(title: 'Lauf', route: true, sport: TrackSport.run, routeID: 'r1'),
      for (final sample in before.samples) RideLogFormat.line(sample),
      for (final mark in before.lapMarks.skip(1)) RideLogFormat.lap(mark.start, kind: mark.kind),
    ];
    expect(RideLogFormat.routeID(lines.first), 'r1');
    final after = TrackRecorder.restore(RideLogFormat.parse(lines)!, sport: TrackSport.run, lapMeters: 1000);
    expect(after.state, TrackState.paused);
    expect(after.distance, closeTo(before.distance, 6));
    expect(after.laps, hasLength(1));
    expect(after.laps.single.manual, isFalse);
    expect(after.laps.single.meters, 1000);
    expect(after.laps.single.seconds, closeTo(before.laps.single.seconds, 1));

    // Zehn Minuten später geht es woanders weiter.
    after.resume(_start.add(const Duration(seconds: 1100)));
    _run(after, from: 1100, seconds: 320);
    expect(after.distance, closeTo(1250 + 800, 15));
    expect(after.laps, hasLength(2));
    expect(after.laps.last.totalMeters, 2000);
    expect(after.recording(title: 'Lauf').elapsedSeconds, greaterThan(1400));
  });

  test('Versehentlich beendet: weiter, die Zeit dazwischen ist Pause', () {
    final recorder = TrackRecorder(sport: TrackSport.run, lapMeters: 1000)..start(_start);
    _run(recorder, from: 0, seconds: 100);
    recorder.finish(_start.add(const Duration(seconds: 100)));
    final meters = recorder.distance;
    recorder.reopen(_start.add(const Duration(seconds: 200)));
    expect(recorder.state, TrackState.recording);
    _run(recorder, from: 200, seconds: 100);
    expect(recorder.samples.length, closeTo(200, 2));
    expect(recorder.distance, closeTo(meters + 250, 10));
  });

  group('Auswertung', () {
    test('Schnellster Kilometer liegt irgendwo; Pausen zählen mit', () {
      // 1000 m in 400 s, 1000 m in 250 s, 1000 m in 400 s.
      double distance(int second) => switch (second) {
        <= 400 => second * 2.5,
        <= 650 => 1000 + (second - 400) * 4,
        _ => 2000 + (second - 650) * 2.5,
      };
      final samples = _samples(1050, distance);
      expect(TrackAnalysis.fastest(samples, 1000), closeTo(250, 1));
      expect(TrackAnalysis.bests(samples, TrackSport.run).map((best) => best.label), ['1 km']);
      final paused = [
        for (final sample in samples)
          RideSample(
            time: sample.distance > 1500 ? sample.time!.add(const Duration(minutes: 5)) : sample.time,
            distance: sample.distance,
          ),
      ];
      expect(TrackAnalysis.fastest(paused, 1000), greaterThan(300));
      expect(TrackAnalysis.fastest(samples, 5000), isNull);
    });

    test('Bergauf entspricht flach einem höheren Tempo; auf flacher Strecke und dem Rad kein Vergleich', () {
      final uphill = _samples(1000, (second) => second * 2.5, height: (meters) => 100 + meters * 0.05);
      final speed = TrackAnalysis.flatSpeed(uphill, TrackSport.run, ascent: 125)!;
      expect(speed, greaterThan(2.5 * 1.2));
      expect(speed, lessThan(2.5 * 1.4));
      expect(TrackAnalysis.flatSpeed(uphill, TrackSport.bike, ascent: 125), isNull);
      expect(TrackAnalysis.flatSpeed(uphill, TrackSport.run, ascent: 5), isNull);
    });
  });
}
