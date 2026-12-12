// „Erneut versuchen“ an den Fehlerstellen mit Worker: Liga, KI-Analyse, Rezeptideen. Der Worker ist erst nicht
// erreichbar, dann wieder; Tippen auf „Erneut versuchen“ wiederholt die Anfrage und der Fehler verschwindet.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/ai_screen.dart';
import 'package:aironludi/features/motivation/motivation_views.dart';
import 'package:aironludi/features/recipes/recipe_views.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

HttpResponse _json(Object? value) => HttpResponse(200, utf8.encode(jsonEncode(value)));

/// App mit eingerichtetem Worker; [online] entscheidet, ob er antwortet.
Future<(ProviderContainer, FakeHttpTransport)> _start(
  WidgetTester tester, {
  required bool Function() online,
  required HttpResponse Function(HttpRequest request) answer,
}) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final transport = FakeHttpTransport((request) => online() ? answer(request) : HttpResponse(503, const []));
  // Worker vor dem ersten Bild einrichten: später würde das Schreiben auf die laufende App warten.
  final scope = await tester.runAsync(() async {
    final scope = await app(
      onboarded: true,
      overrides: [workerTransportProvider.overrideWithValue(transport)],
    ) as UncontrolledProviderScope;
    await scope.container.read(settingsStoreProvider).setString(AIClient.urlKey, 'https://coach.example.workers.dev');
    await scope.container.read(secretsProvider).set(SecretKey.aiAppToken, 'app');
    return scope;
  });
  await tester.pumpWidget(scope!);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  return (container, transport);
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

Future<void> _retry(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Erneut versuchen'));
  // Erst nach dem nächsten Bild steht der Knopf an der neuen Stelle.
  await tester.pumpAndSettle();
  await tester.tap(find.text('Erneut versuchen'));
  await _settle(tester);
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Liga: Rangliste nicht aktualisiert → „Erneut versuchen“ holt sie', (tester) async {
    var online = false;
    final (container, transport) = await _start(
      tester,
      online: () => online,
      answer: (request) => _json(request.method == 'GET' ? {'members': <Object?>[]} : <String, Object?>{}),
    );
    container.read(leagueServiceProvider).create();
    final today = CalendarDay.today();
    final week = WeekAdherence(monday: PlanAdjustments.monday(today), days: const []);
    final summary = MotivationSummary(week: week, weekPoints: 10, totalPoints: 40, streak: 1, level: 2);
    await _open(
      tester,
      Scaffold(
        body: ListView(children: [LeagueSection(summary: summary)]),
      ),
    );
    expect(find.text('Rangliste nicht aktualisiert'), findsOneWidget);
    final before = transport.requests.length;

    online = true;
    await _retry(tester);
    expect(transport.requests.length, greaterThan(before));
    expect(find.text('Rangliste nicht aktualisiert'), findsNothing);
    expect(find.text('Noch keine anderen Einträge.'), findsOneWidget);
  });

  testWidgets('KI-Analyse: Fehler → „Erneut versuchen“ startet sie noch einmal', (tester) async {
    var online = false;
    final (container, transport) = await _start(
      tester,
      online: () => online,
      answer: (_) => _json({
        'output': {'empfehlungen': <Object?>[]},
        'model': 'test',
        'provider': 'test',
      }),
    );
    // Ein paar Tageswerte, damit es etwas auszuwerten gibt.
    final today = CalendarDay.today();
    await tester.runAsync(() async {
      for (var offset = 0; offset < 7; offset++) {
        await container
            .read(metricsRepositoryProvider)
            .replace(
              DailyMetrics(today.adding(-offset))
                ..restingHeartRate = 50.0 + offset
                ..hrvLastNightAverage = 60
                ..sleepSeconds = 7 * 3600,
            );
      }
    });
    await _open(tester, const AIScreen());
    await tester.ensureVisible(find.text('Alles analysieren'));
    await tester.tap(find.text('Alles analysieren'));
    await _settle(tester);
    expect(find.text('Analyse hat nicht geklappt'), findsOneWidget);
    final before = transport.requests.length;
    expect(before, greaterThan(0));

    online = true;
    await _retry(tester);
    expect(transport.requests.length, before + 1);
    expect(find.text('Analyse hat nicht geklappt'), findsNothing);
    expect(find.text('Keine neuen Empfehlungen – die bisherigen gelten weiter.'), findsOneWidget);
  });

  testWidgets('Rezeptideen: Fehler → „Erneut versuchen“ fragt noch einmal', (tester) async {
    final (_, transport) = await _start(tester, online: () => false, answer: (_) => _json(<String, Object?>{}));
    await _open(tester, const RecipesScreen());
    await tester.tap(find.text('Rezeptideen erstellen'));
    await _settle(tester);
    expect(find.text('Rezeptideen nicht erstellt'), findsOneWidget);
    final before = transport.requests.length;
    expect(before, greaterThan(0));

    await _retry(tester);
    expect(transport.requests.length, greaterThan(before));
    expect(find.text('Rezeptideen nicht erstellt'), findsOneWidget);
  });
}
