import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => L10n.language = AppLanguage.english);
  tearDown(() => L10n.language = AppLanguage.german);

  final day = CalendarDay(2026, 12, 25);

  test('Tagesampel und ihre Gründe stehen auf Englisch', () {
    final result = RecoveryEvaluator.evaluate(
      DailyMetrics(day)
        ..restingHeartRate = 60
        ..sleepSeconds = 4 * 3600,
      restingHeartRate7DayAverage: 50,
    );
    expect(result.level, RecoveryLevel.pause);
    expect(result.label, 'Rest day or very easy');
    expect(result.reasons, ['Resting heart rate 60 bpm, 10 above your 7-day average', 'only 4 h sleep']);
  });

  test('Reduzierter Datenschutz verrät auch auf Englisch keine Werte', () {
    final metrics = DailyMetrics(day)
      ..restingHeartRate = 60
      ..sleepSeconds = 5.5 * 3600
      ..trainingReadiness = 20;
    final reasons = CoachingNote.neutralReasons(
      RecoveryEvaluator.evaluate(
        metrics,
        restingHeartRate7DayAverage: 50,
        hrvTrend: const HrvTrend(weekAverage: 40, baselineAverage: 55, baselineLow: 50),
      ),
      metrics,
    );
    expect(reasons, hasLength(4));
    expect(reasons.map((reason) => reason.replaceAll('7-Tage', '')), everyElement(isNot(matches(r'\d'))));
  });

  test('Eigene Gewohnheiten bleiben, Vorschläge werden übersetzt und deutsch gespeichert', () {
    expect(Habit.suggestions.first.name, 'Drank alcohol');
    const own = Habit(id: 'x', name: 'Eisbad');
    final log = const HabitLog().choosing(Habit.suggestions.first, chosen: true).choosing(own, chosen: true);
    expect(own.name, 'Eisbad');
    expect(log.toJson().toString(), contains('Alkohol getrunken'));
  });

  test('Ansagen und Namen der Aufzeichnung', () {
    expect(TrackCues.halfway.speech, 'Halfway there.');
    expect(TrackSport.run.titleAt(DateTime(2026, 12, 25, 7)), 'Morning Run');
  });

  test('Erklärungen finden ihre Begriffe auch auf Englisch', () {
    final guide = UnitGuides.guideForSlot(const SessionSlot(TrainingSport.run, SessionIntensity.long));
    expect(guide.purpose, startsWith('The key session'));
    expect(guide.steps.first, 'Run calmly in zone 2, evenly over the whole distance.');
    final german = L10n.inGerman(
      () => UnitGuides.guideForSlot(const SessionSlot(TrainingSport.run, SessionIntensity.long)).terms.length,
    );
    expect(guide.terms, hasLength(german));
  });
}
