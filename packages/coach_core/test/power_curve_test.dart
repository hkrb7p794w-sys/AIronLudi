import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  List<FitRecord> ride(List<double?> watts, {double from = 0}) => [
    for (final (index, power) in watts.indexed) FitRecord(timestamp: from + index, power: power),
  ];

  GarminActivity bike(int id, String day, {double? power = 200}) => GarminActivity(id)
    ..name = 'Fahrt $id'
    ..typeKey = 'cycling'
    ..startLocal = '$day 08:00:00'
    ..averagePower = power;

  ActivityReport report(int id, String day, List<double?> watts) =>
      ActivityReportBuilder.build(bike(id, day), FitActivity(records: ride(watts)));

  test('beste Watt je Dauer; zu kurze Fahrten ohne lange Dauern', () {
    final bests = PowerCurve.bests(
      ride([...List.filled(60, 200.0), ...List.filled(5, 600.0), ...List.filled(60, 200.0)]),
    );
    expect(bests[5], 600);
    expect(bests[15], 333);
    expect(bests.keys, [5, 15, 30, 60, 120]);
    expect(PowerCurve.bests(ride([null, null, null, null, null, null])), isEmpty);
    expect(PowerCurve.bests(const []), isEmpty);
  });

  test('Lücken: kurze gelten weiter, Pausen zählen als 0 W, Messfehler fallen weg', () {
    // Aufzeichnung nur alle 5 s: derselbe Schnitt.
    final sparse = [for (var i = 0; i < 13; i++) FitRecord(timestamp: i * 5.0, power: 250)];
    expect(PowerCurve.bests(sparse)[60], 250);
    // Zweimal 20 s mit einer Minute Pause ergeben keine durchgehenden 30 s.
    final paused = [...ride(List.filled(20, 300.0)), ...ride(List.filled(20, 300.0), from: 80)];
    expect(PowerCurve.bests(paused)[15], 300);
    expect(PowerCurve.bests(paused)[30], 200);
    expect(PowerCurve.bests(ride([100, 100, 9000, 100, 100, 100, 100, 100]))[5], 100);
    // Tage dazwischen (Uhr verstellt) sprengen den Speicher nicht.
    final jump = [
      ...ride([200, 200]),
      ...ride([200, 200], from: 5e6),
    ];
    expect(PowerCurve.perSecond(jump).length, lessThan(PowerCurve.durations.last + 10));
  });

  test('Kurve über alle Fahrten, Zeitraum, Bericht übersteht JSON', () {
    final old = report(1, '2026-07-01', List.filled(70, 300));
    final recent = report(2, '2026-12-01', [...List.filled(60, 250), ...List.filled(10, 500)]);
    final all = PowerCurve.curve([old, recent]);
    expect((all[5]!.watts, all[5]!.activityID), (500, 2));
    expect((all[60]!.watts, all[60]!.activityID, all[60]!.name), (300, 1, 'Fahrt 1'));
    expect(PowerCurve.curve([old, recent], since: const CalendarDay(2026, 11, 1))[60]!.activityID, 2);
    expect(ActivityReport.fromJson(jsonDecode(jsonEncode(old.toJson())))!.powerBests, old.powerBests);
    // Ältere Berichte kennen die Bestwerte noch nicht.
    expect(ActivityReport.fromJson(jsonDecode(jsonEncode(old.toJson()..remove('powerBests'))))!.powerBests, isNull);
  });

  test('offen: nur Radfahrten mit Leistung im Zeitraum, jüngste zuerst', () {
    final activities = [
      bike(1, '2026-01-01'),
      bike(2, '2026-11-01'),
      bike(3, '2026-11-02', power: null),
      bike(4, '2026-11-03'),
      bike(5, '2026-11-04'),
    ];
    final pending = PowerCurve.pending(
      activities,
      reports: {4: report(4, '2026-11-03', List.filled(10, 100))},
      since: const CalendarDay(2026, 6, 1),
    );
    expect([for (final activity in pending) activity.id], [5, 2]);
  });
}
