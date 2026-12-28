import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = CalendarDay(2026, 11, 29);

GarminActivity workout(
  int id,
  CalendarDay day, {
  String type = 'running',
  double minutes = 60,
  double? load,
  DataProvider? provider,
  String name = 'Training',
  String time = '07:00:00',
}) => GarminActivity(id)
  ..typeKey = type
  ..name = name
  ..startLocal = '${day.iso} $time'
  ..durationSeconds = minutes * 60
  ..trainingLoad = load
  ..provider = provider;

GymItem gymItem(CalendarDay day, {int? minutes = 50}) => GymItem(
  id: day.iso,
  title: 'Push',
  start: DateTime(day.year, day.month, day.day, 18),
  minutes: minutes,
  sets: 12,
  volumeKg: 3000,
);

List<GarminActivity> garminSeason() => [
  for (var offset = 0; offset < 100; offset++)
    if (offset % 7 != 3)
      workout(
        1000 + offset,
        today.adding(-offset),
        type: offset % 5 == 0 ? 'strength_training' : 'running',
        minutes: 40 + offset % 4 * 15,
        load: offset % 6 == 0 ? null : 55 + offset % 9 * 11.3,
      ),
];

List<(CalendarDay, double, double, double, double)> formerCurve(List<GarminActivity> activities) {
  final loads = <CalendarDay, double>{};
  for (final activity in activities) {
    final load = activity.trainingLoad;
    if (load == null || load <= 0) continue;
    loads[activity.day!] = (loads[activity.day!] ?? 0) + load;
  }
  final first = loads.keys.reduce((a, b) => a <= b ? a : b);
  double round(double value) => (value * 10).roundToDouble() / 10;
  var (fitness, fatigue) = (0.0, 0.0);
  final result = <(CalendarDay, double, double, double, double)>[];
  for (var day = first; day <= today; day = day.adding(1)) {
    final load = loads[day] ?? 0;
    final form = fitness - fatigue;
    fitness += (load - fitness) / 42;
    fatigue += (load - fatigue) / 7;
    result.add((day, load, round(fitness), round(fatigue), round(form)));
  }
  return result;
}

List<(CalendarDay, double, double, double, double)> values(List<FormPoint> points) => [
  for (final point in points) (point.day, point.load, point.fitness, point.fatigue, point.form),
];

void main() {
  group('Fitness & Form ohne Uhr', () {
    test('eine Stunde lockerer Lauf aus Health zählt 60, Intervalle doppelt', () {
      final points = FitnessForm.seriesUntil([
        workout(-1, today.adding(-1)),
        workout(-2, today, name: 'Intervalle'),
      ], today: today);
      expect([for (final point in points) point.load], [60, 120]);
      expect([for (final point in points) point.estimated], [60, 120]);
      expect(FitnessForm.isMostlyEstimated(points), isTrue);
    });

    test('nur Garmin: Kurve bleibt Zahl für Zahl gleich, auch mit Gym-Einheiten der App', () {
      final activities = garminSeason();
      final gym = [for (var offset = 0; offset < 100; offset += 3) gymItem(today.adding(-offset))];
      final points = FitnessForm.seriesUntil(activities, gym: gym, today: today);
      expect(values(points), formerCurve(activities));
      expect(points.every((point) => point.estimated == 0), isTrue);
      expect(FitnessForm.isMostlyEstimated(points), isFalse);
    });

    test('Garmin ohne Belastung zählt nicht, auch nicht mit Dauer', () {
      expect(FitnessForm.seriesUntil([workout(1, today)], today: today), isEmpty);
      expect(FitnessForm.countedLoad(workout(-1, today, provider: DataProvider.garmin)).value, 0);
    });

    test('gemischt: Wert der Uhr und Schätzung je Aktivität', () {
      final points = FitnessForm.seriesUntil([
        workout(1, today.adding(-1), load: 90),
        workout(-1, today.adding(-1), minutes: 30, type: 'cycling', time: '18:00:00'),
        workout(-2, today, load: 75, minutes: 30, provider: DataProvider.polar),
      ], today: today);
      expect([for (final point in points) (point.load, point.estimated)], [(120, 30), (75, 0)]);
      expect(FitnessForm.isMostlyEstimated(points), isFalse);
    });

    test('Zweitaufzeichnung zählt einmal, ohne ihre Hauptaufzeichnung wieder', () {
      final main = workout(1, today, load: 90);
      final second = workout(-5, today, provider: DataProvider.whoop)..parallelOf = 1;
      expect(FitnessForm.seriesUntil([main, second], today: today).single.load, 90);
      expect(FitnessForm.seriesUntil([second], today: today).single.load, 60);
    });
  });

  group('Gym-Einheiten der App', () {
    test('zählen ohne Garmin mit ihren Minuten, ohne Ende mit 45', () {
      final points = FitnessForm.seriesUntil(
        const [],
        gym: [gymItem(today.adding(-1)), gymItem(today, minutes: null)],
        today: today,
      );
      expect([for (final point in points) (point.load, point.estimated)], [(50, 50), (45, 45)]);
    });

    test('zählen nicht neben einer Kraft-Aktivität desselben Tages', () {
      final points = FitnessForm.seriesUntil(
        [workout(-1, today, type: 'strength_training', minutes: 40)],
        gym: [gymItem(today), gymItem(today.adding(-1))],
        today: today,
      );
      expect([for (final point in points) point.load], [50, 40]);
    });

    test('zählen nicht, solange Garmin im Zeitraum Belastung liefert', () {
      final gym = [gymItem(today)];
      double last(int daysAgo) =>
          FitnessForm.seriesUntil([workout(1, today.adding(-daysAgo), load: 80)], gym: gym, today: today).last.load;
      expect(last(180), 0);
      expect(last(181), 50);
    });
  });

  group('Tagesampel und geschätzte Form', () {
    List<FormPoint> spike({required bool measured}) => FitnessForm.seriesUntil([
      for (var offset = 0; offset < 60; offset++)
        workout(
          measured ? offset + 1 : -offset - 1,
          today.adding(-offset),
          minutes: offset < 7 ? 240 : 30,
          load: measured ? (offset < 7 ? 240 : 30) : null,
        ),
    ], today: today);
    const rested = Recommendation(level: RecoveryLevel.normal, reasons: []);

    test('gemessen setzt die Form herab, geschätzt nicht', () {
      final measured = spike(measured: true);
      final estimated = spike(measured: false);
      expect(values(estimated), values(measured));
      expect(rested.limitedByForm(measured).level, RecoveryLevel.locker);
      expect(rested.limitedByForm(estimated), rested);
    });

    test('nur die letzten 42 Tage entscheiden', () {
      List<FormPoint> points(int estimatedDays) => [
        for (var offset = 99; offset >= 0; offset--)
          FormPoint(
            day: today.adding(-offset),
            load: 10,
            estimated: offset < estimatedDays || offset >= 42 ? 10 : 0,
            fitness: 10,
            fatigue: 10,
            form: 0,
          ),
      ];
      expect(FitnessForm.isMostlyEstimated(points(21)), isFalse);
      expect(FitnessForm.isMostlyEstimated(points(22)), isTrue);
      expect(FitnessForm.isMostlyEstimated(const []), isFalse);
    });
  });

  group('Wochenbericht', () {
    final sunday = today.adding(-7);

    test('nimmt Schätzung und Gym-Einheiten', () {
      final report = WeeklyReport.lastWeek(
        activities: [workout(-1, sunday)],
        days: const [],
        gymDays: [sunday.adding(-1)],
        gym: [gymItem(sunday.adding(-1)), gymItem(sunday.adding(-8))],
        today: today,
      );
      expect(report.monday, sunday.adding(-6));
      expect((report.week.load, report.previous.load), (110, 50));
    });

    test('mit Garmin unverändert, auch in einer Woche ohne Belastung der Uhr', () {
      final report = WeeklyReport.lastWeek(
        activities: [workout(1, sunday), workout(2, sunday.adding(-7), load: 81), workout(3, sunday, load: 40.4)],
        days: const [],
        gymDays: [sunday.adding(-1)],
        gym: [gymItem(sunday.adding(-1))],
        today: today,
      );
      expect((report.week.load, report.previous.load), (40, 81));
      final pause = WeeklyReport.lastWeek(
        activities: [workout(2, sunday.adding(-30), load: 81)],
        days: const [],
        gymDays: [sunday],
        gym: [gymItem(sunday)],
        today: today,
      );
      expect(pause.week.load, 0);
    });
  });

  test('Hinweis „zählt nicht“ nur, wenn die Aktivität nicht zählt', () {
    bool hint(GarminActivity activity) => ActivityFeed.missing(activity).any((note) => note.contains('Fitness & Form'));
    expect(hint(workout(1, today)), isTrue);
    expect(hint(workout(-1, today)), isFalse);
    expect(hint(workout(-1, today, provider: DataProvider.whoop)), isFalse);
    expect(hint(workout(-1, today, minutes: 0)), isTrue);
  });

  group('Werte nur von Uhren', () {
    MorningReport report(DailyMetrics Function(DailyMetrics day) old, {int age = 29}) => MorningReport.make(
      days: [
        old(DailyMetrics(today.adding(-age))),
        DailyMetrics(today)
          ..sleepSeconds = 8 * 3600
          ..restingHeartRate = 50,
      ],
      today: today,
      sleep: SleepSettings(),
    );
    Set<MorningMetric> metrics(MorningReport report) => {for (final item in report.items) item.metric};

    test('ohne Wert in 30 Tagen fehlen Energiereserve und Stress ganz', () {
      final without = report((day) => day);
      expect(metrics(without), isNot(contains(MorningMetric.bodyBattery)));
      expect(metrics(without), isNot(contains(MorningMetric.stress)));
      expect(without.missing, isNot(contains('Stress')));
      expect(without.missing, contains('HRV'));
    });

    test('ein Wert vor 29 Tagen reicht, vor 30 nicht mehr', () {
      DailyMetrics measured(DailyMetrics day) => day
        ..bodyBatteryHigh = 80
        ..stressAverage = 30;
      expect(report(measured).missing, containsAll(['Body Battery', 'Stress']));
      expect(metrics(report(measured, age: 30)), isNot(contains(MorningMetric.bodyBattery)));
    });

    test('Trainingsbereitschaft getrennt von den anderen', () {
      final watch = WatchValues.recent([DailyMetrics(today)..trainingReadiness = 60], today: today);
      expect((watch.readiness, watch.bodyBattery, watch.stress), (true, false, false));
    });
  });

  test('Haltezeit ist kein Volumen; eigene Halteübungen bleiben', () {
    LoggedExercise exercise(String id, double weight, int reps) => LoggedExercise(
      exerciseID: id,
      name: id,
      group: MuscleGroup.core,
      sets: [LoggedSet(reps: reps, weightKg: weight)],
    );
    GymSession session(List<LoggedExercise> exercises) =>
        GymSession(workoutKey: null, title: 'Core', start: DateTime(2026, 11, 29), exercises: exercises);
    expect(session([exercise('plank', 10, 60)]).volumeKg, 0);
    expect(session([exercise('plank', 10, 60), exercise('bankdruecken', 50, 10)]).volumeKg, 500);
    expect(session([exercise('eigene_halteuebung', 10, 60)]).volumeKg, 600);
    expect(session([exercise('seitstuetz', 5, 30)]).volumeKg, 0);
  });
}
