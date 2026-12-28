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

  test('Speicherformat: hin und zurück, Unlesbares fällt weg', () {
    final log = _log(minutes: 435).hiding(_today);
    final read = MorningCheckLog.fromJson(jsonDecode(jsonEncode(log.toJson())))!;
    expect(read.checks, log.checks);
    expect(read.hiddenOn, _today);
    expect(
      MorningCheckLog.fromJson({
        'checks': [
          {'day': 'x', 'sleepMinutes': 400, 'feeling': 'good'},
          {'day': _today.iso, 'sleepMinutes': 400, 'feeling': 'unbekannt'},
          {'day': _today.iso, 'sleepMinutes': 400, 'feeling': 'good'},
        ],
      })?.checks,
      hasLength(1),
    );
    expect(jsonEncode(_state(log).metrics!.toJson()), isNot(contains('feeling')));
  });

  test('Kennzahlen und Morgenbericht zeigen die Eingabe als „Deine Angabe“', () {
    final log = _log(minutes: 435, feeling: MorningFeeling.tired);
    final state = _state(log);
    final sleep = TodayKpis.sleep(state.metrics);
    final recovery = TodayKpis.recovery(state.metrics, state.level);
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
}
