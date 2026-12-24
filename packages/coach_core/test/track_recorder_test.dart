import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Spielt eine Bewegung vor: jede Sekunde eine Messung, auf Wunsch mit Rauschen, Ausfällen und eigenem Tempo.
final class _Walk {
  _Walk(this.recorder, {this.accuracy = 5, this.noise = 0, this.doppler = true, int seed = 7})
    : _random = math.Random(seed);

  final TrackRecorder recorder;
  final double accuracy;
  final double noise;
  final bool doppler;
  final math.Random _random;
  DateTime now = DateTime.utc(2026, 12, 23, 7);
  double meters = 0;
  double altitude = 100;
  final List<TrackEvent> events = [];

  static const _perDegree = 111195.0;

  TrackFix fix({double? at, double? speed}) {
    double jitter() => noise == 0 ? 0 : (_random.nextDouble() + _random.nextDouble() - 1) * noise;
    return TrackFix(
      time: now,
      latitude: 48 + ((at ?? meters) + jitter()) / _perDegree,
      longitude: 11 + jitter() / _perDegree,
      accuracy: accuracy,
      altitude: altitude + jitter(),
      altitudeAccuracy: 4,
      speed: doppler ? speed : null,
    );
  }

  void start() => recorder.start(now, from: fix(speed: 0));

  void go(int seconds, double speed, {bool signal = true, double climb = 0}) {
    for (var second = 0; second < seconds; second++) {
      now = now.add(const Duration(seconds: 1));
      meters += speed;
      altitude += climb;
      if (signal) events.addAll(recorder.addFix(fix(speed: speed), now: now));
      events.addAll(recorder.tick(now));
    }
  }
}

void main() {
  test('Gleichmäßiger Lauf: Strecke, Zeit und Runden stimmen', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run, lapMeters: 1000))..start();
    walk.go(1000, 2.5);
    final recorder = walk.recorder;
    expect(recorder.distance, closeTo(2500, 5));
    expect(recorder.elapsed(walk.now), 1000);
    expect(recorder.laps, hasLength(2));
    expect(recorder.laps.first.meters, 1000);
    expect(recorder.laps.first.seconds, closeTo(400, 0.5));
    expect(recorder.laps.last.totalSeconds, closeTo(800, 0.5));
    expect(recorder.currentSpeed(walk.now), closeTo(2.5, 0.2));
    expect(recorder.currentLap(walk.now).number, 3);
    recorder.finish(walk.now);
    expect(recorder.samples, hasLength(1000));
    for (var index = 1; index < recorder.samples.length; index++) {
      expect(recorder.samples[index].time!.difference(recorder.samples[index - 1].time!), const Duration(seconds: 1));
      expect(recorder.samples[index].distance, greaterThanOrEqualTo(recorder.samples[index - 1].distance));
    }
  });

  test('Verrauschtes Signal verlängert die Strecke kaum, mit und ohne gemessenes Tempo', () {
    for (final doppler in [true, false]) {
      final walk = _Walk(TrackRecorder(sport: TrackSport.run), accuracy: 8, noise: 2, doppler: doppler)..start();
      walk.go(1200, 3);
      expect(walk.recorder.distance, closeTo(3600, 220), reason: 'Tempo gemessen: $doppler');
      expect(walk.recorder.elapsed(walk.now), 1200);
    }
  });

  test('Langsames Gehen bei schwachem Signal ist keine Pause', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.walk), accuracy: 25, doppler: false)..start();
    walk.go(300, 0.9);
    expect(walk.events.whereType<TrackAutoPauseEvent>(), isEmpty);
    expect(walk.recorder.distance, closeTo(270, 10));
  });

  test('Automatische Pause: Standzeit zählt nicht, danach geht es von selbst weiter', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run))..start();
    walk.go(100, 3);
    walk.go(60, 0);
    expect(walk.recorder.state, TrackState.autoPaused);
    expect(walk.recorder.elapsed(walk.now), closeTo(100, 2));
    expect(walk.recorder.currentSpeed(walk.now), 0);
    walk.go(100, 3);
    expect(walk.recorder.state, TrackState.recording);
    expect(walk.recorder.elapsed(walk.now), closeTo(200, 4));
    expect(walk.recorder.distance, closeTo(600, 8));
    expect(walk.events.whereType<TrackAutoPauseEvent>().map((event) => event.paused), [true, false]);
  });

  test('Ohne automatische Pause zählt das Stehen als Zeit ohne Strecke', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run, autoPause: false))..start();
    walk.go(100, 3);
    walk.go(60, 0);
    walk.go(100, 3);
    walk.recorder.finish(walk.now);
    expect(walk.recorder.samples, hasLength(260));
    expect(walk.recorder.distance, closeTo(600, 5));
  });

  test('Pause von Hand: Weg während der Pause zählt nicht', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.bike))..start();
    walk.go(100, 8);
    walk.recorder.pause(walk.now);
    walk.go(120, 8);
    expect(walk.recorder.elapsed(walk.now), 100);
    walk.recorder.resume(walk.now);
    walk.go(100, 8);
    walk.recorder.finish(walk.now);
    expect(walk.recorder.samples, hasLength(200));
    expect(walk.recorder.distance, closeTo(1592, 12));
    final recording = walk.recorder.recording(title: 'Radfahrt');
    expect(recording.elapsedSeconds, 320);
    expect(recording.timerSeconds, 200);
  });

  test('Tunnel: Die Strecke wird überbrückt, die Zeit läuft weiter', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.bike, lapMeters: 1000))..start();
    walk.go(60, 8);
    walk.go(90, 8, signal: false);
    expect(walk.recorder.signal(walk.now), TrackSignal.none);
    expect(walk.recorder.currentSpeed(walk.now), isNull);
    expect(walk.recorder.elapsed(walk.now), 150);
    walk.go(60, 8);
    expect(walk.recorder.distance, closeTo(1680, 12));
    expect(walk.recorder.laps, hasLength(1));
    expect(walk.recorder.laps.single.seconds, closeTo(125, 2));
  });

  test('Ein einzelner Sprung der Ortung zählt nicht', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run))..start();
    walk.go(60, 3);
    walk.now = walk.now.add(const Duration(seconds: 1));
    walk.meters += 3;
    walk.recorder.addFix(walk.fix(at: 5000, speed: 3), now: walk.now);
    walk.go(60, 3);
    expect(walk.recorder.distance, closeTo(363, 5));
  });

  test('Nach mehreren Sprüngen gilt die neue Lage, ohne den Sprung als Strecke zu zählen', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run))..start();
    walk.go(60, 3);
    walk.meters += 4000;
    walk.go(60, 3);
    expect(walk.recorder.distance, inInclusiveRange(330, 365));
    expect(walk.recorder.elapsed(walk.now), 120);
  });

  test('Ungenaue und veraltete Messungen bleiben außen vor', () {
    final recorder = TrackRecorder(sport: TrackSport.run);
    final now = DateTime.utc(2026, 12, 23, 7);
    recorder.start(now);
    recorder.addFix(
      TrackFix(time: now, latitude: 48, longitude: 11, accuracy: 65),
      now: now.add(const Duration(seconds: 1)),
    );
    expect(recorder.position, isNull);
    expect(recorder.signal(now.add(const Duration(seconds: 1))), TrackSignal.none);
    recorder.addFix(
      TrackFix(time: now.subtract(const Duration(minutes: 30)), latitude: 49, longitude: 12, accuracy: 5),
      now: now.add(const Duration(seconds: 2)),
    );
    // Die Abweichung der Uhr steht seit der ersten Messung fest: Die alte Lage liegt davor.
    recorder.addFix(
      TrackFix(time: now.add(const Duration(seconds: 3)), latitude: 48, longitude: 11, accuracy: 5),
      now: now.add(const Duration(seconds: 3)),
    );
    expect(recorder.distance, 0);
  });

  test('Start ohne Signal: Die Zeit läuft, die Lage kommt später dazu', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run));
    walk.recorder.start(walk.now);
    walk.go(30, 3, signal: false);
    walk.go(60, 3);
    walk.recorder.finish(walk.now);
    expect(walk.recorder.samples, hasLength(90));
    expect(walk.recorder.samples.first.latitude, isNull);
    expect(walk.recorder.samples.last.latitude, isNotNull);
    expect(walk.recorder.distance, closeTo(177, 4));
  });

  test('Ganz ohne Signal gehen die Sekunden nach zwei Minuten in die Aufzeichnung', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run));
    walk.recorder.start(walk.now);
    walk.go(119, 0, signal: false);
    expect(walk.recorder.samples, isEmpty);
    walk.go(1, 0, signal: false);
    expect(walk.recorder.samples, hasLength(120));
  });

  test('Höhenmeter: Rauschen zählt nicht, ein Anstieg schon', () {
    final flat = _Walk(TrackRecorder(sport: TrackSport.run), noise: 2)..start();
    flat.go(1800, 3);
    expect(flat.recorder.ascent, lessThan(8));
    final hill = _Walk(TrackRecorder(sport: TrackSport.run), noise: 1)..start();
    hill.go(600, 3, climb: 0.1);
    hill.go(600, 3, climb: -0.1);
    expect(hill.recorder.ascent, closeTo(60, 8));
    expect(hill.recorder.descent, closeTo(60, 8));
  });

  test('Runde von Hand: eigene Zählung, die Kilometer bleiben volle Kilometer', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run, lapMeters: 1000))..start();
    walk.go(100, 4);
    final manual = walk.recorder.lap(walk.now)!;
    expect(manual.lap.manual, isTrue);
    expect(manual.lap.meters, closeTo(400, 3));
    expect(walk.recorder.lap(walk.now), isNull);
    walk.go(200, 4);
    final event = walk.events.whereType<TrackLapEvent>().single;
    expect(event.lap.number, 2);
    expect(event.lap.meters, closeTo(600, 3));
    expect(event.split.meters, 1000);
    expect(event.split.seconds, closeTo(250, 1));
    expect(walk.recorder.lapMarks.map((mark) => mark.start), [0, 100, closeTo(250, 1)]);
  });

  test('Puls gilt für die Sekunden ab der Messung', () {
    final walk = _Walk(TrackRecorder(sport: TrackSport.run, lapMeters: 500))..start();
    walk.go(50, 4);
    walk.recorder.heartRate(140, walk.now);
    walk.go(50, 4);
    walk.recorder.heartRate(160, walk.now);
    walk.go(50, 4);
    walk.recorder.finish(walk.now);
    expect(walk.recorder.samples[40].heartRate, isNull);
    expect(walk.recorder.samples[80].heartRate, 140);
    expect(walk.recorder.samples.last.heartRate, 160);
    expect(walk.recorder.laps.single.averageHeartRate, closeTo(146, 3));
  });

  test('Eine nachgehende Uhr der Ortung verschiebt die Zeiten nicht', () {
    final recorder = TrackRecorder(sport: TrackSport.run);
    var now = DateTime.utc(2026, 12, 23, 7);
    recorder.start(now);
    for (var second = 1; second <= 60; second++) {
      now = now.add(const Duration(seconds: 1));
      recorder.addFix(
        TrackFix(
          time: now.subtract(const Duration(minutes: 5)),
          latitude: 48 + second * 3 / 111195,
          longitude: 11,
          accuracy: 5,
          speed: 3,
        ),
        now: now,
      );
    }
    recorder.finish(now);
    expect(recorder.samples, hasLength(60));
    expect(recorder.samples.last.time, now);
    expect(recorder.distance, closeTo(165, 10));
  });

  group('Aufzeichnung als Aktivität', () {
    RideRecording record(TrackSport sport, {double speed = 3}) {
      final walk = _Walk(TrackRecorder(sport: sport, lapMeters: sport.defaultLap))..start();
      walk.go(1000, speed);
      walk.recorder
        ..heartRate(150, walk.now)
        ..finish(walk.now);
      return walk.recorder.recording(title: sport.titleAt(DateTime(2026, 12, 23, 7)), weight: 70);
    }

    test('Eintrag für den Verlauf', () {
      final run = record(TrackSport.run);
      final activity = run.activity();
      expect(activity.name, 'Lauf am Morgen');
      expect(activity.typeKey, 'running');
      expect(activity.sport, ActivitySport.run);
      expect(RideRecording.isRide(activity.id), isTrue);
      expect(activity.distanceMeters, closeTo(3000, 6));
      expect(activity.averagePower, isNull);
      expect(activity.normalizedPower, isNull);
      expect(activity.maxSpeed, closeTo(3, 0.3));
      expect(activity.calories, closeTo(218, 3));
      expect(record(TrackSport.bike, speed: 7).activity().sport, ActivitySport.bike);
      expect(record(TrackSport.walk, speed: 1.4).activity().typeKey, 'walking');
    });

    test('FIT-Datei: Sportart, Strecke und Runden überstehen den Weg hin und zurück', () {
      for (final (sport, speed) in [(TrackSport.run, 3.0), (TrackSport.walk, 1.4), (TrackSport.bike, 7.0)]) {
        final recording = record(sport, speed: speed);
        final fit = FitDecoder.decode(recording.fit());
        expect(fit.sport, sport.fitSport);
        expect(fit.records, hasLength(1000));
        expect(fit.records.first.power, isNull);
        final back = RideRecording.fromFit(fit, title: 'Zurück')!;
        expect(back.sport, sport);
        expect(back.calories, recording.calories);
        expect(back.summary.distanceMeters, closeTo(recording.summary.distanceMeters, 1));
        expect(back.summary.averagePower, isNull);
        expect(back.laps.length, recording.laps.length);
        expect(back.typeKey, sport.typeKey);
      }
    });

    test('Dateiname nach Sportart', () {
      expect(record(TrackSport.run).fileName, startsWith('aironludi-lauf-2026-12-23-'));
    });

    test('Laufende Datei: Sportart, Gewicht und Runden bleiben nach einem Abbruch erhalten', () {
      final recording = record(TrackSport.run);
      final lines = [
        RideLogFormat.header(title: recording.title, route: true, sport: TrackSport.run, weight: 70),
        for (final (index, sample) in recording.samples.indexed) ...[
          if (index > 0 && recording.laps.any((lap) => lap.start == index)) RideLogFormat.lap(index),
          RideLogFormat.line(sample),
        ],
      ];
      final back = RideLogFormat.parse([...lines, '[17'])!;
      expect(back.sport, TrackSport.run);
      expect(back.weight, 70);
      expect(back.samples, hasLength(1000));
      expect(back.laps.map((lap) => lap.start), recording.laps.map((lap) => lap.start));
      expect(back.calories, recording.calories);
    });
  });
}
