import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const _day = CalendarDay(2026, 12, 26);

Object? _roundTrip(Object? json) => jsonDecode(jsonEncode(json));

void main() {
  group('Supplemente', () {
    final log = const SupplementLog()
        .saving(Supplement.suggestions.first)
        .saving(const Supplement(id: 'own', name: 'Zink', dose: '1 Kapsel'));

    test('abhaken, zurücknehmen, zählen', () {
      final marked = log.marking('creatine', _day, taken: true).marking('creatine', _day.adding(-2), taken: true);
      expect(marked.open(_day).map((item) => item.id), ['own']);
      expect(marked.count('creatine', until: _day), 2);
      expect(marked.count('creatine', until: _day.adding(-1)), 1);
      expect(marked.marking('creatine', _day, taken: false).open(_day), hasLength(2));
    });

    test('Menge ändern behält Reihenfolge und Häkchen; Entfernen nimmt es aus der Liste', () {
      final marked = log.marking('creatine', _day, taken: true);
      final changed = marked.saving(log.items.first.withDose('5 g'));
      expect(changed.items.map((item) => (item.id, item.dose)), [('creatine', '5 g'), ('own', '1 Kapsel')]);
      expect(changed.isTaken('creatine', _day), isTrue);
      expect(changed.removing('creatine').items.single.id, 'own');
    });

    test('Speichern und Lesen, auch mit unlesbaren Einträgen', () {
      final marked = log.marking('own', _day, taken: true);
      final read = SupplementLog.fromJson(_roundTrip(marked.toJson()))!;
      expect(read.items, marked.items);
      expect(read.isTaken('own', _day), isTrue);
      expect(SupplementLog.fromJson('x'), isNull);
      final broken = SupplementLog.fromJson({
        'items': [
          1,
          {'id': 'a'},
        ],
        'taken': {'kein Tag': <Object?>[], '2026-12-26': 3},
      })!;
      expect(broken.items, isEmpty);
      expect(broken.taken, isEmpty);
    });

    test('Nachgetragene Tage löschen keine neueren, alte fallen weg', () {
      final old = log.marking('own', _day.adding(-SupplementLog.keptDays - 1), taken: true);
      expect(old.marking('own', _day, taken: true).taken.keys, [_day]);
      final recent = log.marking('own', _day, taken: true).marking('own', _day.adding(-5), taken: true);
      expect(recent.isTaken('own', _day), isTrue);
    });

    test('Erinnerung: nur für Tage mit offenen Supplementen, nicht mehr nach der Uhrzeit', () {
      List<ScheduledNote> notes(SupplementLog log, int minutesNow) =>
          SupplementReminder.notes(log, today: _day, minutesNow: minutesNow, hour: 8, minute: 0);
      expect(notes(log, 7 * 60), hasLength(7));
      expect(notes(log, 7 * 60).first.body, 'Kreatin, Zink');
      expect(notes(log, 8 * 60).first.day, _day.adding(1));
      final done = log.marking('own', _day, taken: true).marking('creatine', _day, taken: true);
      expect(notes(done, 7 * 60).first.day, _day.adding(1));
      expect(notes(const SupplementLog(), 0), isEmpty);
      final settings = ReminderSettings()
        ..supplements = true
        ..supplementsHour = 21;
      final read = ReminderSettings.fromJson(_roundTrip(settings.toJson()));
      expect((read.supplements, read.supplementsHour), (true, 21));
      expect(ReminderSettings.fromJson(null).supplements, isFalse);
    });
  });

  group('Körpermaße', () {
    final log = const BodyMeasureLog()
        .saving(BodyMeasure.waist, _day, 84.5)
        .saving(BodyMeasure.waist, _day.adding(-28), 86);

    test('sortiert, letzter Wert, Veränderung', () {
      expect(log.entries(BodyMeasure.waist).map((entry) => entry.centimeters), [86, 84.5]);
      expect(log.latest(BodyMeasure.waist)?.day, _day);
      expect(log.change(BodyMeasure.waist), -1.5);
      expect(log.change(BodyMeasure.hips), isNull);
    });

    test('gleicher Tag ersetzt, null löscht, Unmögliches wird nicht gespeichert', () {
      expect(log.saving(BodyMeasure.waist, _day, 84).latest(BodyMeasure.waist)?.centimeters, 84);
      expect(log.saving(BodyMeasure.waist, _day, null).entries(BodyMeasure.waist), hasLength(1));
      expect(const BodyMeasureLog().saving(BodyMeasure.neck, _day, 845).isEmpty, isTrue);
    });

    test('Speichern und Lesen', () {
      final read = BodyMeasureLog.fromJson(_roundTrip(log.toJson()))!;
      expect(read.entries(BodyMeasure.waist), log.entries(BodyMeasure.waist));
      expect(
        BodyMeasureLog.fromJson({
          'waist': {'2026-12-26': 9000, 'x': 80},
          'nose': <String, Object?>{},
        })!.isEmpty,
        isTrue,
      );
    });
  });

  group('Atemübungen', () {
    test('Phasen und Füllstand', () {
      BreathPosition at(double seconds) => BreathingExercise.box.at(Duration(milliseconds: (seconds * 1000).round()));
      expect((at(0).phase, at(0).remaining, at(0).fill), (BreathPhase.breatheIn, 4, 0));
      expect(at(2).fill, closeTo(0.5, 1e-9));
      expect((at(4).phase, at(4).fill), (BreathPhase.holdFull, 1));
      expect((at(11.5).phase, at(11.5).remaining), (BreathPhase.breatheOut, 1));
      expect((at(13).phase, at(13).fill), (BreathPhase.holdEmpty, 0));
      expect(at(16).phase, BreathPhase.breatheIn);
    });

    test('ohne Halten folgt Ausatmen direkt; Ende auf ganzen Atemzügen', () {
      expect(BreathingExercise.calm.at(const Duration(seconds: 5)).phase, BreathPhase.breatheOut);
      expect(BreathingExercise.calm.duration(1), const Duration(seconds: 60));
      expect(BreathingExercise.box.duration(1), const Duration(seconds: 64));
    });
  });
}
