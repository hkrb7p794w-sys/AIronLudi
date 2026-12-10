import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// HRV-Messung am Morgen mit Pulssender (Verbesserung 23).
void main() {
  final start = DateTime(2026, 12, 11, 7);
  DateTime at(num seconds) => start.add(Duration(milliseconds: (seconds * 1000).round()));

  /// Gleichmäßige Folge: abwechselnd [base] ± [swing] ms (RMSSD = 2 × swing), je Benachrichtigung ein Intervall.
  void feed(HrvRecorder recorder, {required double base, required double swing, double from = 0, double to = 120}) {
    var time = from;
    var index = 0;
    while (time < to) {
      final interval = index.isEven ? base + swing : base - swing;
      time += interval / 1000;
      recorder.add([interval], at: at(time));
      index += 1;
    }
  }

  group('HrvRecorder', () {
    test('Phasen: 60 s einpendeln, 60 s messen, Fortschritt und Restzeit', () {
      final recorder = HrvRecorder(start: start);
      expect(recorder.phase(at(0)), HrvPhase.settling);
      expect(recorder.phase(at(59.9)), HrvPhase.settling);
      expect(recorder.phase(at(60)), HrvPhase.measuring);
      expect(recorder.phase(at(120)), HrvPhase.done);
      expect(recorder.progress(at(30)), 0.25);
      expect(recorder.progress(at(200)), 1);
      expect(recorder.remaining(at(90)), const Duration(seconds: 30));
      expect(recorder.remaining(at(130)), Duration.zero);
    });

    test('RMSSD einer gleichmäßigen Folge, mittlerer Puls; Einpendeln zählt nicht', () {
      final recorder = HrvRecorder(start: start);
      // Beim Einpendeln unruhiger (zählt nicht), danach 1000 ± 25 ms: Differenzen ±50 → RMSSD 50, 60 bpm.
      feed(recorder, base: 1000, swing: 60, to: 58.5);
      feed(recorder, base: 1000, swing: 25, from: 60);
      final result = recorder.finish(at: at(120));
      expect(result.problem, isNull);
      final measurement = result.measurement!;
      expect(measurement.rmssd, 50);
      expect(measurement.heartRate, 60);
      expect(measurement.intervals, inInclusiveRange(59, 61));
      expect(measurement.artifactShare, 0);
      expect(measurement.at, at(120));
      expect(measurement.day, CalendarDay(2026, 12, 11));
    });

    test('Extraschlag: kurzer und langer Schlag fallen weg, der nächste normale zählt wieder', () {
      final recorder = HrvRecorder(start: start, settle: Duration.zero, measure: const Duration(seconds: 100));
      final intervals = <double>[];
      for (var i = 0; i < 80; i++) {
        intervals.add(i.isEven ? 1010 : 990);
      }
      // Bei Index 40: Extraschlag (600) mit Pause (1400).
      intervals.insertAll(40, [600, 1400]);
      var time = 0.0;
      for (final interval in intervals) {
        time += interval / 1000;
        recorder.add([interval], at: at(time));
      }
      final measurement = recorder.finish(at: at(time)).measurement!;
      // Nur Differenzen zwischen direkt aufeinanderfolgenden normalen Schlägen: alle ±20 → RMSSD 20.
      expect(measurement.rmssd, 20);
      expect(measurement.intervals, 80);
      expect(measurement.artifactShare, closeTo(2 / 82, 0.001));
    });

    test('Werte außerhalb 300–2000 ms fallen weg; nach fünf Abweichungen gilt der neue Puls', () {
      final recorder = HrvRecorder(start: start, settle: Duration.zero, measure: const Duration(seconds: 200))
        ..add([250, 2500], at: at(1));
      expect(recorder.hasIntervals, isTrue);
      // Erst 1000 ms, dann dauerhaft 700 ms (Puls steigt beim Aufstehen): fünf verworfen, danach gültig.
      recorder.add([for (var i = 0; i < 10; i++) 1000], at: at(10));
      recorder.add([for (var i = 0; i < 50; i++) 700], at: at(50));
      final measurement = recorder.finish(at: at(60)).measurement!;
      expect(measurement.intervals, 10 + 45);
      expect(measurement.rmssd, 0);
      expect(measurement.artifactShare, closeTo(7 / 62, 0.001));
    });

    test('Fehlschläge: keine RR-Intervalle, zu wenige, zu unruhig', () {
      final none = HrvRecorder(start: start)..add(const [], at: at(70));
      expect(none.finish(at: at(120)).problem, HrvProblem.noIntervals);

      final few = HrvRecorder(start: start);
      feed(few, base: 1000, swing: 20, from: 60, to: 90);
      expect(few.finish(at: at(120)).problem, HrvProblem.tooFew);

      final unsteady = HrvRecorder(start: start, settle: Duration.zero);
      final random = math.Random(1);
      var time = 0.0;
      for (var i = 0; i < 100; i++) {
        // Jedes dritte Intervall springt um 40 %.
        final interval = i % 3 == 2 ? 1400.0 : 1000.0 + random.nextInt(10);
        time += interval / 1000;
        unsteady.add([interval], at: at(time));
      }
      expect(unsteady.finish(at: at(time)).problem, HrvProblem.unsteady);
    });

    test('vor dem Start und nach dem Ende zählt nichts', () {
      final recorder = HrvRecorder(start: start)
        ..add([1000], at: start.subtract(const Duration(seconds: 1)))
        ..add([1000], at: at(121));
      expect(recorder.hasIntervals, isFalse);
    });
  });

  group('HrvMeasurement JSON', () {
    final measurement = HrvMeasurement(at: at(120), rmssd: 48.3, heartRate: 58, intervals: 61, artifactShare: 0.016);

    test('hin und zurück', () {
      expect(HrvMeasurement.fromJson(measurement.toJson()), measurement);
      expect(HrvMeasurement.fromJson(measurement.toJson()).hashCode, measurement.hashCode);
    });

    test('unplausibel oder unvollständig → null', () {
      expect(HrvMeasurement.fromJson({...measurement.toJson(), 'rmssd': 0}), isNull);
      expect(HrvMeasurement.fromJson({...measurement.toJson(), 'heartRate': 10}), isNull);
      expect(HrvMeasurement.fromJson({...measurement.toJson(), 'artifactShare': 2}), isNull);
      expect(HrvMeasurement.fromJson({...measurement.toJson(), 'at': 'gestern'}), isNull);
      expect(HrvMeasurement.fromJson({'rmssd': 40}), isNull);
      expect(HrvMeasurement.fromJson('40'), isNull);
    });
  });

  group('HrvMeasurementLog', () {
    HrvMeasurement on(int day, double rmssd, {int hour = 7}) =>
        HrvMeasurement(at: DateTime(2026, 12, day, hour), rmssd: rmssd, heartRate: 55, intervals: 60, artifactShare: 0);

    test('eine Messung je Tag (die neueste), sortiert, JSON tolerant', () {
      final log = HrvMeasurementLog().adding(on(3, 50)).adding(on(1, 40)).adding(on(3, 55, hour: 8));
      expect([for (final entry in log.entries) entry.rmssd], [40, 55]);
      expect(log.on(CalendarDay(2026, 12, 3))?.rmssd, 55);
      expect(log.latest?.rmssd, 55);
      final json = [...log.toJson(), 'kaputt'];
      expect(HrvMeasurementLog.fromJson(json).entries, log.entries);
      expect(HrvMeasurementLog.fromJson(null).entries, isEmpty);
    });

    test('höchstens 120 Tage', () {
      var log = HrvMeasurementLog();
      final first = DateTime(2026, 1, 1, 7);
      for (var i = 0; i < 130; i++) {
        final measurement = HrvMeasurement(
          at: first.add(Duration(days: i)),
          rmssd: 50,
          heartRate: 55,
          intervals: 60,
          artifactShare: 0,
        );
        log = log.adding(measurement);
      }
      expect(log.entries, hasLength(HrvMeasurementLog.limit));
      expect(log.entries.first.day, CalendarDay.fromDate(first.add(const Duration(days: 10))));
    });
  });

  group('HrvComparison', () {
    HrvMeasurement on(int day, double rmssd) =>
        HrvMeasurement(at: DateTime(2026, 12, day, 7), rmssd: rmssd, heartRate: 55, intervals: 60, artifactShare: 0);
    final history = [
      for (final (day, value) in [(1, 45.0), (2, 50.0), (3, 55.0), (4, 48.0), (5, 52.0)]) on(day, value),
    ];

    test('erst ab fünf früheren Messungen', () {
      expect(HrvComparison.of(on(6, 50), history.sublist(1)), isNull);
      expect(HrvComparison.of(on(6, 50), history), isNotNull);
    });

    test('unter, im und über dem üblichen Bereich (Mittel ± 1 SD von ln RMSSD)', () {
      final usual = HrvComparison.of(on(6, 50), history)!;
      expect(usual.standing, HrvStanding.usual);
      expect(usual.usual, closeTo(49.9, 0.2));
      expect(usual.low, lessThan(usual.usual));
      expect(usual.high, greaterThan(usual.usual));
      expect(HrvComparison.of(on(6, 38), history)!.standing, HrvStanding.below);
      expect(HrvComparison.of(on(6, 62), history)!.standing, HrvStanding.above);
    });

    test('nur frühere Tage im Fenster zählen (nicht der Tag selbst, nichts älter als 30 Tage)', () {
      final old = [for (var day = 1; day <= 5; day++) on(day, 50)];
      final later = HrvMeasurement(
        at: DateTime(2027, 1, 20, 7),
        rmssd: 50,
        heartRate: 55,
        intervals: 60,
        artifactShare: 0,
      );
      expect(HrvComparison.of(later, old), isNull);
      expect(HrvComparison.of(on(5, 50), [...history.sublist(0, 4), on(5, 50)]), isNull);
    });
  });

  group('MorningHrv', () {
    final measurement = HrvMeasurement(at: at(120), rmssd: 48.3, heartRate: 58, intervals: 61, artifactShare: 0);

    test('füllt die HRV des Tages nur ohne andere Quelle', () {
      final empty = DailyMetrics(CalendarDay(2026, 12, 11));
      expect(MorningHrv.fill(empty, measurement), isTrue);
      expect(empty.hrvLastNightAverage, 48.3);

      final garmin = DailyMetrics(CalendarDay(2026, 12, 11))..hrvLastNightAverage = 62;
      expect(MorningHrv.fill(garmin, measurement), isFalse);
      expect(garmin.hrvLastNightAverage, 62);

      final status = DailyMetrics(CalendarDay(2026, 12, 11))..hrvStatus = 'BALANCED';
      expect(MorningHrv.fill(status, measurement), isFalse);
      expect(status.hrvLastNightAverage, isNull);
    });

    test('nur am Tag der Messung', () {
      final other = DailyMetrics(CalendarDay(2026, 12, 10));
      expect(MorningHrv.fill(other, measurement), isFalse);
      expect(MorningHrv.fill(other, null), isFalse);
    });
  });
}
