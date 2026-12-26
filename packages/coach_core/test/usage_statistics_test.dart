import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  UsageFacts facts({
    int? age = 34,
    bool? isFemale = true,
    int months = 4,
    int count = 5,
    int diary = 20,
    UserProfile? profile,
  }) => UsageFacts(
    isIOS: true,
    isEnglish: false,
    hasPlus: true,
    monthsSinceStart: months,
    profile: profile ?? UserProfile(sports: const [TrainingSport.run, TrainingSport.bike]),
    hasAccount: false,
    allowsAI: true,
    age: age,
    isFemale: isFemale,
    diet: Diet.vegan,
    diaryDays: diary,
    gymSessions: count,
    recordings: count,
    indoorRides: 0,
    errors: 1,
  );

  test('grobe Stufen statt Werten', () {
    expect(UsageStatistics.answers(facts()), {
      'platform': ['ios'],
      'language': ['de'],
      'plan': ['plus'],
      'since': ['3-5'],
      'age': ['30-39'],
      'sex': ['female'],
      'goal': ['improveFitness'],
      'sport': ['run', 'bike'],
      'days': ['0-1'],
      'diet': ['vegan'],
      'ai': ['yes'],
      'account': ['no'],
      'diary': ['15-21'],
      'gym': ['5-12'],
      'recording': ['5-12'],
      'indoor': ['0'],
      'errors': ['1-4'],
    });
    final without = UsageStatistics.answers(facts(age: 17, isFemale: null));
    expect(without.keys, isNot(contains('age')));
    expect(without.keys, isNot(contains('sex')));
  });

  test('jede mögliche Antwort steht im Katalog', () {
    for (final goal in FitnessGoal.values) {
      for (final number in [0, 1, 2, 4, 5, 7, 8, 12, 13, 14, 15, 21, 22, 28, 40, 59, 60, 99]) {
        final answers = UsageStatistics.answers(
          facts(
            age: number,
            isFemale: number.isEven,
            months: number,
            count: number,
            diary: number,
            profile: UserProfile(
              goal: goal,
              sports: TrainingSport.values,
              tracker: TrackerSetup(usesTracker: number.isEven),
            ),
          ),
        );
        for (final MapEntry(:key, :value) in answers.entries) {
          expect(UsageStatistics.catalog[key], containsAll(value), reason: '$key bei $number');
        }
      }
    }
    expect(UsageStatistics.catalog['goal'], FitnessGoal.values.map((goal) => goal.name));
    expect(UsageStatistics.catalog['sport'], TrainingSport.values.map((sport) => sport.name));
    expect(UsageStatistics.catalog['diet'], Diet.values.map((diet) => diet.name));
  });

  test('App und Worker kennen dieselben Fragen und Antworten', () {
    final file = File('../../worker/src/statistics-catalog.json');
    expect(jsonDecode(file.readAsStringSync()), UsageStatistics.catalog);
  });

  test('Auswertung: Klartext, feste Reihenfolge und Tabelle', () {
    final month = UsageMonth.fromJson({
      'month': '2027-03',
      'participants': 40,
      'answers': {
        'sport': {'bike': 10, 'run': 30},
        'platform': {'ios': 25},
      },
    })!;
    expect(month.rows.map((row) => row.$1), ['platform', 'sport']);
    expect(month.rows.last.$2, [('run', 30), ('bike', 10)]);
    expect(UsageStatistics.answer('sport', 'run'), 'Laufen');
    expect(UsageStatistics.answer('age', '30-39'), '30–39');
    expect(UsageMonth.csv([month]).split('\n'), [
      'month;question;answer;count',
      '2027-03;participants;all;40',
      '2027-03;platform;ios;25',
      '2027-03;sport;run;30',
      '2027-03;sport;bike;10',
    ]);
    expect(UsageMonth.fromJson({'month': 3}), isNull);
    for (final question in UsageStatistics.catalog.keys) {
      expect(UsageStatistics.title(question), isNot(question));
    }
  });
}
