// KI: Empfehlungen mit Bearbeitungsstand, Analyse ohne Worker, Chat ohne Worker, fehlende Daten.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/account/account_views.dart';
import 'package:aironludi/features/account/sso_screen.dart';
import 'package:aironludi/features/ai/ai_screen.dart';
import 'package:aironludi/features/ai/chat_screen.dart';
import 'package:aironludi/features/ai/coach_facts.dart';
import 'package:aironludi/features/subscription/paywall_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/design_theme.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  test('fehlende Daten werden benannt', () {
    final now = DateTime(2026, 11, 14, 10);
    final today = CalendarDay.fromDate(now);
    expect(
      CoachFacts.missing(metrics: const [], activities: const [], meals: const [], gym: const [], weights: 0, now: now),
      [
        'Keine Erholungsdaten (Ruhepuls, HRV, Schlaf) der letzten 7 Tage',
        'Keine Ausdaueraktivitäten in den letzten 2 Wochen',
        'Keine Krafteinheiten in den letzten 6 Wochen',
        'Kaum erfasste Mahlzeiten (0 Tage in 2 Wochen)',
        'Kein Gewichtsverlauf',
      ],
    );
    final meals = [
      for (var offset = 1; offset <= 3; offset++)
        StoredMeal(
          day: today.adding(-offset),
          createdAt: now,
          category: MealCategory.values.first,
          title: 'Essen',
          items: const [],
        ),
    ];
    final missing = CoachFacts.missing(
      metrics: [DailyMetrics(today)],
      activities: const [],
      meals: meals,
      gym: const [],
      weights: 2,
      now: now,
    );
    expect(missing, contains('Keine Schlafdaten der letzten 7 Tage'));
    expect(missing.any((line) => line.startsWith('Kaum erfasste')), isFalse);
    expect(missing, isNot(contains('Kein Gewichtsverlauf')));
  });

  testWidgets('Empfehlungen: lesen, umsetzen, Grundlage; Analyse und Chat ohne Worker', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final settings = container.read(coachSettingsProvider);
    final now = DateTime.now();
    settings.insights = [
      Insight(
        topic: InsightTopic.recovery,
        subject: 'schlaf kurz',
        title: 'Früher ins Bett',
        text: 'Drei kurze Nächte in Folge.',
        direction: InsightDirection.values.first,
        origin: InsightOrigin.ai,
        created: now,
        validUntil: now.add(const Duration(days: 3)),
        basis: const ['Schlaf 5,5 h im Schnitt'],
        model: 'test-modell',
      ),
    ];
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('KI-Empfehlungen'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('KI-Empfehlungen'), findsOneWidget);
    expect(find.text('1 neu'), findsOneWidget);

    await tester.tap(find.text('KI-Empfehlungen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(AIScreen), findsOneWidget);
    expect(find.text('NEU'), findsOneWidget);
    final counters = tester.widgetList<Badge>(
      find.descendant(of: find.byType(ChoiceChip), matching: find.byType(Badge)),
    );
    expect(counters.map((badge) => badge.backgroundColor).toSet(), {DesignTheme.clean.accentFill});
    expect(find.text('Für die KI-Analyse den KI-Worker in den Einstellungen einrichten.'), findsOneWidget);
    expect(find.textContaining('Es fehlen Daten'), findsOneWidget);

    await tester.tap(find.text('Früher ins Bett'));
    await tester.pumpAndSettle();
    expect(settings.insights.single.status, InsightStatus.read);
    expect(find.text('AKTUELL'), findsOneWidget);

    await tester.longPress(find.text('Früher ins Bett'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Worauf beruht das?'));
    await tester.pumpAndSettle();
    expect(find.byType(InsightBasisSheet), findsOneWidget);
    expect(find.text('Schlaf 5,5 h im Schnitt'), findsOneWidget);
    expect(find.text('test-modell'), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Früher ins Bett'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Umgesetzt'));
    await tester.pumpAndSettle();
    expect(settings.insights.single.status, InsightStatus.done);
    final closed = find.text('Umgesetzt und verworfen (1)');
    await tester.scrollUntilVisible(closed, 300, scrollable: find.byType(Scrollable).first);
    expect(closed, findsOneWidget);
    expect(tester.takeException(), isNull);

    Navigator.of(tester.element(find.byType(AIScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Coach fragen'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await tester.pumpAndSettle();
    expect(find.text(ChatScreen.suggestions.first), findsOneWidget);
    expect(find.textContaining('Für den Chat brauche ich den KI-Worker'), findsOneWidget);
    expect(find.text('Keine Antwort'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
  });

  late List<Map<String, Object?>> requests;
  late Future<HttpResponse> Function() reply;

  HttpResponse answered(String text) => HttpResponse(
    200,
    utf8.encode(
      jsonEncode({
        'output': {'antwort': text},
        'model': 'test',
        'provider': 'test',
      }),
    ),
  );

  Future<ProviderContainer> openScreen(
    WidgetTester tester,
    Widget screen, {
    bool configured = true,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    requests = [];
    final worker = FakeHttpTransport((request) {
      final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
      if (!const ['coach_chat', 'ai_insights'].contains(body['task'])) return answered('');
      requests.add(body);
      return reply();
    });
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(onboarded: true, overrides: [workerTransportProvider.overrideWithValue(worker), ...overrides]),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    if (configured) await configure(tester, container);
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    return container;
  }

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  testWidgets('Chat: Fehler als Hinweis mit „Erneut versuchen“, nicht im Verlauf an die KI', (tester) async {
    reply = () async => HttpResponse(503, utf8.encode('{"error": "Alle Anbieter ausgelastet."}'));
    await openScreen(tester, const ChatScreen(snapshot: null));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(find.text(ChatScreen.suggestions.first), findsOneWidget);
    expect(find.text('Keine Antwort'), findsOneWidget);
    expect(find.textContaining('nicht erreichbar oder überlastet'), findsOneWidget);

    reply = () async => answered('Heute locker.');
    requests.clear();
    await tester.tap(find.text('Erneut versuchen'));
    await wait(tester);
    expect(((requests.single['input'] as Map<String, Object?>)['history'] as List<Object?>?) ?? const [], isEmpty);
    expect(find.text('Heute locker.'), findsOneWidget);
    expect(find.text('Keine Antwort'), findsNothing);
    expect(find.text(ChatScreen.suggestions.first), findsOneWidget);
    expect(jsonEncode(requests.single), isNot(contains('überlastet')));

    reply = () async => HttpResponse(400, utf8.encode('{"error": "Kontingent leer."}'));
    await tester.enterText(find.byType(TextField), 'Und morgen?');
    await tester.pump();
    await tester.tap(find.byTooltip('Senden'));
    await wait(tester);
    reply = () async => answered('Morgen Intervalle.');
    requests.clear();
    await tester.enterText(find.byType(TextField), 'Und übermorgen?');
    await tester.pump();
    await tester.tap(find.byTooltip('Senden'));
    await wait(tester);
    expect(find.text('Und morgen?'), findsOneWidget);
    expect(find.text('Keine Antwort'), findsNothing);
    final sent = jsonEncode(requests.single);
    expect(sent, contains('Heute locker.'));
    expect(sent, isNot(contains('Kontingent leer')));

    final pending = Completer<HttpResponse>();
    reply = () => pending.future;
    await tester.enterText(find.byType(TextField), 'Und nächste Woche?');
    await tester.pump();
    await tester.tap(find.byTooltip('Senden'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    Navigator.of(tester.element(find.byType(ChatScreen))).pop();
    await tester.pumpAndSettle();
    pending.complete(HttpResponse(503, utf8.encode('{"error": "zu spät"}')));
    await wait(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Chat ohne Worker: nach dem Einrichten holt „Erneut versuchen“ die Antwort', (tester) async {
    reply = () async => answered('Jetzt geht es.');
    final container = await openScreen(tester, const ChatScreen(snapshot: null), configured: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(requests, isEmpty);
    await configure(tester, container);
    await tester.tap(find.text('Erneut versuchen'));
    await wait(tester);
    expect(find.text('Jetzt geht es.'), findsOneWidget);
  });

  testWidgets('Chat: unerwarteter Fehler ohne Rohtext', (tester) async {
    reply = () async => answered('nie');
    final container = await openScreen(tester, const ChatScreen(snapshot: null));
    await tester.pumpAndSettle();
    unawaited(container.read(databaseProvider).customStatement('ALTER TABLE gym_session_records RENAME TO weg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(find.textContaining('Die Anfrage ist fehlgeschlagen.'), findsOneWidget);
    expect(find.textContaining('SqliteException'), findsNothing);
    expect(find.textContaining('gym_session_records'), findsNothing);
  });

  testWidgets('Chat ohne Worker: privat führt ein Knopf zu den Einstellungen', (tester) async {
    reply = () async => answered('');
    await openScreen(tester, const ChatScreen(snapshot: null), configured: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(find.text('Anmelden'), findsNothing);
    await tester.tap(find.text('Einstellungen öffnen'));
    await wait(tester);
    expect(find.text('KI-WORKER'), findsOneWidget);
  });

  testWidgets('Chat ohne Konto: im Store führt ein Knopf zur Anmeldung', (tester) async {
    reply = () async => answered('');
    await openScreen(
      tester,
      const ChatScreen(snapshot: null),
      configured: false,
      overrides: [editionProvider.overrideWithValue(AppEdition.store), appStoreProvider.overrideWithValue(FakeStore())],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(find.text('Einstellungen öffnen'), findsNothing);
    await tester.tap(find.text('Anmelden'));
    await wait(tester);
    expect(find.byType(AccountAuthScreen).evaluate().length + find.byType(SsoScreen).evaluate().length, 1);
  });

  for (final (name, secret, button, hidden) in [
    ('abgelaufene Sitzung', SecretKey.accountSession, 'Anmelden', 'Einstellungen öffnen'),
    ('abgelehntes App-Token', SecretKey.aiAppToken, 'Einstellungen öffnen', 'Anmelden'),
  ]) {
    testWidgets('Chat: $name führt zu „$button“', (tester) async {
      reply = () async => HttpResponse(401, utf8.encode('{}'));
      final container = await openScreen(tester, const ChatScreen(snapshot: null), configured: false);
      await tester.pumpAndSettle();
      unawaited(
        container.read(settingsStoreProvider).setString(SettingsKeys.workerURL, 'https://coach-ai.example.dev'),
      );
      unawaited(container.read(secretsProvider).set(secret, 'token'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(ChatScreen.suggestions.first));
      await wait(tester);
      expect(find.text('Keine Antwort'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(find.text(button), findsOneWidget);
      expect(find.text(hidden), findsNothing);
    });
  }

  testWidgets('Chat im Store ohne Abo: Knopf zum Kaufbildschirm und zurück', (tester) async {
    reply = () async => answered('nie');
    await openScreen(
      tester,
      const ChatScreen(snapshot: null),
      overrides: [editionProvider.overrideWithValue(AppEdition.store), appStoreProvider.overrideWithValue(FakeStore())],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatScreen.suggestions.first));
    await wait(tester);
    expect(find.textContaining('gehört zum Abo'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('Abo ansehen'));
    await wait(tester);
    expect(find.byType(PaywallScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(PaywallScreen))).pop();
    await wait(tester);
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.text(ChatScreen.suggestions.first), findsOneWidget);
  });

  testWidgets('KI: scheitert das Laden, Hinweis mit „Erneut versuchen“', (tester) async {
    reply = () async => answered('');
    final container = await openScreen(tester, const Placeholder());
    await tester.pumpAndSettle();
    final db = container.read(databaseProvider);
    Future<void> sql(String statement) async {
      unawaited(db.customStatement(statement));
      await tester.pumpAndSettle();
    }

    await sql('ALTER TABLE gym_session_records RENAME TO weg');
    unawaited(
      Navigator.of(tester.element(find.byType(Placeholder)))
          .push(MaterialPageRoute<void>(builder: (_) => const AIScreen())),
    );
    await wait(tester);
    expect(find.text('Daten nicht geladen'), findsOneWidget);
    expect(find.textContaining('SqliteException'), findsNothing);
    expect(find.textContaining('Gerade keine offenen Empfehlungen'), findsNothing);
    ListTile analysis() =>
        tester.widget(find.ancestor(of: find.text('Alles analysieren'), matching: find.byType(ListTile)));
    expect(analysis().enabled, isFalse);
    await sql('ALTER TABLE weg RENAME TO gym_session_records');
    await tester.tap(find.text('Erneut versuchen'));
    await wait(tester);
    expect(find.text('Daten nicht geladen'), findsNothing);
    expect(find.textContaining('Gerade keine offenen Empfehlungen'), findsOneWidget);
    expect(analysis().enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KI: Schließen während des Ladens beim Schnellstart löst keinen Fehler aus', (tester) async {
    reply = () async => answered('');
    await openScreen(tester, const AIScreen(startAnalysis: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    Navigator.of(tester.element(find.byType(AIScreen, skipOffstage: false))).pop();
    await wait(tester);
    await tester.pump(const Duration(seconds: 1));
    await wait(tester);
    expect(find.byType(AIScreen), findsNothing);
    expect(tester.takeException(), isNull);
    expect(requests, isEmpty);
  });

  testWidgets('KI: Antwort der Analyse nach dem Schließen wird gespeichert, ohne Fehler', (tester) async {
    final pending = Completer<HttpResponse>();
    reply = () => pending.future;
    await openScreen(tester, const AIScreen(startAnalysis: true));
    for (var turn = 0; turn < 5 && requests.isEmpty; turn++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    expect(requests, hasLength(1));
    Navigator.of(tester.element(find.byType(AIScreen))).pop();
    await tester.pumpAndSettle();
    pending.complete(HttpResponse(503, utf8.encode('{"error": "zu spät"}')));
    await wait(tester);
    expect(tester.takeException(), isNull);
  });
}

Future<void> configure(WidgetTester tester, ProviderContainer container) async {
  unawaited(container.read(settingsStoreProvider).setString(SettingsKeys.workerURL, 'https://coach-ai.example.dev'));
  unawaited(container.read(secretsProvider).set(SecretKey.aiAppToken, 'app-token'));
  await tester.pumpAndSettle();
}
