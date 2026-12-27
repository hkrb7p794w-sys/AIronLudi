import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/game/trophy_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 6000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

Future<void> _open(WidgetTester tester, Widget page) async {
  Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => page));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

CalendarDay _day(String iso) => CalendarDay.tryParse(iso)!;

void main() {
  testWidgets('Reiter Ich führt zu den Trophäen, auch ohne Konto', (tester) async {
    await _start(tester);
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trophäen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Trophäenpunkte'), findsOneWidget);
    expect(find.text('Schwimmen'), findsOneWidget);
    expect(find.text('Für Freunde sichtbar'), findsNothing);
    await tester.tap(find.text('Schwimmen'));
    await tester.pumpAndSettle();
    expect(find.text('Schwimmmeister'), findsOneWidget);
    expect(find.text('0 / 3,8 km'), findsOneWidget);
  });

  testWidgets('Freund im Vergleich: sein Datum und der eigene Stand', (tester) async {
    final container = await _start(tester);
    container.read(trophyServiceProvider)
      ..collection = TrophyCollection({'run.count.1': _day('2026-01-05')})
      ..people = [
        TrophyPerson(
          username: 'lena',
          displayName: 'Lena',
          me: false,
          collection: TrophyCollection({'run.count.1': _day('2025-03-01'), 'run.longest.42': _day('2026-04-02')}),
        ),
      ];
    await _open(tester, const TrophyScreen(username: 'lena'));
    expect(find.text('Trophäen von Lena'), findsOneWidget);
    expect(find.text('60'), findsOneWidget);
    await tester.tap(find.text('Laufen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Erreicht am'), findsNWidgets(2));
    expect(find.text('Du: ${GermanFormat.date(_day('2026-01-05'))}'), findsOneWidget);
    expect(find.text('Du: noch nicht'), findsWidgets);
  });

  testWidgets('Karte auf Heute: nennt die Trophäe, lässt sich schließen, nach dem Ansehen weg', (tester) async {
    final container = await _start(tester);
    final service = container.read(trophyServiceProvider);
    Future<void> earn(int id, double km) async {
      await tester.runAsync(() async {
        await container
            .read(activityRepositoryProvider)
            .upsert(
              GarminActivity(id)
                ..typeKey = 'running'
                ..startLocal = '2026-05-0$id 08:00:00'
                ..durationSeconds = 3600
                ..distanceMeters = km * 1000,
            );
        await service.refresh();
      });
      await tester.pumpAndSettle();
    }

    await earn(1, 5);
    expect(find.text('TROPHÄE ERREICHT'), findsOneWidget);
    expect(find.text('Schon erreicht mit deinem bisherigen Training.'), findsOneWidget);
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    expect(find.text('TROPHÄE ERREICHT'), findsNothing);

    await earn(2, 10);
    expect(find.text('Bronze: Zweistellig'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('heute:trophaee')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Trophäenpunkte'), findsOneWidget);
    expect(service.news, isNull);
  });
  test('Höhenmeter: Fortschritt und Ziel in derselben Einheit, auch in Fuß', () {
    final trophy = TrophyCatalog.all.firstWhere((trophy) => trophy.metric == TrophyMetric.runClimb);
    final progress = TrophyProgress.compute(
      TrophyInputs(
        today: _day('2026-12-27'),
        activities: [
          GarminActivity(1)
            ..typeKey = 'running'
            ..startLocal = '2026-12-01 08:00:00'
            ..durationSeconds = 3600
            ..elevationGain = 231,
        ],
      ),
    );
    String text() => TrophyCollection.empty.progressText(trophy, progress);
    final metric = text();
    expect(metric, endsWith(' m'));
    Units.system = UnitSystem.imperial;
    addTearDown(() => Units.system = UnitSystem.metric);
    expect(text(), matches(RegExp(r'^757 / [\d.,]+ ft$')));
  });
}
