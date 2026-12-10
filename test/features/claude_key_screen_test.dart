// Ich › KI und Automatisierung › Eigener Claude-Key: Darstellung, Prüfen, Barrierefreiheit und große Schrift.
import 'dart:async';
import 'dart:convert';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/claude_key_screen.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

/// Testwert in der Form eines Anthropic-Keys (kein echter Key).
const key = 'sk-ant-api03-TESTKEY_nicht_echt_0123456789abcdef';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  /// Nachgebauter Worker: antwortet mit Claude, wenn ein eigener Key mitkommt.
  final worker = FakeHttpTransport((request) {
    final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
    final own = body['ownKey'] as Map<String, Object?>?;
    return HttpResponse(
      200,
      utf8.encode(
        jsonEncode({
          'output': {'ok': true, 'gruss': 'Hallo'},
          'model': own?['model'] ?? 'gemini-3.6-flash',
          'provider': own == null ? 'gemini' : 'anthropic',
        }),
      ),
    );
  });

  Future<ProviderContainer> open(WidgetTester tester, {bool withKey = false, double textScale = 1}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    worker.requests.clear();
    final widget = await tester.runAsync(() async {
      final widget = await app(
        onboarded: true,
        overrides: [workerTransportProvider.overrideWithValue(worker)],
      ) as UncontrolledProviderScope;
      final container = widget.container;
      await container.read(settingsStoreProvider).setString(SettingsKeys.workerURL, 'https://coach-ai.example.dev');
      await container.read(secretsProvider).set(SecretKey.aiAppToken, 'app-token');
      if (withKey) await container.read(secretsProvider).set(SecretKey.anthropicApiKey, key);
      return widget;
    });
    await tester.pumpWidget(widget!);
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar))).push(
        MaterialPageRoute<void>(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const ClaudeKeyScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return widget.container;
  }

  testWidgets('ohne Key: Schalter gesperrt, Modelle mit Standardwahl', (tester) async {
    await open(tester);
    expect(find.text('Eigenen Claude-Key nutzen'), findsOneWidget);
    final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile).first);
    expect(toggle.value, isFalse);
    expect(toggle.onChanged, isNull);
    // Kostenlos weiter ist Standard und lässt sich auch ohne Key schon einstellen.
    final fallback = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Bei leerem Guthaben kostenlos weiter'),
    );
    expect(fallback.value, isTrue);
    expect(find.text('Claude Haiku 5.5'), findsOneWidget);
    expect(find.text('Claude Opus 5.5'), findsOneWidget);
    expect(find.text('Verbindung prüfen'), findsNothing);
  });

  testWidgets('mit Key: gekürzt angezeigt, Prüfen meldet beide Modelle', (tester) async {
    final container = await open(tester, withKey: true);
    expect(find.text('sk-ant-…cdef'), findsOneWidget);
    expect(find.textContaining(key), findsNothing);
    await tester.tap(find.text('Verbindung prüfen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Verbindung ok'), findsOneWidget);
    // Nur die beiden Prüfanfragen tragen den Key (andere Worker-Aufrufe beim Start zählen nicht).
    expect(worker.requests.where((request) => utf8.decode(request.body ?? []).contains('ownKey')), hasLength(2));
    // Prüfen schaltet nicht ein; das bleibt eine bewusste Entscheidung.
    expect(container.read(coachSettingsProvider).claude.enabled, isFalse);
    await tester.tap(find.text('Eigenen Claude-Key nutzen'));
    await tester.pumpAndSettle();
    expect(container.read(coachSettingsProvider).claude.enabled, isTrue);
  });

  testWidgets('Löschen fragt nach und schaltet aus', (tester) async {
    final container = await open(tester, withKey: true);
    await tester.ensureVisible(find.text('Key löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Key löschen'));
    await tester.pumpAndSettle();
    // Adaptiver Dialog (je nach Plattform Material oder Cupertino): der Knopf ist der zuletzt gefundene Text.
    expect(find.text('Claude-Key löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(container.read(secretsProvider).string(SecretKey.anthropicApiKey), isNull);
    expect(find.textContaining('Key gelöscht'), findsOneWidget);
  });

  testWidgets('Tap-Flächen, Beschriftungen, Kontrast', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, withKey: true);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('große Schrift ohne Überlauf', (tester) async {
    await open(tester, withKey: true, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
