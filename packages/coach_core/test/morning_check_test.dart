import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const _today = CalendarDay(2026, 12, 28);

MorningCheckLog _log({int minutes = 480, MorningFeeling feeling = MorningFeeling.good, CalendarDay day = _today}) =>
    const MorningCheckLog().saving(MorningCheck(day: day, sleepMinutes: minutes, feeling: feeling));

TodayState _state(MorningCheckLog log, [List<DailyMetrics> days = const []]) => RecoveryEvaluator.today(
  days: log.applyTo(days, today: _today),
  form: const [],
  today: _today,
);

void main() {
  const reason = 'Deine Angabe: 4 h 30 min Schlaf · Müde';

  test('Stufen des Gefühls: 1 Pause, 2 locker, 3 bis 5 stufen nicht herab; die Begründung nennt die Angabe', () {
    for (final (feeling, level, label) in [
      (MorningFeeling.exhausted, RecoveryLevel.pause, 'Erschöpft'),
      (MorningFeeling.tired, RecoveryLevel.locker, 'Müde'),
      (MorningFeeling.okay, RecoveryLevel.normal, 'Okay'),
      (MorningFeeling.good, RecoveryLevel.normal, 'Gut'),
      (MorningFeeling.fresh, RecoveryLevel.normal, 'Topfit'),
    ]) {
      final state = _state(_log(feeling: feeling));
      expect((state.isKnown, state.level), (true, level), reason: label);
      expect(state.recommendation.reasons, ['Deine Angabe: 8 h 0 min Schlaf · $label']);
    }
    expect(MorningFeeling.values, hasLength(5));
  });

  test('Eingegebene Schlafdauer: unter 5 h Pause, unter 6 h locker', () {
    for (final (minutes, level) in [
      (285, RecoveryLevel.pause),
      (300, RecoveryLevel.locker),
      (345, RecoveryLevel.locker),
      (360, RecoveryLevel.normal),
    ]) {
      expect(
        _state(_log(minutes: minutes, feeling: MorningFeeling.fresh)).level,
        level,
        reason: '$minutes',
      );
    }
  });

  test('Gemessener Schlaf von heute ersetzt den eingegebenen, das Gefühl hebt nie an', () {
    final measured = DailyMetrics(_today)..sleepSeconds = 4.5 * 3600;
    final fresh = _state(_log(feeling: MorningFeeling.fresh), [measured]);
    expect(fresh.metrics?.sleepSeconds, 4.5 * 3600);
    expect(fresh.metrics?.sleepIsReported, isFalse);
    expect(fresh.level, RecoveryLevel.pause);
    expect(fresh.recommendation.reasons, ['Deine Angabe: Topfit', 'nur 4,5 h Schlaf']);

    final good = DailyMetrics(_today)
      ..sleepSeconds = 8 * 3600
      ..trainingReadiness = 90;
    expect(_state(_log(minutes: 240), [good]).level, RecoveryLevel.normal);
    expect(_state(_log(feeling: MorningFeeling.tired), [good]).level, RecoveryLevel.locker);
    expect(measured.morningCheck, isNull);
  });

  test('Die Eingabe von heute schlägt Messwerte von gestern, die Eingabe von gestern zählt heute nicht', () {
    final yesterday = DailyMetrics(_today.adding(-1))
      ..sleepSeconds = 4 * 3600
      ..hrvStatus = 'LOW';
    expect(_state(const MorningCheckLog(), [yesterday]).level, RecoveryLevel.pause);
    final state = _state(_log(), [yesterday]);
    expect((state.metrics?.day, state.level), (_today, RecoveryLevel.normal));

    final old = _log(day: _today.adding(-1), feeling: MorningFeeling.exhausted);
    expect(_state(old).isKnown, isFalse);
  });

  test('HRV früherer Nächte bestimmt die Ampel neben der Eingabe nicht mit', () {
    final days = [
      for (var offset = 1; offset <= 40; offset++)
        DailyMetrics(_today.adding(-offset))..hrvLastNightAverage = offset <= 7 ? 30 : 60 + offset % 3,
    ];
    expect(HrvTrend.of(days, day: _today)?.isBelowBaseline, isTrue);
    expect(_state(_log(), days).level, RecoveryLevel.normal);
  });

  test('Gefragt wird nur ohne Schlafdauer, Bereitschaft und Energiereserve von heute', () {
    const log = MorningCheckLog();
    bool asks(List<DailyMetrics> days, [MorningCheckLog log = log]) => log.asks(days, today: _today);
    expect(asks([]), isTrue);
    expect(asks([DailyMetrics(_today)..steps = 900]), isTrue);
    expect(asks([DailyMetrics(_today.adding(-1))..sleepSeconds = 28800]), isTrue);
    for (final measured in [
      DailyMetrics(_today)..sleepSeconds = 28800,
      DailyMetrics(_today)..trainingReadiness = 60,
      DailyMetrics(_today)..bodyBatteryAtWake = 70,
      DailyMetrics(_today)..bodyBatteryCurve = const [BodyBatterySample(minute: 360, value: 70)],
    ]) {
      expect(asks([measured]), isFalse);
      final days = [measured];
      expect(identical(log.applyTo(days, today: _today), days), isTrue);
    }
    expect(asks([], _log()), isFalse);
    expect(asks([], log.hiding(_today)), isFalse);
    expect(asks([], log.hiding(_today.adding(-1))), isTrue);
  });

  test('Aufbewahrung: ein Eintrag je Tag, höchstens 60 Tage; Startwert ist der letzte Eintrag, sonst das Ziel', () {
    var log = const MorningCheckLog();
    expect(log.suggestedSleepMinutes(today: _today, targetHours: 7.6), 450);
    for (var offset = 80; offset >= 0; offset--) {
      log = log.saving(MorningCheck(day: _today.adding(-offset), sleepMinutes: 420, feeling: MorningFeeling.okay));
    }
    expect((log.checks.length, log.checks.first.day), (60, _today.adding(-59)));
    log = log.saving(const MorningCheck(day: _today, sleepMinutes: 390, feeling: MorningFeeling.tired));
    expect((log.checks.length, log.on(_today)?.feeling), (60, MorningFeeling.tired));
    expect(log.suggestedSleepMinutes(today: _today.adding(1), targetHours: 8), 390);
  });

  test('Laden: Einträge nach morgen fallen weg, der von heute und bis zu 60 Tage bleiben', () {
    Map<String, Object?> entry(int offset) => {
      'day': _today.adding(offset).iso,
      'sleepMinutes': 420,
      'feeling': 'good',
    };
    List<CalendarDay>? days(List<int> offsets) => MorningCheckLog.fromJson({
      'checks': offsets.map(entry).toList(),
    }, today: _today)?.checks.map((check) => check.day).toList();

    expect(days([4000, 2, 0, -5]), [_today.adding(-5), _today]);
    expect(days([1, 0]), [_today, _today.adding(1)]);
    expect(days([-59, -60]), [_today.adding(-59)]);
    final full = days([for (var offset = 1; offset > -90; offset--) offset])!;
    expect(full, hasLength(60));
    expect(full, contains(_today));
  });

  test('Speicherformat: hin und zurück, Unlesbares fällt weg', () {
    final log = _log(minutes: 435).hiding(_today);
    final read = MorningCheckLog.fromJson(jsonDecode(jsonEncode(log.toJson())), today: _today)!;
    expect(read.checks, log.checks);
    expect(read.hiddenOn, _today);
    expect(
      MorningCheckLog.fromJson({
        'checks': [
          {'day': 'x', 'sleepMinutes': 400, 'feeling': 'good'},
          {'day': _today.iso, 'sleepMinutes': 400, 'feeling': 'unbekannt'},
          {'day': _today.iso, 'sleepMinutes': 400, 'feeling': 'good'},
          {'day': _today.iso, 'sleepMinutes': 975, 'feeling': 'good'},
          {'day': _today.iso, 'sleepMinutes': 420, 'feeling': 'good'},
        ],
      }, today: _today)?.checks,
      hasLength(1),
    );
    final long = {
      'checks': [
        for (var offset = 0; offset < 90; offset++)
          {'day': _today.adding(-offset).iso, 'sleepMinutes': 420, 'feeling': 'good'},
      ],
    };
    expect(MorningCheckLog.fromJson(long, today: _today)?.checks, hasLength(60));
    expect(jsonEncode(_state(log).metrics!.toJson()), isNot(contains('feeling')));
  });

  test('Kennzahlen und Morgenbericht zeigen die Eingabe als „Deine Angabe“', () {
    final log = _log(minutes: 435, feeling: MorningFeeling.tired);
    final state = _state(log);
    final sleep = TodayKpis.sleep(state.metrics);
    final recovery = TodayKpis.recovery(state.metrics, state.level, isReported: state.isReported);
    expect((sleep.caption, recovery.value, recovery.caption), ('Deine Angabe', 'Mäßig', 'Deine Angabe'));

    final report = MorningReport.make(
      days: log.applyTo(const [], today: _today),
      today: _today,
      sleep: SleepSettings(),
    );
    expect((report.dataDay, report.level, report.missing.length), (_today, RecoveryLevel.locker, 0));
    final item = report.items.firstWhere((item) => item.metric == MorningMetric.sleepDuration);
    expect(item.value, '7 h 15 min');
    expect(item.note, endsWith('Deine Angabe, nicht gemessen.'));
    expect(MorningReportReminder.morningSummary(report), RecoveryLevel.locker.headline);
  });

  test('Schlaf-Coach rechnet nur mit gemessenen Nächten', () {
    final nights = [
      for (final offset in [1, 2]) DailyMetrics(_today.adding(-offset))..sleepSeconds = 7 * 3600,
    ];
    SleepReport? report(List<DailyMetrics> days) =>
        SleepCoach.report(days: days, settings: SleepSettings(), goal: null, today: _today);
    expect(report(_log().applyTo(nights, today: _today)), isNull);
    expect(report([...nights, DailyMetrics(_today)..sleepSeconds = 7 * 3600])?.nights, 3);
  });

  test('Angaben an die KI: als eigene Angabe benannt, im Modus „reduziert“ ohne Zahlen', () {
    for (final english in [false, true]) {
      L10n.language = english ? AppLanguage.english : AppLanguage.german;
      addTearDown(() => L10n.language = AppLanguage.german);
      final state = _state(_log(minutes: 270, feeling: MorningFeeling.tired));
      final full = CoachingNote.vitals(state.metrics, privacy: PrivacyMode.full);
      final reduced = [
        ...CoachingNote.vitals(state.metrics, privacy: PrivacyMode.reduced),
        ...CoachingNote.neutralReasons(state.recommendation, state.metrics),
      ];
      expect(full.last, contains('eigene Angabe, nicht gemessen: 4'));
      expect(
        reduced.where((line) => line == 'eigene Angabe, nicht gemessen: sehr kurzer Schlaf, Befinden „Müde“'),
        hasLength(2),
      );
      expect(reduced.join(), isNot(contains('4')));
      for (final (privacy, numbers) in [(PrivacyMode.full, true), (PrivacyMode.reduced, false)]) {
        final facts = ChatFacts(
          profile: UserProfile(mode: ProfileMode.personal),
          privacy: privacy,
        )..todayMetrics = state.metrics;
        final line = ChatContext.focusedLines(
          facts,
          topics: {ChatTopic.recovery},
          question: '',
          today: _today,
        ).singleWhere((line) => line.contains('eigene Angabe'));
        expect(line.contains(' h Schlaf'), numbers);
      }
    }
  });

  test('Ausdauerplan: „Erschöpft“ macht aus der Einheit von heute einen Ruhetag', () {
    Recommendation? recovery(MorningCheckLog log) =>
        TrainingPlanEngine.recoveryToday(log.applyTo(const [], today: _today), today: _today);
    expect(recovery(const MorningCheckLog()), isNull);
    expect(recovery(_log(feeling: MorningFeeling.exhausted))?.level, RecoveryLevel.pause);
  });

  List<DailyMetrics> lowHrvHistory() => [
    for (var offset = 1; offset <= 40; offset++)
      DailyMetrics(_today.adding(-offset))..hrvLastNightAverage = offset <= 7 ? 30 : 60 + offset % 3,
  ];

  test('Gemessener Schlaf von heute und HRV-Trend unter der Basis: „Topfit“ hebt die Ampel nicht an', () {
    final days = [DailyMetrics(_today)..sleepSeconds = 8 * 3600, ...lowHrvHistory()];
    expect(_state(const MorningCheckLog(), days).level, RecoveryLevel.locker);
    expect(_state(_log(feeling: MorningFeeling.fresh), days).level, RecoveryLevel.locker);
  });

  test('Mit verwertbaren Messwerten von heute ist die Ampel mit Eingabe nie besser als ohne', () {
    var compared = 0;
    for (final history in [
      const <DailyMetrics>[],
      lowHrvHistory(),
      [for (var offset = 1; offset <= 7; offset++) DailyMetrics(_today.adding(-offset))..restingHeartRate = 50],
    ]) {
      for (final sleep in [null, 4.5, 5.5, 8.0]) {
        for (final readiness in [null, 20.0, 40.0, 80.0]) {
          for (final status in [null, 'LOW', 'BALANCED']) {
            for (final heartRate in [null, 50.0, 60.0]) {
              for (final hrv in [null, 30.0]) {
                final measured = DailyMetrics(_today)
                  ..sleepSeconds = sleep == null ? null : sleep * 3600
                  ..trainingReadiness = readiness
                  ..hrvStatus = status
                  ..restingHeartRate = heartRate
                  ..hrvLastNightAverage = hrv;
                final days = [measured, ...history];
                final average = history.firstOrNull?.restingHeartRate;
                if (!RecoveryEvaluator.hasInputs(measured, restingHeartRate7DayAverage: average)) continue;
                final without = _state(const MorningCheckLog(), days).level!;
                for (final feeling in MorningFeeling.values) {
                  for (final minutes in [240, 330, 480]) {
                    final level = _state(_log(minutes: minutes, feeling: feeling), days).level!;
                    expect(
                      level.index >= without.index,
                      isTrue,
                      reason: '$measured $feeling $minutes: $without → $level',
                    );
                    compared++;
                  }
                }
              }
            }
          }
        }
      }
    }
    expect(compared, greaterThan(5000));
  });

  test('Morgenbericht: Das Urteil bleibt neben der Eingabe stehen', () {
    MorningItem recovery(MorningCheckLog log, [List<DailyMetrics> days = const []]) => MorningReport.make(
      days: log.applyTo(days, today: _today),
      today: _today,
      sleep: SleepSettings(),
    ).items.singleWhere((item) => item.metric == MorningMetric.recovery);
    final poor = [
      DailyMetrics(_today)
        ..trainingReadiness = 20
        ..restingHeartRate = 50,
    ];
    final verdict = recovery(const MorningCheckLog(), poor).note;
    final item = recovery(_log(feeling: MorningFeeling.fresh), poor);
    expect((item.value, item.status), ('Bereitschaft 20', MorningStatus.attention));
    expect(
      item.note,
      '$verdict Grund: Trainingsbereitschaft 20 (sehr niedrig). Deine Angabe: 8 h 0 min Schlaf · Topfit',
    );
    final short = recovery(_log(feeling: MorningFeeling.fresh), [DailyMetrics(_today)..sleepSeconds = 5.5 * 3600]);
    expect((short.value, short.note), ('Locker / verkürzt', 'Grund: kurzer Schlaf (5,5 h). Deine Angabe: Topfit'));
    final tired = recovery(_log(feeling: MorningFeeling.tired), [DailyMetrics(_today)..sleepSeconds = 8 * 3600]);
    expect((tired.value, tired.note), ('Locker / verkürzt', 'Deine Angabe: Müde'));
    expect(recovery(_log()).note, 'Deine Angabe: 8 h 0 min Schlaf · Gut');
  });

  test('Ausdauerplan: genaue Angabe nur im Verlauf der App, Notiz und Exporte bleiben neutral', () {
    final now = DateTime(2026, 12, 28, 8);
    final plan = TrainingPlanEngine.generate(
      TrainingPlanRequest(
        username: 'anna',
        mode: PlanningMode.period,
        sports: const [EnduranceSport.run],
        start: _today,
        weeklyMinutes: 300,
        days: Weekday.values,
        longDay: Weekday.sunday,
        weeks: 8,
        thresholds: const AthleteThresholds(runThresholdPace: 280),
      ),
      now: now,
      id: 'M1',
    );
    final hard = plan.slots.firstWhere((slot) => slot.baseline.type.isHard);
    AdaptationResult adapt(EndurancePlan from, MorningFeeling feeling, {double? readiness}) => TrainingPlanEngine.adapt(
      from,
      activities: const [],
      metrics: const MorningCheckLog().saving(MorningCheck(day: hard.day, sleepMinutes: 480, feeling: feeling)).applyTo(
        [if (readiness != null) DailyMetrics(hard.day)..trainingReadiness = readiness],
        today: hard.day,
      ),
      today: hard.day,
      now: now,
    );
    final easy = adapt(plan, MorningFeeling.tired, readiness: 40);
    final workout = easy.plan.slot(hard.id)!.current;
    expect(
      easy.changes.single.reason,
      endsWith('Trainingsbereitschaft 40 (niedrig), deine Angabe „8 h 0 min Schlaf · Müde“.'),
    );
    expect(workout.note, 'Locker in Zone 2 statt ${hard.baseline.type.label} wegen deiner Tagesform.');
    final exports = [jsonEncode(GarminEnduranceWorkout.payload(workout)), ...WorkoutExport.summary(workout)].join();
    for (final private in ['Müde', 'Schlaf', 'Angabe']) {
      expect(exports, isNot(contains(private)));
    }

    final rest = adapt(plan, MorningFeeling.exhausted);
    expect(rest.changes.single.reason, endsWith(': deine Angabe „8 h 0 min Schlaf · Erschöpft“.'));
    expect(rest.plan.slot(hard.id)!.current.note, endsWith('wegen deiner Tagesform.'));

    final edited = adapt(easy.plan, MorningFeeling.tired);
    expect(edited.changes, isEmpty);
    expect(edited.plan.adjustments.last.reason, endsWith(': deine Angabe „8 h 0 min Schlaf · Müde“.'));

    final measured = adapt(plan, MorningFeeling.good, readiness: 40).plan.slot(hard.id)!.current.note;
    expect(measured, endsWith(': Trainingsbereitschaft 40 (niedrig).'));
  });

  test('Export für die externe KI: eigene Angabe von heute, „reduziert“ ohne Zahlen, nur gewählte Bereiche', () {
    final reported = _log(minutes: 270, feeling: MorningFeeling.tired).applyTo(const [], today: _today).single;
    final now = DateTime(2026, 12, 28, 8);
    CoachExportInput input({required bool numbers}) => CoachExportInput(
      profile: UserProfile(mode: ProfileMode.personal),
      schedule: WeekSchedule(),
      routines: [],
      custom: [],
      equipment: Equipment.gym,
      metrics: [],
      activities: [],
      gym: [],
      meals: [],
      weights: [],
      insights: [
        Insight(
          topic: InsightTopic.recovery,
          subject: 'tagesform',
          title: 'Locker',
          text: 'Heute ruhig.',
          direction: InsightDirection.less,
          origin: InsightOrigin.rules,
          created: now,
          validUntil: now.add(const Duration(hours: 9)),
          basis: const [
            'Your entry: 4 h 30 min sleep · Tired',
            reason,
            'Trainingsbereitschaft 40 (niedrig)',
            'Tagesampel heute: Locker ($reason; Ruhepuls erhöht).',
            'Traffic light (Your entry: 4 h 30 min sleep · Tired).',
          ],
        ),
      ],
      now: now,
      reportedToday: reported,
      includesReportedNumbers: numbers,
    );
    List<String> exports({required bool numbers, Set<ExportCategory>? categories, CalendarDay to = _today}) {
      final chosen = categories ?? ExportCategory.values.toSet();
      final data = input(numbers: numbers);
      final from = _today.adding(-6);
      return [
        DataExport.markdown(data, from: from, to: to, categories: chosen, withImportFormat: true),
        DataExport.json(data, from: from, to: to, categories: chosen),
        DataExport.csv(data, from: from, to: to, categories: chosen).map((file) => file.content).join(),
      ];
    }

    for (final text in exports(numbers: true)) {
      expect(text, contains('eigene Angabe, nicht gemessen: 4,5 h Schlaf, Befinden „Müde“'));
      expect(text, isNot(contains('4 h 30')));
    }
    expect(
      exports(numbers: true).first,
      contains(
        'Belege: Trainingsbereitschaft 40 (niedrig); Tagesampel heute: Locker (eigene Angabe; Ruhepuls erhöht).; '
        'Traffic light (eigene Angabe).',
      ),
    );
    for (final text in exports(numbers: false)) {
      expect(text, contains('eigene Angabe, nicht gemessen: sehr kurzer Schlaf, Befinden „Müde“'));
      expect(text, isNot(contains('4,5')));
      expect(text, isNot(contains('4 h 30')));
    }
    for (final text in exports(numbers: true, categories: {ExportCategory.sleep})) {
      expect(text, contains('nicht gemessen: 4,5 h Schlaf'));
      expect(text, isNot(contains('Befinden')));
    }
    for (final text in [
      ...exports(numbers: true, categories: {ExportCategory.gym}),
      ...exports(numbers: true, to: _today.adding(-1)),
    ]) {
      expect(text, isNot(contains('eigene Angabe, nicht gemessen')));
    }
  });

  test('Bestimmt nur das Gefühl die Stufe, steht unter Erholung „Deine Angabe“, sonst „Tagesampel“', () {
    String caption(MorningFeeling feeling, double hours) {
      final state = _state(_log(feeling: feeling), [DailyMetrics(_today)..sleepSeconds = hours * 3600]);
      return TodayKpis.recovery(state.metrics, state.level, isReported: state.isReported).caption;
    }

    expect(caption(MorningFeeling.tired, 8), 'Deine Angabe');
    expect(caption(MorningFeeling.exhausted, 5.5), 'Deine Angabe');
    expect(caption(MorningFeeling.good, 8), 'Tagesampel');
    expect(caption(MorningFeeling.tired, 5.5), 'Tagesampel');

    TodayState withRestingHeartRate(List<DailyMetrics> earlier) =>
        _state(_log(feeling: MorningFeeling.okay), [...earlier, DailyMetrics(_today)..restingHeartRate = 50]);
    expect(withRestingHeartRate(const []).isReported, isTrue);
    expect(withRestingHeartRate([DailyMetrics(_today.adding(-1))..restingHeartRate = 50]).isReported, isFalse);
  });

  test('Kopf des Morgenberichts nennt die Eingabe einmal, Notiz ohne „Grund: Deine Angabe“', () {
    final log = _log(minutes: 270, feeling: MorningFeeling.tired);
    final report = MorningReport.make(
      days: log.applyTo(const [], today: _today),
      today: _today,
      sleep: SleepSettings(),
    );
    expect(report.findings, [reason]);
    expect(MorningCheck.causeText('$reason · x'), '$reason · x');
    expect(MorningCheck.causeText('kurzer Schlaf'), 'Grund: kurzer Schlaf');
  });
}
