// Ich › Training und Fitness › Saisonplan: Zeitrahmen, automatische Übertragung, intervals.icu, Anpassungen der KI.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/features/settings/season_plan_settings.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  testWidgets('Schalter, API-Key prüfen, Anpassung zurücksetzen', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final intervals = FakeHttpTransport((request) => HttpResponse(200, utf8.encode('{"name": "Alex"}')));
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(onboarded: true, overrides: [intervalsTransportProvider.overrideWithValue(intervals)]),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final settings = container.read(coachSettingsProvider)
      ..profile = UserProfile(mode: ProfileMode.season, onboardingDone: true)
      ..seasonPlan = SeasonPlanSettings(
        changes: [
          const SeasonUnitChange(
            week: '2027-01-11',
            kind: PlannedUnitKind.bike,
            title: 'Z07 Schwelle 3×10',
            text: '…',
            zwiftCode: 'Z07',
            reason: 'Schwelle',
          ),
        ],
      );
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const SeasonPlanSettingsScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zeitrahmen je Phase'), findsOneWidget);
    await tester.tap(find.text('Zeitrahmen je Phase'));
    await tester.pumpAndSettle();
    expect(settings.seasonPlan.limitSwim, isFalse);
    await tester.tap(find.text('Qualitätsläufe an die Uhr'));
    await tester.pumpAndSettle();
    expect(settings.seasonPlan.syncRuns, isTrue);

    final keyField = find.widgetWithText(TextField, 'API-Key von intervals.icu');
    await tester.scrollUntilVisible(keyField, 300, scrollable: find.byType(Scrollable).first);
    await tester.enterText(keyField, 'geheim');
    await tester.pump();
    await tester.ensureVisible(find.text('Speichern und prüfen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern und prüfen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Verbunden als Alex.'), findsOneWidget);
    expect(find.text('API-Key hinterlegt'), findsOneWidget);
    expect(intervals.requests.single.headers['Authorization'], 'Basic ${base64Encode(utf8.encode('API_KEY:geheim'))}');

    final reset = find.text('Zurücksetzen');
    await tester.scrollUntilVisible(reset, 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Z07 Schwelle 3×10 – Schwelle'), findsOneWidget);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(settings.seasonPlan.changes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
