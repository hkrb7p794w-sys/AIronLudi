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
      final points = FitnessForm.seriesUntil(
        [workout(-1, today.adding(-1)), workout(-2, today, name: 'Intervalle')],
        today: today,
        gym: const [],
      );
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
      expect(FitnessForm.seriesUntil([workout(1, today)], today: today, gym: const []), isEmpty);
      expect(FitnessForm.countedLoad(workout(-1, today, provider: DataProvider.garmin)).value, 0);
    });

    test('gemischt: Wert der Uhr und Schätzung je Aktivität', () {
      final points = FitnessForm.seriesUntil(
        [
          workout(1, today.adding(-1), load: 90),
          workout(-1, today.adding(-1), minutes: 30, type: 'cycling', time: '18:00:00'),
          workout(-2, today, load: 75, minutes: 30, provider: DataProvider.polar),
        ],
        today: today,
        gym: const [],
      );
      expect([for (final point in points) (point.load, point.estimated)], [(120, 30), (75, 0)]);
      expect(FitnessForm.isMostlyEstimated(points), isFalse);
    });

    test('ein einzelner Lauf ergibt keine Einstufung, weder geschätzt noch gemessen', () {
      List<FormPoint> single(int id, double? load) => FitnessForm.seriesUntil(
        [workout(id, today.adding(-1), load: load)],
        gym: const [],
        today: today,
      );
      expect(FitnessForm.zone(single(-1, null)), isNull);
      expect(FitnessForm.zone(single(1, 60)), isNull);
      expect(FitnessForm.zone(const []), isNull);
    });

    test('eine Einstufung gibt es ab 42 Tagen, geschätzt wie gemessen', () {
      List<FormPoint> daily(int days, {bool measured = false}) => FitnessForm.seriesUntil(
        [
          for (var offset = 0; offset < days; offset++)
            workout(measured ? offset + 1 : -offset - 1, today.adding(-offset), load: measured ? 60 : null),
        ],
        gym: const [],
        today: today,
      );
      expect(FitnessForm.zone(daily(41)), isNull);
      expect(FitnessForm.zone(daily(42)), isNotNull);
      expect(FitnessForm.zone(daily(41, measured: true)), isNull);
      expect(FitnessForm.zone(daily(42, measured: true)), isNotNull);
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

    test('zählen erst ab dem 43. Tag vor und nach einer Belastung von Garmin', () {
      double load({required int gymAgo, required int garminAgo, double? garminLoad = 80}) => FitnessForm.series(
        [workout(1, today.adding(-garminAgo), load: garminLoad)],
        gym: [gymItem(today.adding(-gymAgo))],
        from: today.adding(-100),
        to: today,
      ).singleWhere((point) => point.day == today.adding(-gymAgo)).load;
      expect(load(gymAgo: 0, garminAgo: 42), 0);
      expect(load(gymAgo: 0, garminAgo: 43), 50);
      expect(load(gymAgo: 42, garminAgo: 0), 0);
      expect(load(gymAgo: 43, garminAgo: 0), 50);
      expect(load(gymAgo: 0, garminAgo: 10, garminLoad: null), 50);
    });

    test('nach dem Ablegen der Garmin zählt jede Einheit für sich', () {
      final points = FitnessForm.seriesUntil(
        [workout(1, today.adding(-60), load: 80)],
        gym: [
          for (final daysAgo in [50, 20, 10, 0]) gymItem(today.adding(-daysAgo)),
        ],
        today: today,
      );
      expect(
        [
          for (final point in points)
            if (point.load > 0) (point.day.daysUntil(today), point.load),
        ],
        [(60, 80), (10, 50), (0, 50)],
      );
    });
  });

  group('Tagesampel und geschätzte Form', () {
    List<FormPoint> spike({required bool measured}) => FitnessForm.seriesUntil(
      [
        for (var offset = 0; offset < 60; offset++)
          workout(
            measured ? offset + 1 : -offset - 1,
            today.adding(-offset),
            minutes: offset < 7 ? 240 : 30,
            load: measured ? (offset < 7 ? 240 : 30) : null,
          ),
      ],
      today: today,
      gym: const [],
    );
    const rested = Recommendation(level: RecoveryLevel.normal, reasons: []);

    test('gemessen setzt die Form herab, geschätzt nicht', () {
      final measured = spike(measured: true);
      final estimated = spike(measured: false);
      expect(values(estimated), values(measured));
      expect(rested.limitedByForm(measured).level, RecoveryLevel.locker);
      expect(rested.limitedByForm(estimated), rested);
    });

    test('Morgenbericht: geschätzte sehr hohe Belastung ist keine Auffälligkeit', () {
      MorningItem load(List<FormPoint> points) => MorningReport.make(
        days: [DailyMetrics(today)..sleepSeconds = 8 * 3600],
        today: today,
        sleep: SleepSettings(),
        form: points.last,
        formSeries: points,
      ).items.singleWhere((item) => item.metric == MorningMetric.load);
      final measured = load(spike(measured: true));
      expect((measured.status, measured.note), (MorningStatus.attention, 'Sehr hohe Belastung in den letzten Tagen.'));
      final estimated = load(spike(measured: false));
      expect(measured.value, 'Sehr hohe Belastung');
      expect(estimated.value, 'Sehr hoch (geschätzt)');
      expect(
        (estimated.status, estimated.note),
        (MorningStatus.normal, 'Aus Dauer und Intensität deiner Trainings geschätzt.'),
      );
    });

    test('Morgenbericht: Belastung unter 42 Tagen ist da, nur noch nicht eingeordnet', () {
      final points = FitnessForm.seriesUntil([workout(-1, today.adding(-10))], gym: const [], today: today);
      final report = MorningReport.make(days: const [], today: today, sleep: SleepSettings(), formSeries: points);
      final item = report.items.single;
      expect((item.metric, item.value, item.status), (MorningMetric.load, null, MorningStatus.normal));
      expect(item.note, 'Einordnung ab 42 Tagen nach dem ersten Training.');
      expect(report.missing, isEmpty);
    });

    test('KI erfährt, dass die Form geschätzt ist', () {
      List<String> lines({required bool estimated}) => ChatContext.lines(
        ChatFacts(profile: UserProfile(), privacy: PrivacyMode.reduced)
          ..formZone = FormZone.high
          ..formIsEstimated = estimated,
      );
      expect(lines(estimated: false), contains('Form (Fitness gegen Ermüdung): Sehr hohe Belastung.'));
      expect(
        lines(estimated: true).singleWhere((line) => line.startsWith('Form')),
        contains('geschätzt, nicht gemessen'),
      );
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
      expect((report.week.isLoadEstimated, report.previous.isLoadEstimated), (true, true));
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
      expect((report.week.isLoadEstimated, report.previous.isLoadEstimated), (false, false));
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
      expect(without.items.map((item) => item.metric), isNot(contains(MorningMetric.hrv)));
    });

    test('Zeilen der Nacht: fehlend nur mit einem Wert in 30 Tagen, sonst gar nicht', () {
      DailyMetrics scored(DailyMetrics day) => day
        ..sleepScore = 80
        ..hrvLastNightAverage = 55;
      expect(report(scored).missing, containsAll(['Schlafqualität', 'HRV']));
      final old = metrics(report(scored, age: 30));
      expect(old, isNot(contains(MorningMetric.sleepQuality)));
      expect(old, isNot(contains(MorningMetric.hrv)));
      expect(old, containsAll([MorningMetric.sleepDuration, MorningMetric.restingHeartRate, MorningMetric.recovery]));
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
    double history(String id) => GymStats.history(
      id,
      sessions: [
        session([exercise(id, 10, 60)]),
      ],
    ).single.volumeKg;
    expect(history('plank'), 0);
    expect(history('eigene_halteuebung'), 600);
    expect(history('bankdruecken'), 600);
  });
}
