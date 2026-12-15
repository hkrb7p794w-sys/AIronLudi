import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('Zone 2', () {
    test('Watt-Spanne und Ziel aus der FTP', () {
      expect(Zone2.powerBand(200), (112, 150)); // 56–75 % von 200
      expect(Zone2.targetWatts(200), 130); // 65 %
      expect(Zone2.targetWatts(250), 163);
    });

    test('Pulsbereich der Zone 2 nur mit maximaler Herzfrequenz', () {
      expect(Zone2.heartRateRange(null), isNull);
      expect(Zone2.heartRateRange(0), isNull);
      // Zone 2 = 60–70 % HFmax (wie LiveHeartRateZone).
      expect(Zone2.heartRateRange(190), LiveHeartRateZone.range(2, 190));
    });

    test('Einheit nach Zeit: ein Segment mit Watt und Pulsbereich', () {
      final workout = Zone2.workout(ftp: 200, minutes: 60, maxHeartRate: 190);
      expect(workout.segments, hasLength(1));
      final segment = workout.segments.single;
      expect(segment.seconds, 3600);
      expect(segment.startWatts, 130);
      expect(segment.endWatts, 130, reason: 'gleichbleibend, keine Rampe');
      expect(segment.isRamp, isFalse);
      expect(segment.target, 'Zone 2');
      expect(segment.heartRate, (low: 114, high: 132)); // 60–70 % von 190
      expect(workout.at(0)?.targetWatts, 130);
    });

    test('Offenes Ziel (km/Strecke): langes Segment, die Grenze beendet die Fahrt', () {
      final workout = Zone2.workout(ftp: 200);
      expect(workout.segments.single.seconds, Zone2.openSeconds);
      expect(workout.segments.single.heartRate, isNull, reason: 'ohne Pulssender nur die Watt');
      // Nach vielen Stunden hält der Trainer die Watt weiter.
      expect(workout.at(3 * 60 * 60)?.targetWatts, 130);
    });
  });
}
