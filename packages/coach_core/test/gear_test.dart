import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const start = CalendarDay(2026, 10, 1);
  GarminActivity activity(int id, String type, String day, double kilometers) => GarminActivity(id)
    ..typeKey = type
    ..startLocal = '$day 08:00:00'
    ..distanceMeters = kilometers * 1000;

  const shoes = GearItem(id: 's1', kind: GearKind.shoes, name: 'Pegasus', start: start, isDefault: true);
  const race = GearItem(id: 's2', kind: GearKind.shoes, name: 'Wettkampf', start: start);
  const bike = GearItem(id: 'b', kind: GearKind.bike, name: 'Rennrad', start: start, isDefault: true);
  const chain = GearItem(id: 'c', kind: GearKind.chain, name: 'Kette', start: start, bikeID: 'b', startKilometers: 500);
  const tires = GearItem(id: 't', kind: GearKind.tires, name: 'Reifen', start: start, bikeID: 'b', indoor: false);
  const gear = GearLibrary(items: [shoes, race, bike, chain, tires]);

  test('Kilometer: Standard, Zuordnung, Teile, drinnen, Zeitraum, Zweitaufzeichnung', () {
    final activities = [
      activity(1, 'running', '2026-09-30', 10), // vor dem Einsatz
      activity(2, 'running', '2026-10-01', 10),
      activity(3, 'treadmill_running', '2026-10-02', 5),
      activity(4, 'running', '2026-10-03', 21),
      activity(5, 'running', '2026-10-04', 7),
      activity(6, 'road_biking', '2026-10-05', 80),
      activity(7, 'virtual_ride', '2026-10-06', 40),
      activity(8, 'road_biking', '2026-10-05', 80)..parallelOf = 6,
      activity(9, 'lap_swimming', '2026-10-05', 2),
    ];
    final assigned = gear.assigning(4, 's2').assigning(5, GearLibrary.none);
    final kilometers = assigned.kilometers(activities);
    expect(kilometers, {'s1': 15, 's2': 21, 'b': 120, 'c': 620, 't': 80});
    expect(assigned.assigning(4, null).gearOf(activities[3])?.id, 's1');
  });

  test('Hinweis ab der Grenze', () {
    final item = shoes.copyWith(limitKilometers: () => 700);
    expect(GearLibrary.status(item, 629), GearStatus.fine);
    expect(GearLibrary.status(item, 630), GearStatus.soon);
    expect(GearLibrary.status(item, 700), GearStatus.due);
    expect(GearLibrary.status(shoes, 5000), GearStatus.fine, reason: 'ohne Grenze');
    expect(GearLibrary.status(item.copyWith(end: () => start), 900), GearStatus.fine, reason: 'abgelegt');
  });

  test('Teile eines abgelegten Rads zählen als abgelegt', () {
    final part = chain.copyWith(limitKilometers: () => 100);
    final retired = bike.copyWith(end: () => start);
    final gone = GearLibrary(items: [retired, part]);
    expect(gone.inUse(part), isFalse);
    expect(gone.statusOf(part, 900), GearStatus.fine);
    final used = GearLibrary(items: [bike, part]);
    expect(used.inUse(part), isTrue);
    expect(used.statusOf(part, 900), GearStatus.due);
  });

  test('wechseln: altes endet am Vortag, neues beginnt bei 0', () {
    const day = CalendarDay(2026, 10, 10);
    final after = gear.replacing('c', day: day);
    expect(after.item('c')!.end, const CalendarDay(2026, 10, 9));
    final fresh = after.items.last;
    expect((fresh.kind, fresh.bikeID, fresh.start, fresh.startKilometers), (GearKind.chain, 'b', day, 0));
    final kilometers = after.kilometers([
      activity(1, 'cycling', '2026-10-09', 50),
      activity(2, 'cycling', '2026-10-10', 60),
    ]);
    expect((kilometers['c'], kilometers[fresh.id], kilometers['b']), (550, 60, 110));
    // Am ersten Tag gewechselt: kein Ende vor dem Beginn.
    expect(gear.replacing('c', day: start).item('c')!.end, start);
  });

  test('ein Standard je Art; Löschen nimmt Teile und Zuordnungen mit', () {
    final changed = gear.saving(race.copyWith(isDefault: true));
    expect(
      [
        for (final item in changed.items)
          if (item.isDefault) item.id,
      ],
      ['s2', 'b'],
    );
    final deleted = gear.assigning(6, 'b').assigning(4, 's2').deleting('b');
    expect([for (final item in deleted.items) item.id], ['s1', 's2']);
    expect(deleted.assignments, {'4': 's2'});
  });

  test('JSON', () {
    final full = gear.assigning(4, 's2').saving(shoes.copyWith(end: () => start, limitKilometers: () => 650));
    final decoded = GearLibrary.fromJson(jsonDecode(jsonEncode(full.toJson())))!;
    expect(jsonEncode(decoded.toJson()), jsonEncode(full.toJson()));
    expect(
      GearLibrary.fromJson({
        'items': [
          {'id': 'x'},
          3,
        ],
      })!.items,
      isEmpty,
    );
  });
}
