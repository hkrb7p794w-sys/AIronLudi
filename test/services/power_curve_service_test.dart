import 'dart:io';
import 'dart:typed_data';

import 'package:aironludi/services/garmin/activity_stores.dart';
import 'package:aironludi/services/garmin/power_curve_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const today = CalendarDay(2026, 12, 22);
  late Directory folder;
  late ActivityReportStore store;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('leistung');
    store = ActivityReportStore(folder: folder.path, cacheFolder: folder.path);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Uint8List ride(int watts) {
    final start = DateTime(2026, 12, 1, 8);
    return RideRecording(
      title: 'Fahrt',
      samples: [
        for (var second = 1; second <= 90; second++)
          RideSample(
            power: watts,
            speed: 8,
            distance: second * 8.0,
            time: start.add(Duration(seconds: second)),
          ),
      ],
    ).fit();
  }

  GarminActivity bike(int id) => GarminActivity(id)
    ..typeKey = 'virtual_ride'
    ..startLocal = '2026-12-01 08:00:00'
    ..averagePower = 200;

  test('geladene Dateien sofort, fehlende auf Wunsch; Fehler mittendrin behält das Erreichte', () async {
    store.cacheFile(ride(210), id: 1);
    final asked = <int>[];
    var connected = false;
    final service = PowerCurveService(
      reports: store,
      isConnected: () => connected,
      sleep: (_) async {},
      download: (id) async {
        asked.add(id);
        if (id == 2) throw const SocketException('weg');
        return ride(100 + id);
      },
    );
    final activities = [
      for (final id in [-5, 1, 2, 3, 4]) bike(id),
    ];
    var state = await service.refresh(activities, today: today);
    expect(asked, isEmpty);
    expect(PowerCurve.curve(state.reports)[60]!.watts, 210);
    expect(state.pending, 0, reason: 'ohne Garmin nichts zu laden');

    connected = true;
    state = await service.refresh(activities, today: today);
    expect(state.pending, 3);
    state = await service.loadMissing(activities, today: today);
    expect(asked, [4, 3, 2]);
    expect(state.pending, 1);
    expect(store.load().keys, containsAll([1, 3, 4]));
    await expectLater(service.loadMissing(activities, today: today), throwsA(isA<SocketException>()));
  });
}
