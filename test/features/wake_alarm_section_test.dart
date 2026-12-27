import 'package:aironludi/features/health/wake_alarm_section.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  testWidgets('Android-Wecker: fragt nach Mitteilungen, abgelehnt führt ein Knopf zu den App-Einstellungen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 2700);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final center = FakeNotificationCenter(granted: false);
    final scheduled = <Object?>[];
    var opened = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    const alarm = MethodChannel('aironludi/alarm');
    const location = MethodChannel('flutter.baseflow.com/geolocator');
    messenger.setMockMethodCallHandler(
      alarm,
      (call) async => switch (call.method) {
        'state' => center.granted ? 'authorized' : 'denied',
        'alarms' => scheduled,
        'schedule' => () {
          scheduled.add((call.arguments as Map)['id']);
          return true;
        }(),
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(location, (call) async {
      if (call.method == 'openAppSettings') opened++;
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(alarm, null);
      messenger.setMockMethodCallHandler(location, null);
    });
    final root = await tester.runAsync(
      () => app(onboarded: true, overrides: [notificationCenterProvider.overrideWithValue(center)]),
    ) as UncontrolledProviderScope;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: root.container,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 900), textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: ListView(children: [WakeAlarmSection(wake: WakeTime(hour: 6, minute: 30), tonightMinutes: 480)]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('wecker:einstellungen'));
    final set = find.text('Wecker für 6:30 Uhr stellen');
    expect(button, findsNothing);
    expect(center.asked, isFalse);

    await tester.tap(set);
    await tester.pumpAndSettle();
    expect(center.asked, isTrue);
    expect(scheduled, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(button, 200);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(opened, 1);

    center.granted = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(find.text('Wecker nicht gestellt'), findsNothing);
  });
}
