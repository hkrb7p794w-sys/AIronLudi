import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Zwift-Workouts (`.zwo`) importieren (Auftrag vom 14.12.2026, Punkt 2). Beispieldateien selbst geschrieben.
void main() {
  const sample = '''<?xml version="1.0" encoding="UTF-8"?>
<workout_file>
  <author>Ludi</author>
  <name>Sweet Spot &amp; Sprints</name>
  <description>3 x 10 min</description>
  <sportType>bike</sportType>
  <tags><tag name="SST"/></tags>
  <workout>
    <Warmup Duration="600" PowerLow="0.50" PowerHigh="0.75" Cadence="85"/>
    <IntervalsT Repeat="3" OnDuration="600" OffDuration="300" OnPower="0.90" OffPower="0.55" Cadence="90" CadenceResting="85">
      <textevent timeoffset="10" message="Los!"/>
    </IntervalsT>
    <SteadyState Duration="300" Power="0.55"/>
    <SteadyState Duration="120" Power="1.05"/>
    <Ramp Duration="300" PowerLow="0.6" PowerHigh="0.9"/>
    <MaxEffort Duration="5"/>
    <FreeRide Duration="300" FlatRoad="1"/>
    <Cooldown Duration="600" PowerLow="0.65" PowerHigh="0.40"/>
  </workout>
</workout_file>''';

  test('Alle Abschnitte: Aufwärmen, Intervalle, gleichbleibend, Rampe, Vollgas, frei, Ausklang', () {
    final result = ZwoReader.parse(sample, id: 'zwo-1', fallbackTitle: 'Datei');
    final workout = result.workout;
    expect(workout.id, 'zwo-1');
    expect(workout.title, 'Sweet Spot & Sprints');
    expect(result.skipped, 0);
    expect(workout.blocks, hasLength(8));

    expect(
      workout.blocks[0].steps.single,
      const CustomStep(kind: WorkoutStepKind.warmup, seconds: 600, value: 50, endValue: 75, cadence: 85),
    );
    expect(workout.blocks[1].repeat, 3);
    expect(workout.blocks[1].steps, const [
      CustomStep(kind: WorkoutStepKind.interval, seconds: 600, value: 90, cadence: 90),
      CustomStep(kind: WorkoutStepKind.recovery, seconds: 300, value: 55, cadence: 85),
    ]);
    expect(workout.blocks[2].steps.single.kind, WorkoutStepKind.recovery, reason: 'unter 60 % FTP');
    expect(workout.blocks[3].steps.single, const CustomStep(kind: WorkoutStepKind.interval, seconds: 120, value: 105));
    expect(workout.blocks[4].steps.single.isRamp, isTrue);
    expect(workout.blocks[4].steps.single.targetLabel, '60–90 % FTP');
    expect(workout.blocks[5].steps.single, const CustomStep(kind: WorkoutStepKind.interval, seconds: 10, value: 150));
    expect(workout.blocks[6].steps.single.value, ZwoReader.freeRidePercent);
    expect(workout.blocks[7].steps.single.kind, WorkoutStepKind.cooldown);
    expect(workout.blocks[7].steps.single.targetLabel, '65–40 % FTP');
    expect(result.notes, [
      'Freies Fahren wird zu 50 % FTP',
      'Vollgas wird zu 150 % FTP',
      'Abschnitte unter 10 s dauern 10 s',
    ]);

    // Fährt wie jedes eigene Workout: Watt aus der FTP.
    final trainer = workout.toTrainer(ftp: 200);
    expect(trainer.segments.first.startWatts, 100);
    expect(trainer.segments.first.endWatts, 150);
    expect(trainer.segments[1].startWatts, 180);
    expect(trainer.segments[1].label, 'Intervall 1/3');
    expect(trainer.totalSeconds, 600 + 3 * 900 + 300 + 120 + 300 + 10 + 300 + 600);

    // Gespeichert und wieder gelesen bleibt es gleich.
    expect(CustomWorkout.fromJson(workout.toJson())!.toJson(), workout.toJson());
  });

  test('Kleinschreibung, einfache Anführungszeichen, Rampen in Intervallen, Bereich begrenzt', () {
    const text = """<workout_file><name>klein</name><workout>
      <steadystate duration='240' power='0.8'/>
      <IntervalsT Repeat="40" OnDuration="30" OffDuration="30" PowerOnLow="1.0" PowerOnHigh="1.2" PowerOffLow="0.5" PowerOffHigh="0.4"/>
      <SteadyState Duration="60" Power="2.5"/>
      <SteadyState Duration="60" Power="0.1"/>
    </workout></workout_file>""";
    final result = ZwoReader.parse(text, id: 'x', fallbackTitle: 'Datei');
    final blocks = result.workout.blocks;
    expect(blocks[0].steps.single, const CustomStep(kind: WorkoutStepKind.interval, seconds: 240, value: 80));
    expect(blocks[1].repeat, CustomBlock.maxRepeat);
    expect(blocks[1].steps.first.targetLabel, '100–120 % FTP');
    expect(blocks[1].steps.last.targetLabel, '50–40 % FTP');
    expect(blocks[2].steps.single.value, 200);
    expect(blocks[3].steps.single.value, 30);
    expect(result.notes, [
      'Höchstens 30 Wiederholungen',
      'Leistung nur von 30 bis 200 % FTP, Werte darüber und darunter angepasst',
    ]);
  });

  test('Ohne Namen gilt der Dateiname; Unbekanntes wird übersprungen und gezählt', () {
    const text =
        '<workout_file><workout><SteadyState Duration="600" Power="0.7"/><Unknown Duration="60"/>'
        '<SteadyState Power="0.7"/></workout></workout_file>';
    final result = ZwoReader.parse(text, id: 'x', fallbackTitle: 'mein-workout');
    expect(result.workout.title, 'mein-workout');
    expect(result.workout.blocks, hasLength(1));
    expect(result.skipped, 2);
  });

  test('Fehler: keine Zwift-Datei, Lauf-Workout, ohne Abschnitte', () {
    expect(
      () => ZwoReader.parse('<gpx></gpx>', id: 'x', fallbackTitle: 'x'),
      throwsA(isA<ZwoFormatException>().having((error) => error.message, 'message', 'Keine Zwift-Workout-Datei')),
    );
    expect(
      () => ZwoReader.parse(
        '<workout_file><sportType>run</sportType><workout><SteadyState Duration="60" Power="1"/></workout></workout_file>',
        id: 'x',
        fallbackTitle: 'x',
      ),
      throwsA(isA<ZwoFormatException>()),
    );
    expect(
      () => ZwoReader.parse(
        '<workout_file><workout><textevent message="hi"/></workout></workout_file>',
        id: 'x',
        fallbackTitle: 'x',
      ),
      throwsA(isA<ZwoFormatException>()),
    );
    expect(ZwoReader.isZwo('Sweet.ZWO'), isTrue);
    expect(ZwoReader.isZwo('route.gpx'), isFalse);
  });
}
