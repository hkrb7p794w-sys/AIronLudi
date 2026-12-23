// AIronQuads (Auftrag vom 23.12.2026): Workout-Bibliothek, Tagesvorschlag, .erg/.mrc, Workouts von Freunden.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('Bibliothek', () {
    test('Kennungen eindeutig, Werte fahrbar, Stufe passt zur Belastung', () {
      final all = WorkoutLibrary.all;
      expect({for (final entry in all) entry.workout.id}, hasLength(all.length));
      expect({for (final entry in all) entry.workout.title}, hasLength(all.length));
      for (final entry in all) {
        final id = entry.workout.id;
        // Gültig und unverändert nach Speichern und Laden (Grenzen von `CustomStep`).
        expect(CustomWorkout.fromJson(entry.workout.toJson())!.toJson(), entry.workout.toJson(), reason: id);
        expect(entry.minutes, inInclusiveRange(25, 125), reason: id);
        final hardest = entry.workout.steps
            .where((step) => step.kind == WorkoutStepKind.interval)
            .fold(0, (peak, step) => step.value > peak ? step.value : peak);
        expect(hardest, switch (entry.level) {
          WorkoutLevel.easy => lessThanOrEqualTo(72),
          WorkoutLevel.medium => inInclusiveRange(80, 105),
          WorkoutLevel.hard => greaterThanOrEqualTo(97),
        }, reason: id);
      }
      for (final level in WorkoutLevel.values) {
        for (final minutes in [45, 60, 90, 120]) {
          expect(
            WorkoutLibrary.filter(level: level, maxMinutes: minutes),
            isNotEmpty,
            reason: '$level $minutes',
          );
        }
      }
    });

    test('Angegebene Minuten im Titel stimmen', () {
      for (final entry in WorkoutLibrary.all) {
        final minutes = RegExp(r'(\d+) min$').firstMatch(entry.workout.title)?.group(1);
        if (minutes == null || entry.workout.title.contains('×')) continue;
        expect(entry.minutes, closeTo(int.parse(minutes), 2), reason: entry.workout.title);
      }
    });

    test('Suche und Filter', () {
      expect(WorkoutLibrary.filter(query: 'vo2 4').single.workout.title, 'VO2max 5 × 4 min');
      expect(WorkoutLibrary.filter(query: 'gibt es nicht'), isEmpty);
      expect(
        WorkoutLibrary.filter(level: WorkoutLevel.hard, maxMinutes: 45).every((entry) => entry.minutes <= 45),
        isTrue,
      );
    });
  });

  group('Vorschlag', () {
    WorkoutSuggestion? suggest(
      RecoveryLevel? level, {
      int? hard,
      int minutes = 60,
      int day = 0,
      bool trained = false,
      bool planned = false,
      bool sick = false,
    }) => WorkoutAdvisor.suggest(
      level: level,
      hardDaysAgo: hard,
      dayIndex: day,
      minutes: minutes,
      trainedToday: trained,
      planned: planned,
      sick: sick,
    );

    test('Erholung geht vor', () {
      for (var day = 0; day < 10; day++) {
        final pause = suggest(RecoveryLevel.pause, minutes: 120, day: day)!.entry;
        expect(pause.workout.averagePercent(), lessThanOrEqualTo(55));
        expect(pause.minutes, lessThanOrEqualTo(45));
        expect(suggest(RecoveryLevel.locker, day: day)!.entry.level, WorkoutLevel.easy);
      }
      expect(suggest(RecoveryLevel.normal, sick: true), isNull);
      expect(suggest(RecoveryLevel.normal, trained: true)!.entry.level, WorkoutLevel.easy);
    });

    test('Abstand zur letzten harten Einheit; unbekannte Erholung nie hart', () {
      expect(suggest(RecoveryLevel.normal, hard: 1)!.entry.level, WorkoutLevel.easy);
      expect(suggest(RecoveryLevel.normal, hard: 2)!.entry.level, WorkoutLevel.medium);
      expect(suggest(RecoveryLevel.normal, hard: 3)!.entry.level, WorkoutLevel.hard);
      expect(suggest(RecoveryLevel.normal)!.entry.level, WorkoutLevel.hard);
      expect(suggest(null)!.entry.level, WorkoutLevel.medium);
    });

    test('Der Plan gilt, außer die Ampel spricht dagegen', () {
      expect(suggest(RecoveryLevel.normal, planned: true), isNull);
      expect(suggest(null, planned: true), isNull);
      expect(suggest(RecoveryLevel.locker, planned: true)!.entry.level, WorkoutLevel.easy);
      expect(suggest(RecoveryLevel.pause, planned: true)!.entry.level, WorkoutLevel.easy);
    });

    test('passt in jede angebotene Zeit und wechselt täglich', () {
      for (final level in [RecoveryLevel.normal, RecoveryLevel.locker, RecoveryLevel.pause, null]) {
        for (final hard in [null, 1, 2, 5]) {
          for (final minutes in [30, 45, 60, 90, 120]) {
            final entry = suggest(level, hard: hard, minutes: minutes)?.entry;
            expect(entry, isNotNull, reason: '$level $hard $minutes');
            expect(entry!.minutes, lessThanOrEqualTo(minutes));
          }
        }
      }
      expect({for (var day = 0; day < 6; day++) suggest(RecoveryLevel.normal, day: day)!.entry}.length, greaterThan(1));
    });
  });

  group('.erg und .mrc', () {
    String file(String units, String data, {String extra = ''}) =>
        '[COURSE HEADER]\r\nVERSION = 2\r\nUNITS = ENGLISH\r\nDESCRIPTION = Drei mal acht\r\nFILE NAME = x\r\n'
        '$extra\r\nMINUTES $units\r\n[END COURSE HEADER]\r\n[COURSE DATA]\r\n$data\r\n[END COURSE DATA]\r\n';

    ZwoImport parse(String text, [String name = 'x.erg']) =>
        WorkoutFile.parse(text, fileName: name, id: 'i', fallbackTitle: 'Datei');

    test('mrc: Prozent, Rampen, Wiederholungen, Aufwärmen und Ausklang', () {
      final result = parse(
        file(
          'PERCENT',
          '0.00\t50\n10.00\t75\n10.00\t90\n18.00\t90\n18.00\t55\n21.00\t55\n21.00\t90\n29.00\t90\n29.00\t55\n'
              '32.00\t55\n32.00\t60\n37.00\t40',
        ),
        'x.mrc',
      );
      expect(result.workout.title, 'Drei mal acht');
      expect(result.notes, isEmpty);
      expect(result.skipped, 0);
      final blocks = result.workout.blocks;
      expect(blocks, hasLength(3));
      expect((blocks[0].steps.single.value, blocks[0].steps.single.endValue), (50, 75));
      expect(blocks[0].steps.single.kind, WorkoutStepKind.warmup);
      expect(blocks[1].repeat, 2);
      expect(
        [for (final step in blocks[1].steps) (step.kind, step.seconds, step.value)],
        [(WorkoutStepKind.interval, 480, 90), (WorkoutStepKind.recovery, 180, 55)],
      );
      expect(blocks[2].steps.single.kind, WorkoutStepKind.cooldown);
      expect(result.workout.totalSeconds, 37 * 60);
    });

    test('erg: mit FTP in Prozent, ohne feste Watt; Komma als Dezimalzeichen', () {
      const data = '0,00 125\n5,50 125\n5,50 250\n8,50 250';
      final percent = parse(file('WATTS', data, extra: 'FTP = 250')).workout.steps;
      expect(
        [for (final step in percent) (step.target, step.value, step.seconds)],
        [(CustomTarget.ftpPercent, 50, 330), (CustomTarget.ftpPercent, 100, 180)],
      );
      final watts = parse(file('WATTS', data));
      expect(watts.workout.steps.last.target, CustomTarget.watts);
      expect(watts.workout.steps.last.value, 250);
      expect(watts.notes.single, contains('feste Watt'));
    });

    test('gleiche Punkte zusammengefasst, Kurzes und Extremes angepasst, kaputte Zeilen gezählt', () {
      final result = parse(file('PERCENT', '0 80\n1 80\n2 80\nkaputt\n1 90\n2 300\n2.05 300\n2.05 0\n3 0'), 'x.MRC');
      expect(result.skipped, 2);
      expect(result.workout.steps.first.seconds, 120);
      expect(result.workout.steps[1].seconds, 10);
      expect(result.workout.steps[1].value, 200);
      expect(result.workout.steps.last.value, 30);
      expect(result.notes, hasLength(2));
    });

    test('Unbrauchbares wird abgelehnt', () {
      for (final text in [
        '',
        'nur Text',
        file('HEARTRATE', '0 100\n5 100'),
        file('PERCENT', ''),
        file('PERCENT', '0 80'),
        file('WATTS', '0 0\n0 0'),
      ]) {
        expect(() => parse(text), throwsA(isA<ZwoFormatException>()), reason: text);
      }
      expect(
        [
          for (final name in ['a.ERG', 'b.mrc', 'c.zwo', 'd.gpx', 'erg']) WorkoutFile.matches(name),
        ],
        [true, true, true, false, false],
      );
    });
  });

  test('Workouts von Freunden: Kennungen, Fehlendes', () {
    final workout = WorkoutLibrary.all.first.workout;
    Map<String, Object?> item(String id, {bool mine = false}) => {
      ...SharedWorkout.request(workout),
      'id': id,
      'by': {'username': 'anna', 'displayName': 'Anna'},
      'mine': mine,
    };
    final friend = SharedWorkout.fromJson(item('w1'))!;
    final own = SharedWorkout.fromJson(item('w1', mine: true))!;
    expect(friend.workout.id, 'anna-w1');
    expect(friend.byName, 'Anna');
    expect(friend.workout.totalSeconds, workout.totalSeconds);
    expect(own.workout.id, 'w1');
    CustomWorkout saved(String id) => CustomWorkout(id: id, title: 'x', blocks: workout.blocks);
    expect(SharedWorkout.missing([friend, own], [saved('w1')]), [friend]);
    expect(SharedWorkout.missing([friend, own], [saved('anna-w1')]), [own]);
    expect(SharedWorkout.fromJson({'id': 'x'}), isNull);
    expect(SharedWorkout.serverId('ki-Über Unter'), 'ki--ber-Unter');
    expect(SharedWorkout.serverId('---'), 'workout');
    expect(SharedWorkout.serverId('a' * 200), hasLength(80));
  });
}
