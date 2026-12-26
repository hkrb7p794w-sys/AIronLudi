import '../l10n/l10n.dart';
import '../nutrition/nutrition_settings.dart';
import '../profile/user_profile.dart';

/// Was die freiwillige Statistik vom Gerät braucht. Bewusst nicht dabei: Gewicht, Erkrankungen, Texte und alles aus Health
/// oder verbundenen Diensten (Apple und Google verbieten, solche Werte dafür zu nutzen).
final class UsageFacts {
  const UsageFacts({
    required this.isIOS,
    required this.isEnglish,
    required this.hasPlus,
    required this.monthsSinceStart,
    required this.profile,
    required this.hasAccount,
    required this.allowsAI,
    required this.diaryDays,
    required this.gymSessions,
    required this.recordings,
    required this.indoorRides,
    required this.errors,
    this.age,
    this.isFemale,
    this.diet,
  });

  final bool isIOS;
  final bool isEnglish;
  final bool hasPlus;
  final int monthsSinceStart;
  final UserProfile profile;
  final bool hasAccount;
  final bool allowsAI;
  final int? age;
  final bool? isFemale;
  final Diet? diet;

  /// Zeitraum: die letzten [UsageStatistics.days] Tage.
  final int diaryDays;
  final int gymSessions;
  final int recordings;
  final int indoorRides;
  final int errors;
}

/// Freiwillige, anonyme Statistik der Store-Ausgabe: grobe Antworten statt Werten. Der Worker zählt sie nur zusammen
/// (`worker/src/statistics.ts`); er kennt genau die Fragen und Antworten aus [catalog] und verwirft den Rest.
abstract final class UsageStatistics {
  static const days = 28;

  static const catalog = <String, List<String>>{
    'platform': ['ios', 'android'],
    'language': ['de', 'en'],
    'plan': ['free', 'plus'],
    'since': ['0', '1-2', '3-5', '6-11', '12+'],
    'age': ['18-29', '30-39', '40-49', '50-59', '60+'],
    'sex': ['female', 'male'],
    'goal': ['loseWeight', 'loseAndBuild', 'buildMuscle', 'gainWeight', 'improveFitness', 'maintain'],
    'sport': ['run', 'strength', 'bike', 'swim', 'other'],
    'days': ['0-1', '2-3', '4-5', '6-7'],
    'diet': ['omnivore', 'pescetarian', 'vegetarian', 'vegan'],
    'tracker': ['yes', 'no'],
    'ai': ['yes', 'no'],
    'account': ['yes', 'no'],
    'diary': ['0', '1-7', '8-14', '15-21', '22-28'],
    'gym': ['0', '1-4', '5-12', '13+'],
    'recording': ['0', '1-4', '5-12', '13+'],
    'indoor': ['0', '1-4', '5-12', '13+'],
    'errors': ['0', '1-4', '5+'],
  };

  /// Überschrift einer Frage in der Auswertung des Betreibers.
  static String title(String question) => switch (question) {
    'platform' => tr('Gerät'),
    'language' => tr('Sprache'),
    'plan' => tr('Abo'),
    'since' => tr('Dabei seit (Monate)'),
    'age' => tr('Alter'),
    'sex' => tr('Geschlecht'),
    'goal' => tr('Ziel'),
    'sport' => tr('Sportarten'),
    'days' => tr('Trainingstage je Woche'),
    'diet' => tr('Ernährung'),
    'tracker' => tr('Fitness-Tracker'),
    'ai' => tr('KI eingeschaltet'),
    'account' => tr('Konto'),
    'diary' => tr('Tagebuch: Tage in 4 Wochen'),
    'gym' => tr('Gym: Einheiten in 4 Wochen'),
    'recording' => tr('Aufzeichnungen in 4 Wochen'),
    'indoor' => tr('Fahrten drinnen in 4 Wochen'),
    'errors' => tr('Fehler in 4 Wochen'),
    _ => question,
  };

  /// Antwort im Klartext; Stufen wie „1-4“ stehen für sich.
  static String answer(String question, String value) => switch ((question, value)) {
    ('platform', 'ios') => 'iPhone',
    ('platform', 'android') => 'Android',
    ('language', 'de') => 'Deutsch',
    ('language', 'en') => 'English',
    ('plan', 'free') => tr('Kostenlos'),
    ('plan', 'plus') => tr('Mit Abo'),
    ('sex', 'female') => tr('Weiblich'),
    ('sex', 'male') => tr('Männlich'),
    ('goal', _) => FitnessGoal.values.asNameMap()[value]?.label ?? value,
    ('sport', _) => TrainingSport.values.asNameMap()[value]?.label ?? value,
    ('diet', _) => Diet.values.asNameMap()[value]?.label ?? value,
    (_, 'yes') => tr('Ja'),
    (_, 'no') => tr('Nein'),
    _ => value.replaceAll('-', '–'),
  };

  static Map<String, List<String>> answers(UsageFacts facts) {
    final profile = facts.profile;
    String yes(bool value) => value ? 'yes' : 'no';
    // Unter 18 ist die App nicht gedacht, und eine Angabe darunter wäre eine besonders kleine Gruppe.
    final age = switch (facts.age) {
      null || < 18 => null,
      < 30 => '18-29',
      < 40 => '30-39',
      < 50 => '40-49',
      < 60 => '50-59',
      _ => '60+',
    };
    final sex = switch (facts.isFemale) {
      null => null,
      true => 'female',
      false => 'male',
    };
    return {
      'platform': [facts.isIOS ? 'ios' : 'android'],
      'language': [facts.isEnglish ? 'en' : 'de'],
      'plan': [facts.hasPlus ? 'plus' : 'free'],
      'since': [
        switch (facts.monthsSinceStart) {
          <= 0 => '0',
          < 3 => '1-2',
          < 6 => '3-5',
          < 12 => '6-11',
          _ => '12+',
        },
      ],
      'age': ?(age == null ? null : [age]),
      'sex': ?(sex == null ? null : [sex]),
      'goal': [profile.goal.name],
      if (profile.sports.isNotEmpty) 'sport': [for (final sport in profile.sports.toSet()) sport.name],
      'days': [
        switch (profile.schedule.trainingDays.length) {
          < 2 => '0-1',
          < 4 => '2-3',
          < 6 => '4-5',
          _ => '6-7',
        },
      ],
      'diet': ?(facts.diet == null ? null : [facts.diet!.name]),
      'tracker': ?(profile.tracker.usesTracker == null ? null : [yes(profile.tracker.usesTracker!)]),
      'ai': [yes(facts.allowsAI)],
      'account': [yes(facts.hasAccount)],
      'diary': [
        switch (facts.diaryDays) {
          <= 0 => '0',
          < 8 => '1-7',
          < 15 => '8-14',
          < 22 => '15-21',
          _ => '22-28',
        },
      ],
      'gym': [_often(facts.gymSessions)],
      'recording': [_often(facts.recordings)],
      'indoor': [_often(facts.indoorRides)],
      'errors': [
        switch (facts.errors) {
          <= 0 => '0',
          < 5 => '1-4',
          _ => '5+',
        },
      ],
    };
  }

  static String _often(int count) => switch (count) {
    <= 0 => '0',
    < 5 => '1-4',
    < 13 => '5-12',
    _ => '13+',
  };
}

/// Summen eines Monats, wie sie der Worker dem Betreiber zeigt.
final class UsageMonth {
  const UsageMonth({required this.month, required this.participants, required this.answers});

  /// `JJJJ-MM`.
  final String month;
  final int participants;
  final Map<String, Map<String, int>> answers;

  static UsageMonth? fromJson(Object? json) {
    if (json case {
      'month': final String month,
      'participants': final int participants,
      'answers': final Map<Object?, Object?> raw,
    }) {
      return UsageMonth(
        month: month,
        participants: participants,
        answers: {
          for (final MapEntry(:key, :value) in raw.entries)
            if (key is String && value is Map)
              key: {
                for (final MapEntry(key: answer, value: count) in value.entries)
                  if (answer is String && count is int) answer: count,
              },
        },
      );
    }
    return null;
  }

  /// Fragen in fester Reihenfolge, Antworten in der des Katalogs; was der Worker weglässt, fehlt.
  Iterable<(String question, List<(String answer, int count)>)> get rows sync* {
    for (final MapEntry(key: question, value: values) in UsageStatistics.catalog.entries) {
      final counts = answers[question];
      if (counts == null) continue;
      yield (
        question,
        [
          for (final value in values)
            if (counts[value] case final count?) (value, count),
        ],
      );
    }
  }

  /// Für Tabellenprogramme: Monat, Frage, Antwort, Anzahl.
  static String csv(Iterable<UsageMonth> months) => [
    'month;question;answer;count',
    for (final month in months) ...[
      '${month.month};participants;all;${month.participants}',
      for (final (question, answers) in month.rows)
        for (final (answer, count) in answers) '${month.month};$question;$answer;$count',
    ],
  ].join('\n');
}
