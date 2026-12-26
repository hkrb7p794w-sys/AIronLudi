// Almere › Aktualität der Benchmarks: Antippen zeigt, was zu tun ist, und trägt den Test ein; eigene Wettkämpfe als
// Kacheln unter „Saison“ (Wünsche vom 21.12.2026).
import 'dart:async';

import 'package:aironludi/features/training/discipline_pages.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

void main() {
  testWidgets('Benchmark ohne Test: Anleitung und Eintragen', (tester) async {
    final container = await _start(tester);
    container.read(coachSettingsProvider).profile = UserProfile(mode: ProfileMode.season, onboardingDone: true);
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const AlmereScreen())),
    );
    await tester.pumpAndSettle();
    final hints = find.text('Antippen: so geht der Test');
    await tester.scrollUntilVisible(hints.last, 300, scrollable: find.byType(Scrollable).last);
    expect(hints, findsNWidgets(3));
    final rad = find.ancestor(of: hints.at(1), matching: find.byType(ListTile));
    await tester.ensureVisible(rad);
    await tester.pumpAndSettle();
    await tester.tap(rad);
    await tester.pumpAndSettle();
    expect(find.byType(BenchmarkTestScreen), findsOneWidget);
    expect(find.text('SO GEHST DU VOR'), findsOneWidget);
    expect(find.textContaining('AIronQuads › FTP-Test'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'FTP in Watt'), '210');
    await tester.pump();
    expect(find.text('210 W'), findsOneWidget);
    await tester.ensureVisible(find.text('Übernehmen').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen').first);
    await tester.pump();
    final settings = container.read(coachSettingsProvider);
    expect(TestHistory.latest(TestKind.ftp, settings.tests)?.value, 210);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Eigene Wettkämpfe stehen im Reiter Training unter „Saison“', (tester) async {
    final container = await _start(tester);
    final today = CalendarDay.today();
    container.read(coachSettingsProvider).profile = UserProfile(
      mode: ProfileMode.season,
      onboardingDone: true,
      races: [
        RaceEntry(
          id: 'r1',
          name: 'Stadtlauf',
          day: today.adding(30),
          event: EnduranceEvent.run10k,
          priority: RacePriority.c,
        ),
      ],
    );
    await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Training')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    // Im Saisonplan keine Kachel Ausdauerplan; Almere wie die übrigen Rennen mit Tagen (Rückmeldung vom 22.12.2026).
    expect(find.text('Ausdauerplan'), findsNothing);
    final tile = find.text('Stadtlauf');
    await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('30 Tage'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Almere · ca\. \d+:\d\d h$')), findsOneWidget);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Wettkampf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
