// Fund aus der App-Prüfung vom 22.12.2026: Zwischenstand der Fahrt, FTP nur aus dem Testteil, offene Einheiten.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final start = DateTime(2026, 12, 22, 18, 5, 7, 123, 456);
  final samples = [
    for (var second = 1; second <= 90; second++)
      RideSample(
        power: second == 5 ? null : 200 + second,
        cadence: 88.5,
        heartRate: 140,
        speed: 8.25,
        distance: second * 8.25,
        time: start.add(Duration(seconds: second)),
        latitude: 49.2,
        longitude: 11.1,
        altitude: 360.5,
      ),
  ];
  const laps = [(start: 0, kind: WorkoutStepKind.warmup), (start: 30, kind: WorkoutStepKind.interval)];

  test('Zwischenstand ergibt dieselbe Fahrt', () {
    final original = RideRecording(title: 'Roth', samples: samples, route: true, laps: laps, ftp: 250);
    final lines = [
      RideLogFormat.header(title: 'Roth', route: true, laps: laps, ftp: 250),
      ...samples.map(RideLogFormat.line),
    ];
    final restored = RideLogFormat.parse(lines)!;
    expect(restored.activity().toJson(), original.activity().toJson());
    expect(restored.fit(), original.fit());
  });

  test('Abbruch mitten im Schreiben kostet nur die letzte Zeile', () {
    final lines = [RideLogFormat.header(title: 'Frei', route: false), ...samples.map(RideLogFormat.line)];
    lines.last = lines.last.substring(0, 12);
    expect(RideLogFormat.parse(lines)!.samples, hasLength(89));
    expect(RideLogFormat.parse(const []), isNull);
    expect(RideLogFormat.parse(['{"v":1', RideLogFormat.line(samples.first)]), isNull);
    expect(RideLogFormat.parse([lines.first]), isNull);
  });

  test('FTP nur aus dem gefahrenen Testteil', () {
    expect(RampTest.ftpOfRide(List.filled(RampTest.warmupSeconds + 30, 70)), isNull, reason: 'Abbruch im Einfahren');
    expect(RampTest.ftpOfRide([...List.filled(300, 400), ...List.filled(120, 200)]), 150);
    // 18 Minuten Einfahren und 3 Minuten Test sind keine 20 Minuten Test.
    expect(TwentyMinuteTest.ftpOfRide(List.filled(21 * 60, 144)), isNull);
    expect(TwentyMinuteTest.ftpOfRide([...List.filled(1080, 120), ...List.filled(1200, 280)]), 266);
  });

  test('Offene Einheit im Squad: auf die Höchstdauer gekürzt statt leer', () {
    const open = TrainerWorkout(
      title: 'Feste Watt',
      segments: [
        TrainerSegment(
          seconds: PowerHold.openSeconds,
          startWatts: 200,
          kind: WorkoutStepKind.interval,
          label: 'Feste Watt',
        ),
      ],
    );
    final squad = SquadWorkout.from(open, ftp: 250);
    expect(squad.segments.single.seconds, SquadWorkout.maxSeconds);
    expect(RideCues.segment(open.segments.single), 'Feste Watt, 200 Watt.');
  });

  test('Zwift-Workout: Hinweis, wenn Watt angepasst werden', () {
    String file(String power) =>
        '<workout_file><name>T</name><workout><SteadyState Duration="300" Power="$power"/></workout></workout_file>';
    expect(ZwoReader.parse(file('2.5'), id: 'a', fallbackTitle: 'T').notes.single, contains('200 % FTP'));
    expect(ZwoReader.parse(file('0.9'), id: 'a', fallbackTitle: 'T').notes, isEmpty);
  });
}
