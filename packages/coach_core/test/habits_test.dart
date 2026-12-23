import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const today = CalendarDay(2026, 12, 22);
  const alcohol = Habit(id: 'alcohol', name: 'Alkohol getrunken');
  const sauna = Habit(id: 'x1', name: 'Sauna');

  test('beantworten, zurücknehmen, Rest mit Nein, abwählen behält Antworten, JSON', () {
    var log = const HabitLog().choosing(alcohol, chosen: true).choosing(sauna, chosen: true);
    log = log.answering('alcohol', today, true);
    expect(log.open(today), [sauna]);
    log = log.restNo(today);
    expect((log.answer('alcohol', today), log.answer('x1', today)), (true, false));
    expect(log.open(today), isEmpty);
    final decoded = HabitLog.fromJson(jsonDecode(jsonEncode(log.toJson())))!;
    expect(decoded.habits, log.habits);
    expect(decoded.answers, log.answers);
    final without = log.choosing(alcohol, chosen: false);
    expect(without.habits, [sauna]);
    expect(without.choosing(alcohol, chosen: true).answer('alcohol', today), isTrue);
    log = log.answering('alcohol', today, null).answering('x1', today, null);
    expect(log.answers, isEmpty);
    expect(
      HabitLog.fromJson({
        'habits': 3,
        'days': {'quatsch': 1},
      })!.answers,
      isEmpty,
    );
  });

  /// [yes] Tage mit, [no] ohne, im Wechsel ab gestern rückwärts; Werte stehen am Folgetag.
  List<HabitEffect> effects({required int yes, required int no, required double Function(bool with_, int index) hrv}) {
    var log = const HabitLog(habits: [alcohol]);
    final days = <DailyMetrics>[];
    for (var index = 0; index < yes + no; index++) {
      final with_ = index < yes;
      final day = today.adding(-1 - index);
      log = log.answering('alcohol', day, with_);
      days.add(DailyMetrics(day.adding(1))..hrvLastNightAverage = hrv(with_, index));
    }
    return HabitEffects.of(log, days, today: today);
  }

  test('klarer Unterschied; die Nacht danach zählt', () {
    final effect = effects(yes: 8, no: 10, hrv: (with_, index) => (with_ ? 40 : 55) + index % 3).single;
    expect((effect.yesDays, effect.noDays), (8, 10));
    final hrv = effect.differences.single;
    expect(hrv.measure, HabitMeasure.hrv);
    expect(hrv.isClear, isTrue);
    expect(hrv.withHabit, lessThan(hrv.without));
  });

  test('kleiner Unterschied bei großer Schwankung ist nicht klar; gleiche Werte auch nicht', () {
    expect(
      effects(
        yes: 8,
        no: 8,
        hrv: (with_, index) => (with_ ? 48 : 50) + (index.isEven ? 10 : -10),
      ).single.differences.single.isClear,
      isFalse,
    );
    expect(effects(yes: 8, no: 8, hrv: (_, _) => 50).single.differences.single.isClear, isFalse);
  });

  test('zu wenige Tage, fehlende Nächte und zu alte Antworten', () {
    final few = effects(yes: 3, no: 9, hrv: (_, _) => 50).single;
    expect(few.differences, isEmpty);
    expect((few.missingYes, few.missingNo), (4, 0));
    var log = const HabitLog(habits: [alcohol]).answering('alcohol', today, true);
    log = log.answering('alcohol', today.adding(-200), true);
    final effect = HabitEffects.of(log, [
      DailyMetrics(today.adding(-199))..hrvLastNightAverage = 50,
    ], today: today).single;
    expect((effect.yesDays, effect.noDays), (0, 0));
  });
}
