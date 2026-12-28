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

  group('Erholung, Ernährung, Woche', () {
    WidgetRingValue ring(String value) => WidgetRingValue(value: value, fraction: 0.5, status: KpiStatus.values.first);
    WidgetHealth health(HealthMetric metric, String? value) =>
        WidgetHealth(metric: metric, value: value, gauge: null, status: MorningStatus.normal, note: '');

    test('Erholung mit Einheiten ausgeschrieben, fehlende Werte weggelassen', () {
      final snapshot = _snapshot(headline: 'Bereit für Intervalle')
        ..vitals = WidgetVitals(recovery: ring('69 %'), strain: ring('–'), sleep: ring('7,4 h'))
        ..health = [
          health(HealthMetric.hrv, '62 ms'),
          health(HealthMetric.restingHeartRate, '48 bpm'),
          health(HealthMetric.bodyBattery, null),
        ];
      expect(
        VoiceAnswers.recovery(snapshot),
        'Erholung 69 %, Schlaf 7,4 Stunden, HRV 62 Millisekunden, Ruhepuls 48 Schläge pro Minute. '
        'Bereit für Intervalle.',
      );
      expect(VoiceAnswers.recovery(_snapshot()), 'Für heute liegen noch keine Erholungswerte vor.');
    });

    test('Ernährung: übrig, Eiweiß, Wasser', () {
      final snapshot = _snapshot(
        nutrition: WidgetNutrition(
          kcal: 1500,
          kcalTarget: 2300,
          protein: 92.4,
          proteinTarget: 140,
          waterMilliliters: 1250,
          waterTarget: 2500,
          lastMeal: null,
        ),
      );
      expect(
        VoiceAnswers.nutrition(snapshot),
        'Gegessen: 1.500 von 2.300 Kalorien. Noch 800 Kalorien übrig. Eiweiß 92 von 140 Gramm. '
        'Getrunken: 1,3 von 2,5 Litern.',
      );
      expect(VoiceAnswers.nutrition(_snapshot()), 'Heute ist noch nichts eingetragen.');
    });

    test('Woche', () {
      final snapshot = WidgetSnapshot(
        createdAt: DateTime(2026, 12, 21),
        day: CalendarDay(2026, 12, 21),
        today: const WidgetToday(level: null, headline: '', week: '3/5 Einheiten · 140/210 min'),
        nutrition: null,
        gym: WidgetGym(
          next: null,
          nextDetail: null,
          running: false,
          runningTitle: null,
          last: null,
          weekDone: 1,
          weekPlanned: 2,
        ),
        health: const [],
        streak: const WidgetStreak(days: 12, activeToday: true),
      );
      expect(
        VoiceAnswers.week(snapshot),
        'Diese Woche: 3 von 5 Einheiten, 140 von 210 Minuten. Krafteinheiten: 1 von 2. Serie: 12 Tage.',
      );
      expect(VoiceAnswers.week(_snapshot()), 'Für diese Woche ist noch nichts geplant.');
    });
  });

  group('Wasser und Gewicht', () {
    test('Wasser', () {
      expect(
        VoiceAnswers.waterLogged(250, total: 1500, target: 2500),
        '250 Milliliter Wasser eingetragen. Getrunken: 1,5 von 2,5 Litern.',
      );
      expect(VoiceAnswers.waterLogged(500), '500 Milliliter Wasser eingetragen.');
    });

    test('Wasser in US-Maßen, deutsch und englisch', () {
      Units.system = UnitSystem.imperial;
      addTearDown(() {
        Units.system = UnitSystem.metric;
        L10n.language = AppLanguage.german;
      });
      expect(
        VoiceAnswers.waterLogged(237, total: 1500, target: 2600),
        '8 Flüssigunzen Wasser eingetragen. Getrunken: 51 von 88 Flüssigunzen.',
      );
      expect(VoiceAnswers.waterLogged(473, total: 473), endsWith('Getrunken: 16 Flüssigunzen.'));
      expect(VoiceAnswers.waterOutOfRange, contains('zwischen 2 und 100 Flüssigunzen'));
      expect(VoiceAnswers.nutrition(_snapshot(nutrition: _nutrition(0, null))), contains('0 Flüssigunzen'));
      L10n.language = AppLanguage.english;
      expect(
        VoiceAnswers.waterLogged(237, total: 1500, target: 2600),
        '8 fluid ounces of water logged. Drunk: 51 of 88 fluid ounces.',
      );
    });

    test('Gewicht mit Vergleich zur letzten Wägung', () {
      final today = CalendarDay(2026, 12, 21);
      WeightEntry entry(CalendarDay day, double kg) =>
          WeightEntry(day: day, kilograms: kg, source: WeightSource.manual);
      expect(
        VoiceAnswers.weightLogged(72.4, previous: entry(today.adding(-1), 72.9), today: today),
        'Gewicht 72,4 Kilogramm eingetragen. 0,5 Kilogramm weniger als gestern.',
      );
      expect(
        VoiceAnswers.weightLogged(73, previous: entry(CalendarDay(2026, 12, 18), 72.4), today: today),
        'Gewicht 73 Kilogramm eingetragen. 0,6 Kilogramm mehr als am 18.12.',
      );
      expect(
        VoiceAnswers.weightLogged(72.4, previous: entry(today.adding(-1), 72.4), today: today),
        endsWith('Gleich wie gestern.'),
      );
      expect(VoiceAnswers.weightLogged(70), 'Gewicht 70 Kilogramm eingetragen.');
    });
  });
}
