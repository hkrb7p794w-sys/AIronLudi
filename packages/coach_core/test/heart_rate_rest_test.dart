// Pause nach Puls (Verbesserung 22, neu in AIronLudi): Schwelle, Mindestpause, ruhiger Puls über einige Sekunden und
// die neue Gym-Einstellung.
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final start = DateTime.utc(2026, 12, 10, 18);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  group('HeartRateRestWatch.thresholdFor', () {
    test('eigener Wert vor automatisch', () {
      expect(HeartRateRestWatch.thresholdFor(own: 125, maxHeartRate: 190), 125);
    });

    test('automatisch: 60 % der maximalen Herzfrequenz, auf 5 gerundet', () {
      expect(HeartRateRestWatch.thresholdFor(maxHeartRate: 190), 115); // 114
      expect(HeartRateRestWatch.thresholdFor(maxHeartRate: 200), 120);
      expect(HeartRateRestWatch.thresholdFor(maxHeartRate: 172), 105); // 103,2
    });

    test('ohne Angaben 110 bpm', () {
      expect(HeartRateRestWatch.thresholdFor(), 110);
      expect(HeartRateRestWatch.thresholdFor(own: 0, maxHeartRate: 0), 110);
    });
  });

  group('HeartRateRestWatch.add', () {
    test('bereit, wenn der Puls 3 s unter der Schwelle liegt – frühestens nach 30 s', () {
      final watch = HeartRateRestWatch(threshold: 115, restStart: start);
      // Puls schon nach 10 s niedrig: noch zu früh.
      for (var second = 10; second < 30; second++) {
        expect(watch.add(110, at(second)), isFalse, reason: 'Sekunde $second');
      }
      expect(watch.add(110, at(30)), isTrue);
    });

    test('ein einzelner niedriger Wert genügt nicht; Ausreißer nach oben setzt zurück', () {
      final watch = HeartRateRestWatch(threshold: 115, restStart: start);
      expect(watch.add(140, at(40)), isFalse);
      expect(watch.add(114, at(41)), isFalse);
      expect(watch.add(113, at(43)), isFalse);
      expect(watch.add(118, at(44)), isFalse);
      expect(watch.add(112, at(45)), isFalse);
      expect(watch.add(112, at(47)), isFalse);
      expect(watch.add(111, at(48)), isTrue);
    });

    test('genau auf der Schwelle zählt als erholt', () {
      final watch = HeartRateRestWatch(threshold: 115, restStart: start);
      expect(watch.add(115, at(31)), isFalse);
      expect(watch.add(115, at(34)), isTrue);
    });

    test('Unterbrechung (kein Puls) setzt die ruhige Zeit zurück', () {
      final watch = HeartRateRestWatch(threshold: 115, restStart: start);
      expect(watch.add(100, at(40)), isFalse);
      watch.interrupt();
      expect(watch.add(100, at(42)), isFalse);
      expect(watch.add(100, at(45)), isTrue);
    });
  });

  group('GymSettings', () {
    test('Pause nach Puls: aus und automatisch für alte Einstellungen, gespeichert für neue', () {
      final old = GymSettings.fromJson(jsonDecode('{}'));
      expect(old.restByHeartRate, isFalse);
      expect(old.restReadyHeartRate, isNull);
      expect(old.toJson().containsKey('restReadyHeartRate'), isFalse);
      old
        ..restByHeartRate = true
        ..restReadyHeartRate = 120;
      final again = GymSettings.fromJson(jsonDecode(jsonEncode(old.toJson())));
      expect(again.restByHeartRate, isTrue);
      expect(again.restReadyHeartRate, 120);
    });

    test('Puls in der Einheit: aus, außer die Pause endete schon nach Puls', () {
      expect(GymSettings.fromJson(jsonDecode('{}')).usesHeartRate, isFalse);
      expect(GymSettings.fromJson({'restByHeartRate': true}).usesHeartRate, isTrue);
      expect(GymSettings.fromJson({'restByHeartRate': true, 'usesHeartRate': false}).usesHeartRate, isFalse);
      final on = GymSettings()..usesHeartRate = true;
      expect(GymSettings.fromJson(jsonDecode(jsonEncode(on.toJson()))).usesHeartRate, isTrue);
    });

    test('unplausible Schwelle gilt als automatisch', () {
      for (final value in [20, 250, 'hoch']) {
        expect(GymSettings.fromJson({'restReadyHeartRate': value}).restReadyHeartRate, isNull);
      }
    });
  });
}
