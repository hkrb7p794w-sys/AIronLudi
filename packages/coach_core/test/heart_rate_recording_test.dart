// Puls in der Gym-Einheit (Verbesserung 20, neu in AIronLudi): zeitgewichtete Aufzeichnung, Zonen, Minutenwerte und
// das neue optionale Feld der Einheit.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

final start = DateTime.utc(2026, 12, 10, 17);

/// Ein Wert je Sekunde von [from] (Sekunden ab [start]) für [seconds] Sekunden.
void steady(HeartRateRecorder recorder, int bpm, {required int from, required int seconds}) {
  for (var second = from; second < from + seconds; second++) {
    recorder.add(bpm, start.add(Duration(seconds: second)));
  }
}

void main() {
  group('HeartRateRecorder', () {
    test('gleichmäßiger Puls: Durchschnitt, Maximum, Zeit, Minuten und Zone', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 120, from: 0, seconds: 180);
      final summary = recorder.summary(maxHeartRate: 200)!;
      expect(summary.averageBpm, 120);
      expect(summary.maximumBpm, 120);
      // 179 Abstände à 1 s plus der letzte Wert mit 1 s.
      expect(summary.seconds, 180);
      expect(summary.minutes, [120, 120, 120]);
      // 120 von 200 = 60 % → Zone 2.
      expect(summary.zoneSeconds, [0, 0, 180, 0, 0, 0]);
      expect(summary.zoneShares, [0, 1, 0, 0, 0]);
      expect(summary.maxHeartRate, 200);
    });

    test('zeitgewichtet: ein Wert gilt bis zum nächsten', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start)
        ..add(100, start)
        // Sender schickt nur alle 4 s – gilt trotzdem die ganze Zeit.
        ..add(100, start.add(const Duration(seconds: 4)));
      for (var second = 8; second <= 60; second += 4) {
        recorder.add(100, start.add(Duration(seconds: second)));
      }
      steady(recorder, 160, from: 61, seconds: 30);
      final summary = recorder.summary()!;
      // 100 bpm für 61 s, 160 bpm für 30 s → (6100 + 4800) / 91.
      expect(summary.averageBpm, (10900 / 91).round());
      expect(summary.maximumBpm, 160);
      expect(summary.seconds, 91);
    });

    test('Lücken zählen höchstens 5 s; danach weiter wie vorher', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 110, from: 0, seconds: 70);
      // 30 s nichts (Gurt abgelegt, ohne dass der Monitor es meldet): nur 5 s zählen.
      steady(recorder, 110, from: 99, seconds: 10);
      expect(recorder.summary()!.seconds, 69 + 5 + 9 + 1);
    });

    test('Pause: der letzte Wert zählt höchstens eine Sekunde, die Zeit danach gar nicht', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 130, from: 0, seconds: 60);
      expect(recorder.isMeasuring, isTrue);
      recorder.pause(start.add(const Duration(seconds: 70)));
      expect(recorder.isMeasuring, isFalse);
      expect(recorder.recorded, const Duration(seconds: 60));
      steady(recorder, 130, from: 300, seconds: 30);
      expect(recorder.summary()!.seconds, 90);
    });

    test('weniger als eine Minute Messung ergibt keine Zusammenfassung', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      expect(recorder.summary(), isNull);
      expect(recorder.isEmpty, isTrue);
      steady(recorder, 120, from: 0, seconds: 58);
      expect(recorder.summary(), isNull);
      steady(recorder, 120, from: 58, seconds: 2);
      expect(recorder.summary(), isNotNull);
    });

    test('Werte vor dem Beginn und ältere Werte werden ignoriert', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start)
        ..add(190, start.subtract(const Duration(seconds: 1)));
      steady(recorder, 120, from: 0, seconds: 60);
      recorder.add(200, start.add(const Duration(seconds: 30)));
      final summary = recorder.summary()!;
      expect(summary.maximumBpm, 120);
      expect(summary.averageBpm, 120);
    });

    test('Minutengrenze: anteilig; Minuten mit weniger als 10 s Messung bleiben leer', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 100, from: 0, seconds: 60);
      // Minute 1: nur 5 s, Minute 2: nichts, Minute 3: 60 s.
      steady(recorder, 140, from: 60, seconds: 5);
      recorder.pause(start.add(const Duration(seconds: 65)));
      steady(recorder, 120, from: 180, seconds: 60);
      final summary = recorder.summary()!;
      expect(summary.minutes, [100, null, null, 120]);
    });

    test('Wert über die Minutengrenze: zählt beiden Minuten anteilig', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 100, from: 0, seconds: 58);
      // 130 bpm von 58 s bis 62 s: je 2 s in Minute 0 und Minute 1.
      recorder.add(130, start.add(const Duration(seconds: 58)));
      steady(recorder, 160, from: 62, seconds: 60);
      final summary = recorder.summary()!;
      // Minute 0: (100 × 58 + 130 × 2) / 60; Minute 1: (130 × 2 + 160 × 58) / 60; Minute 2: nur 2 s → leer.
      expect(summary.minutes, [(6060 / 60).round(), (9540 / 60).round(), null]);
      expect(summary.seconds, 122);
    });

    test('Zonen: Zeit unter Zone 1 getrennt, Anteile nur über Zone 1–5', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      // HFmax 200: 90 bpm = 45 % (unter Zone 1), 130 = 65 % (Zone 2), 170 = 85 % (Zone 4).
      steady(recorder, 90, from: 0, seconds: 60);
      steady(recorder, 130, from: 60, seconds: 90);
      steady(recorder, 170, from: 150, seconds: 30);
      final summary = recorder.summary(maxHeartRate: 200)!;
      expect(summary.zoneSeconds, [60, 0, 90, 0, 30, 0]);
      expect(summary.belowZoneSeconds, 60);
      expect(summary.zoneShares, [0, 0.75, 0, 0.25, 0]);
    });

    test('ohne maximale Herzfrequenz keine Zonen', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 120, from: 0, seconds: 90);
      for (final max in [null, 0]) {
        final summary = recorder.summary(maxHeartRate: max)!;
        expect(summary.zoneSeconds, isEmpty);
        expect(summary.zoneShares, isNull);
        expect(summary.belowZoneSeconds, 0);
        expect(summary.maxHeartRate, isNull);
      }
    });

    test('summary ändert den Zwischenstand nicht', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 120, from: 0, seconds: 90);
      expect(recorder.summary(), recorder.summary());
      steady(recorder, 120, from: 90, seconds: 30);
      expect(recorder.summary()!.seconds, 120);
    });

    test('Zwischenstand: JSON hin und zurück ergibt dieselbe Zusammenfassung', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 110, from: 0, seconds: 50);
      steady(recorder, 150, from: 50, seconds: 70);
      recorder.pause(start.add(const Duration(seconds: 120)));
      final restored = HeartRateRecorder.fromJson(recorder.toJson())!;
      expect(restored.sessionId, 'a');
      expect(restored.start, start);
      expect(restored.isMeasuring, isFalse);
      expect(restored.summary(maxHeartRate: 190), recorder.summary(maxHeartRate: 190));
    });

    test('Zwischenstand: der letzte Wert wird nicht gesichert', () {
      final recorder = HeartRateRecorder(sessionId: 'a', start: start);
      steady(recorder, 120, from: 0, seconds: 61);
      final restored = HeartRateRecorder.fromJson(recorder.toJson())!;
      expect(restored.recorded, const Duration(seconds: 60));
      expect(restored.summary()!.seconds, 60);
    });

    test('Zwischenstand: unlesbar ergibt null', () {
      expect(HeartRateRecorder.fromJson(null), isNull);
      expect(HeartRateRecorder.fromJson({'sessionId': 'a'}), isNull);
      final json = HeartRateRecorder(sessionId: 'a', start: start).toJson()
        ..['byBpm'] = [
          [120, 'x'],
        ];
      expect(HeartRateRecorder.fromJson(json), isNull);
    });
  });

  group('HeartRateSummary', () {
    const summary = HeartRateSummary(
      averageBpm: 128,
      maximumBpm: 171,
      seconds: 2710,
      maxHeartRate: 185,
      zoneSeconds: [600, 900, 700, 400, 100, 10],
      minutes: [110, null, 140],
    );

    test('JSON hin und zurück', () {
      expect(HeartRateSummary.fromJson(summary.toJson()), summary);
      const bare = HeartRateSummary(averageBpm: 120, maximumBpm: 150, seconds: 600);
      expect(bare.toJson(), {'averageBpm': 120, 'maximumBpm': 150, 'seconds': 600});
      expect(HeartRateSummary.fromJson(bare.toJson()), bare);
    });

    test('unlesbar: ohne Pflichtfelder null, kaputte Zonen und Minuten fallen weg', () {
      expect(HeartRateSummary.fromJson('x'), isNull);
      expect(HeartRateSummary.fromJson({'averageBpm': 120, 'maximumBpm': 150}), isNull);
      final read = HeartRateSummary.fromJson({
        ...summary.toJson(),
        'zoneSeconds': [1, 2, 3],
        'minutes': ['x'],
      })!;
      expect(read.zoneSeconds, isEmpty);
      expect(read.maxHeartRate, isNull);
      expect(read.minutes, isEmpty);
    });

    test('Minutenwerte für Health: Mitte der Minute, Lücken ausgelassen', () {
      expect(summary.samples(start), [
        (at: start.add(const Duration(seconds: 30)), bpm: 110),
        (at: start.add(const Duration(minutes: 2, seconds: 30)), bpm: 140),
      ]);
    });
  });

  group('GymSession.heartRate', () {
    GymSession session({HeartRateSummary? heartRate}) => GymSession(
      id: '6C0F4F0E-2D47-4E0B-9B1C-6E4F2A7C1D11',
      workoutKey: 'push',
      title: 'Push',
      start: start,
      end: start.add(const Duration(minutes: 50)),
      exercises: [],
      heartRate: heartRate,
    );
    const heartRate = HeartRateSummary(averageBpm: 118, maximumBpm: 162, seconds: 2900, minutes: [100, 120]);

    test('wird mit der Einheit gespeichert, kopiert und verglichen', () {
      final withPulse = session(heartRate: heartRate);
      expect(withPulse.toJson()['heartRate'], heartRate.toJson());
      expect(GymSession.fromJson(withPulse.toJson()), withPulse);
      expect(withPulse.copy().heartRate, heartRate);
      expect(withPulse == session(), isFalse);
    });

    test('ältere Einheiten ohne Feld bleiben wie sie sind', () {
      final plain = session();
      expect(plain.toJson().containsKey('heartRate'), isFalse);
      expect(GymSession.fromJson(plain.toJson())!.heartRate, isNull);
    });

    test('unlesbarer Puls: Einheit bleibt lesbar, nur ohne Puls', () {
      final json = session().toJson()..['heartRate'] = {'averageBpm': 'viel'};
      final read = GymSession.fromJson(json)!;
      expect(read.title, 'Push');
      expect(read.heartRate, isNull);
    });
  });
}
