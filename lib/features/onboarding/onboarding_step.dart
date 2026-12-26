import 'package:coach_core/coach_core.dart';

/// Schritte des Assistenten.
enum OnboardingStep {
  sports('Was trainierst du?'),
  goal('Was ist dein Ziel?'),
  priorities('Was ist dir wichtig?'),
  focus('Worauf bereitest du dich vor?'),
  level('Wie viel Erfahrung hast du?'),
  body('Über dich'),
  schedule('Dein Wochenplan'),
  tracker('Hast du einen Fitness-Tracker?'),
  summary('Alles bereit');

  const OnboardingStep(this._title);

  final String _title;
  String get title => tr(_title);
}
