import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Abschnitt kurz: Art, Sekunden, Ziel, von, bis, Trittfrequenz.
(WorkoutStepKind, int, CustomTarget, int, int?, int?) short(CustomStep step) =>
    (step.kind, step.seconds, step.target, step.value, step.endValue, step.cadence);

const _warmup = WorkoutStepKind.warmup;
const _interval = WorkoutStepKind.interval;
const _recovery = WorkoutStepKind.recovery;
const _cooldown = WorkoutStepKind.cooldown;
const _ftp = CustomTarget.ftpPercent;

/// Schritt eines FIT-Workouts (Nachricht 27).
void _fitStep(
  FitEncoder encoder,
  int index, {
  int duration = 0,
  int? value,
  int target = 4,
  int targetValue = 0,
  int? low,
  int? high,
  int intensity = 0,
  (int, int)? cadence,
}) => encoder.add(
  global: 27,
  fields: [
    FitField(254, FitBaseType.uint16, index),
    FitField(1, FitBaseType.enumeration, duration),
    FitField(2, FitBaseType.uint32, value ?? 0xFFFFFFFF),
    FitField(3, FitBaseType.enumeration, target),
    FitField(4, FitBaseType.uint32, targetValue),
    FitField(5, FitBaseType.uint32, low ?? 0xFFFFFFFF),
    FitField(6, FitBaseType.uint32, high ?? 0xFFFFFFFF),
    FitField(7, FitBaseType.enumeration, intensity),
    if (cadence case (final from, final to)) ...[
      const FitField(19, FitBaseType.enumeration, 3),
      FitField(21, FitBaseType.uint32, from),
      FitField(22, FitBaseType.uint32, to),
    ],
  ],
);

FitEncoder _fit({String title = 'Schwelle', int sport = 2, int type = 5}) => FitEncoder()
  ..add(global: 0, fields: [FitField(0, FitBaseType.enumeration, type)])
  ..add(global: 26, fields: [FitField(4, FitBaseType.enumeration, sport), FitField.text(8, title, size: 24)]);

ZwoImport _read(FitEncoder encoder, {int? maxHeartRate}) =>
    WorkoutFile.read(encoder.data(), fileName: 'a.fit', id: 'x', fallbackTitle: 'Datei', maxHeartRate: maxHeartRate);

void main() {
  group('Workout als Text', () {
    test('Beispiel aus der App: Name, Rampe, Wiederholung mit Trittfrequenz, Ausklang ohne Ziel', () {
      final result = WorkoutText.parse(WorkoutText.example);
      expect(result.problems, isEmpty);
      expect(result.isComplete, isTrue);
      expect(result.title, 'Schwelle 3 × 8');
      expect(result.blocks.map((block) => block.repeat), [1, 3, 1]);
      expect(result.blocks.expand((block) => block.steps).map(short), [
        (_warmup, 600, _ftp, 50, 75, null),
        (_interval, 480, _ftp, 100, null, 90),
        (_recovery, 240, _ftp, 55, null, null),
        (_cooldown, 600, _ftp, 65, 45, null),
      ]);
    });

    test('Schreibweisen der Dauer', () {
      for (final (text, seconds) in [
        ('45 s 100%', 45),
        ('45" 100%', 45),
        ('10min 80%', 600),
        ("10' 80%", 600),
        ('10 Minuten 80 %', 600),
        ('1:30 80%', 90),
        ('1:30 min 80%', 90),
        ('1:30 h 65%', 5400),
        ('1:00:30 65%', 3630),
        ('1h 65%', 3600),
        ('1 h 15 min 65%', 4500),
        ('1h15 65%', 4500),
        ('1,5 h 65%', 5400),
        ('2 min 30 s 80%', 150),
        ('2,5 min 80%', 150),
        ('1 h 65-70%', 3600),
      ]) {
        final result = WorkoutText.parse(text);
        expect(result.problems, isEmpty, reason: text);
        expect(result.blocks.single.steps.single.seconds, seconds, reason: text);
      }
    });

    test('Schreibweisen des Ziels', () {
      CustomStep step(String text) {
        final result = WorkoutText.parse(text);
        expect(result.problems, isEmpty, reason: text);
        return result.blocks.single.steps.single;
      }

      expect(short(step('5 min @ 105 % FTP')), (_interval, 300, _ftp, 105, null, null));
      expect(short(step('5 min 250 W')), (_interval, 300, CustomTarget.watts, 250, null, null));
      expect(short(step('5 min 250 Watt 85-95 U/min')), (_interval, 300, CustomTarget.watts, 250, null, 90));
      expect(short(step('5 min 240-260W')), (_interval, 300, CustomTarget.watts, 250, null, null));
      expect(short(step('45 min Zone 2')), (_interval, 2700, CustomTarget.heartRateZone, 2, null, null));
      expect(short(step('45 min Z2')), (_interval, 2700, CustomTarget.heartRateZone, 2, null, null));
      expect(short(step('20 min 88–93 %')), (_interval, 1200, _ftp, 91, null, null));
      expect(short(step('20 min 60 bis 100 %')), (_interval, 1200, _ftp, 60, 100, null));
      expect(short(step('5 min Rampe 90-95%')), (_interval, 300, _ftp, 90, 95, null));
      expect(short(step('20 min Sweet Spot')), (_interval, 1200, _ftp, 90, null, null));
      expect(short(step('5 min Pause')), (_recovery, 300, _ftp, 55, null, null));
      expect(short(step('Einfahren 10 min')), (_warmup, 600, _ftp, 50, 75, null));
    });

    test('Wiederholungen: in einer Zeile, mit Klammern, als Block mit und ohne Striche', () {
      List<(int, int)> shape(String text) {
        final result = WorkoutText.parse(text);
        expect(result.problems, isEmpty, reason: text);
        return [for (final block in result.blocks) (block.repeat, block.steps.length)];
      }

      expect(shape('3x 10 min 90 % + 5 min 55 %'), [(3, 2)]);
      expect(shape('3x10min 90% / 5min 55%'), [(3, 2)]);
      expect(shape('5 × 3 min 115 %, 3 min 50 %'), [(5, 2)]);
      expect(shape('3 mal 10 min 90 %'), [(3, 1)]);
      expect(shape('10 min 50 %, 3x (10 min 90 % + 5 min 55 %), 10 min 45 %'), [(1, 1), (3, 2), (1, 1)]);
      expect(shape('4x\n  30 s 130 %\n  30 s 50 %\n10 min 60 %'), [(4, 2), (1, 1)]);
      expect(shape('4x\n30 s 130 %\n30 s 50 %\n\n10 min 60 %'), [(4, 2), (1, 1)]);
      expect(shape('4x\n- 30 s 130 %\n2x 5 min 80 %'), [(4, 1), (2, 1)]);
    });

    test('Name: erste Zeile ohne Dauer; sonst „Mein Workout“', () {
      expect(WorkoutText.parse('Name: 10 Minuten Hölle\n10 min 100 %').title, '10 Minuten Hölle');
      expect(WorkoutText.parse('Hart\n10 min 100 %').title, 'Hart');
      final unnamed = WorkoutText.parse('10 min 100 %');
      expect(unnamed.title, isNull);
      expect(unnamed.workout('a').title, 'Mein Workout');
    });

    test('Unverständliches wird mit der Zeile gemeldet, nicht geraten', () {
      List<int> lines(String text) => [for (final problem in WorkoutText.parse(text).problems) problem.line];
      expect(lines('Test\n10 min\n5 min 90 %'), [2]);
      expect(lines('Test\nblabla\n5 min 90 %'), [2]);
      expect(lines('5 min 90 %\n5 min 900 %'), [2]);
      expect(lines('5 min 90 %\n5 min Zone 7'), [2]);
      expect(lines('5 min 90 %\n5 s 90 %'), [2]);
      expect(lines('5 min 90 %\n6 h 60 %'), [2]);
      expect(lines('5 min 90 % 12'), [1]);
      expect(lines('40x 1 min 90 %'), [1]);
      expect(lines('5 min 90 %\n3x'), [2]);
      expect(lines('2x (3x 1 min 120 % + 1 min 50 %)'), [1]);
      expect(lines('30x\n${List.filled(20, '- 1 min 90 %').join('\n')}'), [21]);
      final empty = WorkoutText.parse('  \n ');
      expect(empty.isComplete, isFalse);
      expect(empty.problems, isEmpty);
    });
  });

  group('.fit-Workouts', () {
    test('Watt, % FTP, Wiederholung, Trittfrequenz und Name', () {
      final encoder = _fit();
      _fitStep(encoder, 0, value: 600000, low: 50, high: 75, intensity: 2);
      _fitStep(encoder, 1, value: 480000, low: 1240, high: 1260, intensity: 5, cadence: (85, 95));
      _fitStep(encoder, 2, value: 240000, targetValue: 1, intensity: 4);
      _fitStep(encoder, 3, duration: 6, value: 1, target: 2, targetValue: 3);
      _fitStep(encoder, 4, value: 600000, low: 45, high: 65, intensity: 3);
      final (:workout, :skipped, :notes) = _read(encoder);
      expect((workout.id, workout.title, skipped), ('x', 'Schwelle', 0));
      expect(notes, isEmpty);
      expect(workout.blocks.map((block) => (block.repeat, block.steps.length)), [(1, 1), (3, 2), (1, 1)]);
      expect(workout.blocks.expand((block) => block.steps).map(short), [
        (_warmup, 600, _ftp, 50, 75, null),
        (_interval, 480, CustomTarget.watts, 250, null, 90),
        (_recovery, 240, _ftp, 50, null, null),
        (_cooldown, 600, _ftp, 65, 45, null),
      ]);
    });

    test('Wiederholung in der Wiederholung wird ausgeschrieben', () {
      final encoder = _fit();
      _fitStep(encoder, 0, value: 30000, low: 120, high: 120);
      _fitStep(encoder, 1, value: 30000, low: 50, high: 50, intensity: 4);
      _fitStep(encoder, 2, duration: 6, value: 0, target: 2, targetValue: 10);
      _fitStep(encoder, 3, value: 300000, low: 55, high: 55, intensity: 4);
      _fitStep(encoder, 4, duration: 6, value: 0, target: 2, targetValue: 2);
      final workout = _read(encoder).workout;
      expect(workout.blocks.map((block) => (block.repeat, block.steps.length)), [(10, 2), (1, 1), (10, 2), (1, 1)]);
      expect(workout.totalSeconds, 2 * (600 + 300));
    });

    test('Puls, Rundentaste, Strecke und offene Ziele: übernommen, mit Hinweis', () {
      final encoder = _fit(title: '');
      _fitStep(encoder, 0, duration: 5, target: 2, intensity: 2);
      _fitStep(encoder, 1, duration: 1, value: 1000000, target: 1, targetValue: 2);
      _fitStep(encoder, 2, value: 600000, target: 1, low: 240, high: 250);
      _fitStep(encoder, 3, duration: 4, value: 100);
      final (:workout, :skipped, :notes) = _read(encoder, maxHeartRate: 190);
      expect(workout.title, 'Datei');
      expect(skipped, 1);
      expect(workout.steps.map(short), [
        (_warmup, 300, _ftp, 60, null, null),
        (_interval, 1200, CustomTarget.heartRateZone, 2, null, null),
        (_interval, 600, CustomTarget.heartRateZone, 3, null, null),
      ]);
      expect(notes, hasLength(4));
      // Ohne maximale Herzfrequenz lässt sich bpm keiner Zone zuordnen.
      expect(_read(encoder).workout.steps.last.target, _ftp);
    });

    test('Kein Rad, Aktivität, beschädigt: verständlicher Fehler', () {
      Matcher fails(String text) =>
          throwsA(isA<ZwoFormatException>().having((error) => error.message, 'message', contains(text)));
      final run = _fit(sport: 1);
      _fitStep(run, 0, value: 60000);
      expect(() => _read(run), fails('kein Rad-Workout'));
      expect(() => _read(_fit(type: 4)), fails('aufgezeichnete Aktivität'));
      expect(() => _read(_fit()), fails('kein Workout'));
      ZwoImport read(List<int> bytes) => WorkoutFile.read(bytes, fileName: 'a.fit', id: 'x', fallbackTitle: 'D');
      expect(() => read(utf8.encode('<gpx/>')), fails('Keine FIT-Datei'));
      final whole = _fit();
      _fitStep(whole, 0, value: 60000, low: 90, high: 90);
      final bytes = whole.data();
      expect(() => read(bytes.sublist(0, bytes.length - 10)), fails('beschädigt'));
    });

    test('Endungen; Text-Formate gehen weiter über denselben Weg', () {
      for (final name in ['a.fit', 'A.FIT', 'a.zwo', 'a.erg', 'a.mrc']) {
        expect(WorkoutFile.matches(name), isTrue, reason: name);
      }
      expect(WorkoutFile.matches('a.gpx'), isFalse);
      final mrc = utf8.encode(
        '[COURSE HEADER]\nMINUTES PERCENT\n[END COURSE HEADER]\n[COURSE DATA]\n0 60\n5 60\n[END COURSE DATA]',
      );
      expect(WorkoutFile.read(mrc, fileName: 'a.mrc', id: 'x', fallbackTitle: 'M').workout.totalSeconds, 300);
    });
  });
}
