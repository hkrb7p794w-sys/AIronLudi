import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

WidgetSnapshot _snapshot({List<WidgetSession> sessions = const [], String headline = '', WidgetNutrition? nutrition}) =>
    WidgetSnapshot(
      createdAt: DateTime(2026, 12, 21, 7),
      day: CalendarDay(2026, 12, 21),
      today: WidgetToday(level: null, headline: headline, sessions: sessions),
      nutrition: nutrition,
      gym: null,
      health: const [],
    );

WidgetNutrition _nutrition(double kcal, double? target) => WidgetNutrition(
  kcal: kcal,
  kcalTarget: target,
  protein: 0,
  proteinTarget: null,
  waterMilliliters: 0,
  waterTarget: null,
  lastMeal: null,
);

const _ride = WidgetSession(title: 'Rad', target: '60 min · Zone 2', done: false, symbol: 'bicycle');
const _gym = WidgetSession(title: 'Push', target: '', done: false, symbol: 'dumbbell');
const _run = WidgetSession(title: 'Laufen', target: '30 min', done: true, symbol: 'figure.run');

void main() {
  group('VoiceAnswers.today', () {
    test('ohne Einheit', () {
      expect(VoiceAnswers.today(_snapshot()), 'Heute steht keine Einheit an.');
    });

    test('offene Einheiten, erledigte gezählt, Ampel und Kalorien', () {
      final answer = VoiceAnswers.today(
        _snapshot(sessions: [_run, _ride, _gym], headline: 'Locker bleiben', nutrition: _nutrition(1240.4, 2300)),
      );
      expect(
        answer,
        'Heute steht an: Rad, 60 min, Zone 2 und Push. Erledigt: 1. Locker bleiben. '
        'Gegessen: 1.240 von 2.300 Kalorien.',
      );
    });

    test('alles erledigt', () {
      expect(VoiceAnswers.today(_snapshot(sessions: [_run])), 'Deine Einheit heute ist erledigt.');
      expect(
        VoiceAnswers.today(_snapshot(sessions: [_run, _run], headline: 'Gut gemacht!')),
        'Alle 2 Einheiten heute sind erledigt. Gut gemacht!',
      );
    });

    test('ohne Kalorienziel', () {
      expect(VoiceAnswers.today(_snapshot(nutrition: _nutrition(500, null))), endsWith('Gegessen: 500 Kalorien.'));
    });
  });

  group('VoiceAnswers.mealLogged', () {
    test('mit Rest des Tages', () {
      expect(
        VoiceAnswers.mealLogged(
          title: 'Müsli',
          kcal: 452.6,
          category: MealCategory.breakfast,
          kcalToday: 800,
          kcalTarget: 2300,
        ),
        'Eingetragen: Müsli, 453 Kalorien, als Frühstück. Heute noch 1.500 Kalorien übrig.',
      );
    });

    test('über dem Ziel und ohne Ziel', () {
      expect(
        VoiceAnswers.mealLogged(
          title: 'Pizza',
          kcal: 900,
          category: MealCategory.dinner,
          kcalToday: 2500,
          kcalTarget: 2300,
        ),
        endsWith('Heute 200 Kalorien über dem Ziel.'),
      );
      expect(
        VoiceAnswers.mealLogged(title: 'Apfel', kcal: 80, category: MealCategory.snack),
        'Eingetragen: Apfel, 80 Kalorien, als ${MealCategory.snack.label}.',
      );
    });
  });

  test('VoiceAnswers.mealPending', () {
    expect(VoiceAnswers.mealPending(''), 'Das konnte ich gerade nicht auswerten. Ich trage es nach, sobald es geht.');
    expect(VoiceAnswers.mealPending('Offline'), contains('(Offline)'));
  });
}
