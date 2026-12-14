import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const _workout = TrainerWorkout(
  title: 'Schwelle',
  segments: [
    TrainerSegment(seconds: 300, startWatts: 100, endWatts: 180, kind: WorkoutStepKind.warmup),
    TrainerSegment(
      seconds: 240,
      startWatts: 250,
      kind: WorkoutStepKind.interval,
      label: 'Schwelle (95 %)',
      cadence: 90,
    ),
    TrainerSegment(seconds: 90, startWatts: 120, kind: WorkoutStepKind.recovery),
  ],
);

void main() {
  group('Ansagen und Töne (RideCues)', () {
    test('Einheit: Abschnitt beim Start und beim Wechsel, Countdown, letzte Minute, Ende', () {
      expect(RideCues.workout(_workout, 0), [
        const RideCue(tone: CueTone.change, speech: 'Aufwärmen: 5 Minuten, von 100 auf 180 Watt.'),
      ]);
      // Mitten im Abschnitt: nichts.
      expect(RideCues.workout(_workout, 100), isEmpty);
      // Eine Minute vor Ende eines langen Abschnitts.
      expect(RideCues.workout(_workout, 240), [const RideCue(speech: 'Noch eine Minute.')]);
      // Die letzten drei Sekunden vor dem Wechsel piepen.
      for (final second in [297, 298, 299]) {
        expect(RideCues.workout(_workout, second), [const RideCue(tone: CueTone.countdown)], reason: '$second');
      }
      expect(RideCues.workout(_workout, 296), isEmpty);
      // Wechsel: Bezeichnung ohne Klammer, Watt mit Verschiebung durch den Fahrer, Trittfrequenz.
      expect(RideCues.workout(_workout, 300, offset: 10), [
        const RideCue(tone: CueTone.change, speech: 'Schwelle: 4 Minuten, 260 Watt, Trittfrequenz 90.'),
      ]);
      // Kurzer Abschnitt (90 s): keine „Noch eine Minute“; vor dem Ende der Einheit kein Countdown.
      expect(RideCues.workout(_workout, 570), isEmpty);
      expect(RideCues.workout(_workout, 629), isEmpty);
      expect(RideCues.workout(_workout, 630), [
        const RideCue(tone: CueTone.done, speech: 'Einheit geschafft. Locker ausrollen.'),
      ]);
      expect(RideCues.workout(_workout, 631), isEmpty);
    });

    test('Abschnitt nach Puls, Dauer in Worten', () {
      const pulse = TrainerSegment(
        seconds: 1800,
        startWatts: 150,
        kind: WorkoutStepKind.interval,
        heartRate: (low: 130, high: 145),
      );
      expect(RideCues.segment(pulse), 'Belastung: 30 Minuten, Puls 130 bis 145.');
      expect(RideCues.duration(45), '45 Sekunden');
      expect(RideCues.duration(90), '1 Minute 30 Sekunden');
      expect(RideCues.duration(4200), '1 Stunde 10 Minuten');
      expect(RideCues.duration(7200), '2 Stunden');
      // Verschiebung unter 0 W gibt es nicht.
      expect(RideCues.segment(_workout.segments.last, offset: -200), 'Erholung: 1 Minute 30 Sekunden, 0 Watt.');
    });

    test('Verpflegung: Portionen in ganzen Wörtern, Namen ohne Klammern', () {
      const step = FuelStep(
        phase: FuelPhase.intra,
        minute: 40,
        title: 'Gel',
        portions: [
          FuelPortion(product: FuelProducts.classicGel, servings: 1),
          FuelPortion(product: FuelProducts.isoDrink, servings: 0.5),
        ],
        water: 150,
      );
      expect(
        RideCues.fuel(step),
        const RideCue(
          tone: CueTone.change,
          speech: 'Verpflegung: 1 mal Gel klassisch und 250 Milliliter Iso-Drink 6 Prozent und 150 Milliliter Wasser.',
        ),
      );
      const plain = FuelStep(phase: FuelPhase.intra, minute: 20, title: 'Trinken');
      expect(RideCues.fuel(plain).speech, 'Verpflegung: Trinken.');
    });

    test('Anstieg: einmal unter 500 m, nicht im Anstieg', () {
      const climb = RouteClimb(start: 2000, end: 4100, gain: 105);
      ClimbAhead at(double ahead, {bool inside = false}) => (climb: climb, inside: inside, ahead: ahead);
      expect(RideCues.climb(null, at(800)), isNull);
      expect(
        RideCues.climb(at(510), at(498)),
        const RideCue(tone: CueTone.change, speech: 'In 500 Metern: Anstieg, 2,1 Kilometer mit 5 Prozent.'),
      );
      expect(RideCues.climb(at(498), at(490)), isNull);
      expect(RideCues.climb(at(5), at(2000, inside: true)), isNull);
      // Fahrt beginnt kurz vor dem Fuß: gleich ansagen, auf 50 m gerundet.
      expect(RideCues.climb(null, at(180))?.speech, startsWith('In 200 Metern'));
      // Anderer Anstieg danach: wieder ansagen.
      const next = RouteClimb(start: 6000, end: 7000, gain: 40);
      expect(RideCues.climb(at(100, inside: true), (climb: next, inside: false, ahead: 450)), isNotNull);
    });

    test('Modus: Töne lassen die Sprache weg, aus lässt alles weg', () {
      const cue = RideCue(tone: CueTone.change, speech: 'Belastung.');
      expect(RideCues.allowed(cue, RideCueMode.voice), cue);
      expect(RideCues.allowed(cue, RideCueMode.tones), const RideCue(tone: CueTone.change));
      expect(RideCues.allowed(const RideCue(speech: 'Noch eine Minute.'), RideCueMode.tones), isNull);
      expect(RideCues.allowed(cue, RideCueMode.off), isNull);
    });

    test('Stand auf Knopfdruck', () {
      expect(
        RideCues.summary(position: _workout.at(400), offset: 5),
        'Schwelle, noch 2 Minuten 20 Sekunden, 255 Watt.',
      );
      expect(RideCues.summary(watts: 210, remainingMeters: 12340), 'Noch 12,3 Kilometer, 210 Watt.');
      expect(RideCues.summary(), 'Keine Werte.');
    });

    test('Sekunde für Sekunde: Verpflegung und Anstieg nur einmal', () {
      const step = FuelStep(phase: FuelPhase.intra, minute: 20, title: 'Trinken', water: 200);
      const climb = RouteClimb(start: 1000, end: 2000, gain: 60);
      final tracker = RideCueTracker();
      List<String?> speech(({int index, FuelStep step})? fuel, double ahead) => [
        for (final cue in tracker.second(elapsed: 1, fuel: fuel, climb: (climb: climb, inside: false, ahead: ahead)))
          cue.speech,
      ];
      expect(speech((index: 0, step: step), 520), ['Verpflegung: 200 Milliliter Wasser.']);
      expect(speech((index: 0, step: step), 499), ['In 500 Metern: Anstieg, 1 Kilometer mit 6 Prozent.']);
      expect(speech((index: 0, step: step), 480), isEmpty);
      // Abgehakt und später die nächste: wieder eine Ansage.
      expect(speech(null, 470), isEmpty);
      expect(speech((index: 1, step: step), 460), ['Verpflegung: 200 Milliliter Wasser.']);
      tracker.reset();
      expect(speech((index: 1, step: step), 450), hasLength(2));
    });
  });
}
