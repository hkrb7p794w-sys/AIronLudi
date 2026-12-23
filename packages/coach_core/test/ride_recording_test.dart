import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Alle Datennachrichten einer FIT-Datei als (globale Nummer, Feldnummer → Rohwert), nur Little Endian und Zahlen bis
/// 4 Byte – genug für die Prüfung der eigenen Dateien.
List<(int, Map<int, int>)> _messages(Uint8List data) {
  final messages = <(int, Map<int, int>)>[];
  final definitions = <int, (int, List<(int, int)>)>{};
  var position = data[0];
  final end = data.length - 2;
  while (position < end) {
    final header = data[position++];
    final local = header & 0x0F;
    if (header & 0x40 != 0) {
      final global = data[position + 2] | data[position + 3] << 8;
      final count = data[position + 4];
      position += 5;
      definitions[local] = (
        global,
        [for (var index = 0; index < count; index++) (data[position + index * 3], data[position + index * 3 + 1])],
      );
      position += count * 3;
      continue;
    }
    final (global, fields) = definitions[local]!;
    final values = <int, int>{};
    for (final (number, size) in fields) {
      var value = 0;
      for (var index = 0; index < size && index < 4; index++) {
        value |= data[position + index] << (8 * index);
      }
      values[number] = value;
      position += size;
    }
    messages.add((global, values));
  }
  return messages;
}

/// [seconds] Sekunden mit [watts] W ab [start]; mit [pauseAfter] eine Pause von [pauseSeconds] s nach dieser Sekunde.
List<RideSample> _ride({
  required DateTime start,
  int seconds = 120,
  int watts = 200,
  int? pauseAfter,
  int pauseSeconds = 60,
  bool position = false,
}) {
  final samples = <RideSample>[];
  var clock = start;
  for (var second = 0; second < seconds; second++) {
    clock = clock.add(const Duration(seconds: 1));
    if (pauseAfter != null && second == pauseAfter) clock = clock.add(Duration(seconds: pauseSeconds));
    samples.add(
      RideSample(
        power: watts,
        cadence: 90,
        heartRate: second < 10 ? null : 140,
        speed: 10,
        distance: (second + 1) * 10.0,
        time: clock,
        latitude: position ? 49.2 + second * 0.0001 : null,
        longitude: position ? 11.1 : null,
        altitude: position ? 350 + second * 0.5 : null,
      ),
    );
  }
  return samples;
}

void main() {
  final start = DateTime.utc(2026, 12, 13, 17);

  test('FIT: ein Messpunkt je Sekunde, Pause als Stopp/Start, Sitzung als Indoor-Radfahren', () {
    final recording = RideRecording(
      title: 'Freie Fahrt',
      samples: _ride(start: start, pauseAfter: 60),
      ftp: 250,
    );
    expect(recording.timerSeconds, 120);
    expect(recording.elapsedSeconds, 180, reason: 'mit einer Minute Pause');
    expect(recording.start, start);

    final data = recording.fit();
    final decoded = FitDecoder.decode(data);
    expect(decoded.records, hasLength(120));
    final first = decoded.records.first;
    expect(first.timestamp, FitEncoder.timestamp(start) + 1);
    expect(first.power, 200);
    expect(first.cadence, 90);
    expect(first.heartRate, isNull, reason: 'noch kein Puls');
    expect(first.speed, 10);
    expect(first.distance, 10);
    expect(first.latitude, isNull, reason: 'freie Fahrt ohne Position');
    expect(decoded.records[60].timestamp - decoded.records[59].timestamp, 61);
    expect(decoded.records.last.heartRate, 140);

    final messages = _messages(data);
    final events = [
      for (final (global, values) in messages)
        if (global == 21) values[1],
    ];
    expect(events, [0, 4, 0, 4], reason: 'Start, Stopp vor der Pause, Start danach, Stopp am Ende');
    final session = messages.singleWhere((message) => message.$1 == 18).$2;
    expect(session[5], RideRecording.fitSportCycling);
    expect(session[6], RideRecording.fitIndoorCycling);
    expect(session[7], 180000);
    expect(session[8], 120000);
    expect(session[9], 120000, reason: '1,2 km in Zentimetern');
    expect(session[20], 200);
    expect(session[34], 200);
    expect(session[36], 800, reason: 'IF 0,8 × 1000');
    expect(session[45], 250);
    expect(messages.where((message) => message.$1 == 34), hasLength(1));
    expect(messages.first.$1, 0, reason: 'Datei-Kennung zuerst');
  });

  test('Sprung zu Freunden: der Höhenunterschied dazwischen zählt nicht', () {
    RideSample sample(int second, double latitude, double altitude) => RideSample(
      distance: second * 8.0,
      time: start.add(Duration(seconds: second)),
      latitude: latitude,
      longitude: 8,
      altitude: altitude,
    );
    final recording = RideRecording(
      title: 'Sprung',
      samples: [sample(1, 50, 100), sample(2, 50.00007, 101), sample(3, 50.02, 180), sample(4, 50.02007, 182)],
      route: true,
    );
    expect(recording.elevationGain, 3);
    expect(recording.elevationLoss, 0);
    expect(recording.summary.distanceMeters, 32);
  });

  test('FIT: Strecke mit Position und Höhe als virtuelle Radfahrt', () {
    final recording = RideRecording(
      title: 'Challenge Roth',
      samples: _ride(start: start, position: true),
      route: true,
    );
    final decoded = FitDecoder.decode(recording.fit());
    expect(decoded.records.first.latitude, closeTo(49.2, 1e-6));
    expect(decoded.records.first.longitude, closeTo(11.1, 1e-6));
    expect(decoded.records.first.altitude, closeTo(350, 0.2));
    expect(recording.elevationGain, closeTo(59.5, 1e-9));
    final session = _messages(recording.fit()).singleWhere((message) => message.$1 == 18).$2;
    expect(session[6], RideRecording.fitVirtualActivity);
    expect(session[22], 60, reason: 'Höhenmeter gerundet');
    expect(session.containsKey(3), isTrue, reason: 'Startposition');
    expect(session.containsKey(36), isFalse, reason: 'ohne FTP keine Intensität');
  });

  test('Runden aus den Abschnitten der Einheit', () {
    const workout = TrainerWorkout(
      title: 'Schwelle',
      segments: [
        TrainerSegment(seconds: 30, startWatts: 120, kind: WorkoutStepKind.warmup),
        TrainerSegment(seconds: 60, startWatts: 250, kind: WorkoutStepKind.interval),
        TrainerSegment(seconds: 60, startWatts: 100, kind: WorkoutStepKind.cooldown),
      ],
    );
    final marks = RideRecording.workoutLaps(workout);
    expect([for (final mark in marks) mark.start], [0, 30, 90]);
    // Nach 120 s abgebrochen: die dritte Runde ist nur 30 s lang.
    final recording = RideRecording(
      title: 'Schwelle',
      samples: _ride(start: start),
      laps: marks,
    );
    expect(recording.laps, hasLength(3));
    final laps = FitDecoder.decode(recording.fit()).laps;
    expect([for (final lap in laps) lap.timerSeconds], [30, 60, 30]);
    expect(
      [for (final lap in laps) lap.intensity],
      [FitLapIntensity.warmup, FitLapIntensity.active, FitLapIntensity.cooldown],
    );
    expect(laps[1].distanceMeters, 600);
    expect(laps[1].averagePower, 200);
    // Abschnitte hinter dem Ende der Fahrt entfallen.
    final short = RideRecording(
      title: 'Schwelle',
      samples: _ride(start: start, seconds: 60),
      laps: marks,
    );
    expect(short.laps, hasLength(2));
  });

  test('Eintrag für den Verlauf: Rad, nachgetragener Bereich, TSS als Belastung', () {
    // Eine Stunde mit 200 W bei FTP 200: IF 1, TSS 100.
    final recording = RideRecording(
      title: 'Freie Fahrt',
      samples: _ride(start: start, seconds: 3600),
      ftp: 200,
    );
    expect(recording.trainingStress, closeTo(100, 1e-9));
    final activity = recording.activity();
    expect(ManualActivity.isManual(activity.id), isTrue);
    expect(activity.sport, ActivitySport.bike);
    expect(activity.typeKey, 'indoor_cycling');
    expect(activity.durationSeconds, 3600);
    expect(activity.distanceMeters, 36000);
    expect(activity.averagePower, 200);
    expect(activity.trainingLoad, 100);
    expect(activity.calories, 720, reason: '200 W × 3600 s = 720 kJ ≈ 720 kcal');
    expect(activity.averageHeartRate, 140);
    expect(activity.elevationGain, isNull);
    expect(activity.startLocal, startsWith('2026-12-13'));
    expect(
      RideRecording(
        title: 'Roth',
        samples: _ride(start: start, position: true),
        route: true,
      ).activity().typeKey,
      'virtual_ride',
    );
    // Dieselbe Fahrt behält ihre Kennung (erneut speichern verdoppelt nichts), eine andere in derselben Minute nicht.
    expect(recording.activity().id, activity.id);
    expect(RideRecording.isRide(activity.id), isTrue);
    final later = RideRecording(
      title: 'Freie Fahrt',
      samples: _ride(start: start.add(const Duration(seconds: 2)), seconds: 60),
    );
    expect(later.activity().id, isNot(activity.id));
  });

  test('Unter einer Minute nicht speichern', () {
    expect(
      RideRecording(
        title: 'Kurz',
        samples: _ride(start: start, seconds: 59),
      ).isWorthSaving,
      isFalse,
    );
    expect(
      RideRecording(
        title: 'Kurz',
        samples: _ride(start: start, seconds: 60),
      ).isWorthSaving,
      isTrue,
    );
    expect(RideRecording(title: 'Ohne Uhrzeit', samples: const [RideSample(power: 100)]).samples, isEmpty);
  });
}
