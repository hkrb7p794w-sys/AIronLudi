// Wochenanalyse: einmal je Woche automatisch, Ergebnisse in die Empfehlungen, Mitteilung, kein zweiter Lauf.
import 'dart:convert';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/ai/weekly_analysis_service.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  late List<String> tasks;
  late int status;
  late String text;

  /// Nachgebauter Worker: Analyse mit einer belegten Empfehlung (Beleg f1 = erste Tatsache der App).
  final worker = FakeHttpTransport((request) {
    final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
    tasks.add(body['task']! as String);
    if (status != 200) return HttpResponse(status, utf8.encode('{"error": "Alle Anbieter ausgelastet."}'));
    return HttpResponse(
      200,
      utf8.encode(
        jsonEncode({
          'output': {
            'empfehlungen': [
              {
                'thema': 'erholung',
                'betreff': 'schlaf',
                'titel': 'Vor harten Tagen früher schlafen',
                'text': text,
                'richtung': 'mehr',
                'belege': ['f1'],
              },
            ],
          },
          'model': 'gemini-3.6-flash',
          'provider': 'gemini',
        }),
      ),
    );
  });

  Future<(ProviderContainer, FakeNotificationCenter)> open(WidgetTester tester) async {
    tasks = [];
    status = 200;
    text = 'Vor Intervallen 8 Stunden Schlaf einplanen.';
    final center = FakeNotificationCenter();
    final widget = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          workerTransportProvider.overrideWithValue(worker),
          notificationCenterProvider.overrideWithValue(center),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = widget.container;
    await tester.runAsync(() async {
      await container.read(settingsStoreProvider).setString(SettingsKeys.workerURL, 'https://coach-ai.example.dev');
      await container.read(secretsProvider).set(SecretKey.aiAppToken, 'app-token');
    });
    return (container, center);
  }

  testWidgets('aus: keine Anfrage', (tester) async {
    final (container, _) = await open(tester);
    final added = await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue());
    expect(added, isNull);
    expect(tasks, isEmpty);
  });

  testWidgets('an: einmal je Woche, Empfehlung im Eingang, Mitteilung', (tester) async {
    final (container, center) = await open(tester);
    final settings = container.read(coachSettingsProvider);
    settings.weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true);

    final added = await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue());
    expect(added, 1);
    expect(tasks, ['ai_insights']);
    expect(settings.insights.map((insight) => insight.title), contains('Vor harten Tagen früher schlafen'));
    expect(settings.weeklyAnalysis.lastRun, isNotNull);
    expect(settings.aiUsage.first.trigger, AITrigger.automatic);
    final notification = center.pending[WeeklyAnalysisService.notificationId];
    expect(notification?.title, 'Deine Wochenanalyse ist da');
    expect(notification?.body, startsWith('1 neue Empfehlung'));

    // Gleiche Woche: kein zweiter Lauf.
    expect(await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue()), isNull);
    expect(tasks, hasLength(1));
  });

  testWidgets('gezählt wird Geändertes, nicht Unverändertes und weiter Verworfenes', (tester) async {
    final (container, center) = await open(tester);
    final settings = container.read(coachSettingsProvider);
    settings.weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true);
    Future<int?> run() {
      center.pending.clear();
      return tester.runAsync<int?>(() {
        settings.weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true);
        return container.read(weeklyAnalysisProvider).runIfDue();
      });
    }

    expect(await run(), 1);
    expect(await run(), 0);
    expect(center.pending, isNot(contains(WeeklyAnalysisService.notificationId)));
    text = 'Vor Intervallen 9 Stunden Schlaf einplanen.';
    expect(await run(), 1);
    expect(center.pending, contains(WeeklyAnalysisService.notificationId));
    final id = settings.insights.firstWhere((insight) => insight.text == text).id;
    await tester.runAsync(() async {
      settings.insights = InsightInbox.setStatus(
        InsightStatus.dismissed,
        id: id,
        insights: settings.insights,
        now: DateTime.now(),
      );
    });
    text = 'Vor Intervallen 10 Stunden Schlaf einplanen.';
    expect(await run(), 0);
  });

  testWidgets('Mitteilung abgeschaltet: Analyse läuft, meldet sich aber nicht', (tester) async {
    final (container, center) = await open(tester);
    final settings = container.read(coachSettingsProvider);
    settings
      ..weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true)
      ..reminders = (settings.reminders.copy()..weeklyAnalysis = false);
    expect(await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue()), 1);
    expect(center.pending, isNot(contains(WeeklyAnalysisService.notificationId)));
  });

  testWidgets('Fehlschlag: kein „gelaufen“, nächster Versuch erst später', (tester) async {
    final (container, center) = await open(tester);
    final settings = container.read(coachSettingsProvider);
    settings.weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true);
    status = 503;
    expect(await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue()), isNull);
    expect(settings.weeklyAnalysis.lastRun, isNull);
    expect(settings.weeklyAnalysis.lastAttempt, isNotNull);
    expect(center.pending, isEmpty);
    status = 200;
    expect(await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue()), isNull);
    expect(tasks, hasLength(1));
  });

  testWidgets('nur mit „KI nutzen: Vollständig“', (tester) async {
    final (container, _) = await open(tester);
    final settings = container.read(coachSettingsProvider);
    settings
      ..weeklyAnalysis = const WeeklyAnalysisSettings(enabled: true)
      ..ai = settings.ai.copyWith(mode: AIMode.onRequest);
    expect(await tester.runAsync(() => container.read(weeklyAnalysisProvider).runIfDue()), isNull);
    expect(tasks, isEmpty);
  });
}
