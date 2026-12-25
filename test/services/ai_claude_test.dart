// Eigener Claude-Key (BYOK): wann der Key mitgeht, wohin, und was bei Fehlern passiert.
import 'dart:convert';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/settings/claude_key_controller.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testwert in der Form eines Anthropic-Keys (kein echter Key).
const key = 'sk-ant-api03-TESTKEY_nicht_echt_0123456789abcdef';

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late CoachSettings coach;
  late (int, String) Function(HttpRequest request) handler;
  late FakeHttpTransport transport;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    coach = CoachSettings(store);
    handler = (request) {
      final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
      final own = body['ownKey'] as Map<String, Object?>?;
      return (
        200,
        jsonEncode({
          'output': {'ok': true, 'gruss': 'Hallo'},
          'model': own?['model'] ?? 'gemini-3.6-flash',
          'provider': own == null ? 'gemini' : 'anthropic',
          'usage': {'inputTokens': 100, 'outputTokens': 20, 'listPriceUsd': 0.0005},
        }),
      );
    };
    transport = FakeHttpTransport((request) {
      final (status, body) = handler(request);
      return HttpResponse(status, utf8.encode(body));
    });
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  Future<AIClient> client({String? claudeKey}) async {
    final ai = AIClient(
      secrets: Secrets.memory({SecretKey.aiAppToken: 'app-token', SecretKey.anthropicApiKey: ?claudeKey}),
      settings: store,
      transport: transport,
    )..claude = (() => coach.claude);
    await store.setString(SettingsKeys.workerURL, 'https://coach-ai.example.workers.dev');
    return ai;
  }

  Map<String, Object?> sentBody(int index) =>
      jsonDecode(utf8.decode(transport.requests[index].body!)) as Map<String, Object?>;

  group('AIClient', () {
    tearDown(() => L10n.language = AppLanguage.german);

    test('Sprache: nur Englisch wird mitgeschickt, Meldungen kommen übersetzt an', () async {
      final ai = await client();
      await ai.run('ping');
      L10n.language = AppLanguage.english;
      await ai.run('ping');
      expect(sentBody(0), isNot(contains('language')));
      expect(sentBody(1)['language'], 'en');
      handler = (_) => (400, jsonEncode({'error': 'Unbekannte Aufgabe'}));
      await expectLater(
        ai.run('ping'),
        throwsA(isA<AIClientError>().having((error) => error.message, 'message', 'Unknown task')),
      );
    });

    test('ohne Key oder ausgeschaltet: Standardweg ohne ownKey', () async {
      final ai = await client();
      coach.claude = const ClaudeSettings(enabled: true);
      expect(ai.claudeModelFor('daily_note'), isNull);
      await ai.run('ping');

      final withKey = await client(claudeKey: key);
      coach.claude = const ClaudeSettings();
      expect(withKey.claudeModelFor('daily_note'), isNull);
      await withKey.run('ping');

      expect(sentBody(0), isNot(contains('ownKey')));
      expect(sentBody(1), isNot(contains('ownKey')));
    });

    test('aktiv: Key und Modell je Aufgabe nur im Anfragekörper', () async {
      final ai = await client(claudeKey: key);
      coach.claude = const ClaudeSettings(enabled: true);
      final simple = await ai.run('daily_note');
      final complex = await ai.run('ai_insights');
      expect(simple.provider, 'anthropic');
      expect(sentBody(0)['ownKey'], {'provider': 'anthropic', 'apiKey': key, 'model': 'claude-haiku-5-5'});
      expect(complex.model, 'claude-opus-5-5');
      expect((sentBody(1)['ownKey']! as Map)['model'], 'claude-opus-5-5');
      for (final request in transport.requests) {
        expect(request.url.toString(), 'https://coach-ai.example.workers.dev/v1/ai/generate');
        expect(request.headers.values.join(' '), isNot(contains(key)));
        expect(request.url.toString(), isNot(contains(key)));
      }
    });

    test('Verbindungstest mit bestimmtem Modell, auch wenn ausgeschaltet', () async {
      final ai = await client(claudeKey: key);
      await ai.run('ping', claudeModel: ClaudeModel.sonnet);
      expect((sentBody(0)['ownKey']! as Map)['model'], 'claude-sonnet-5-5');
    });

    test('ohne Abo geht nur das Erfassen zum Worker', () async {
      final ai = await client()
        ..access = () => const AppAccess(edition: AppEdition.store, plan: AppPlan.free);
      expect(ai.allows('coach_chat'), isFalse);
      expect(ai.allows('meal_analyze'), isTrue);
      await expectLater(ai.run('coach_chat'), throwsA(AIClientError.plusRequired));
      expect(transport.requests, isEmpty);
      await ai.run('meal_analyze');
      expect(sentBody(0)['task'], 'meal_analyze');
    });

    test('ohne Key kein erzwungener Claude-Aufruf', () async {
      final ai = await client();
      await expectLater(ai.run('ping', claudeModel: ClaudeModel.haiku), throwsA(AIClientError.claudeKeyMissing));
      expect(transport.requests, isEmpty);
    });

    test('älterer Worker ohne eigene Keys wird erkannt', () async {
      final ai = await client(claudeKey: key);
      handler = (_) => (200, '{"output": {"ok": true}, "model": "gemini-3.6-flash", "provider": "gemini"}');
      await expectLater(ai.run('ping', claudeModel: ClaudeModel.haiku), throwsA(AIClientError.claudeUnsupported));
    });

    test('Fehler des eigenen Keys kommen mit der Meldung des Workers an', () async {
      final ai = await client(claudeKey: key);
      coach.claude = const ClaudeSettings(enabled: true);
      handler = (_) => (422, '{"error": "Dein Anthropic-Guthaben ist aufgebraucht.", "code": "claude_billing"}');
      await expectLater(
        ai.run('ai_insights'),
        throwsA(const AIClientError.http(422, 'Dein Anthropic-Guthaben ist aufgebraucht.')),
      );
      handler = (_) => (429, '{"error": "Zu viele Anfragen an Claude.", "code": "claude_rate_limited"}');
      await expectLater(ai.run('ai_insights'), throwsA(const AIClientError.http(429, 'Zu viele Anfragen an Claude.')));
    });

    test('leeres Guthaben: kostenlos über den Standardweg weiter, Claude-Versuch im Protokoll', () async {
      final ai = await client(claudeKey: key);
      final usage = <AIUsageEntry>[];
      ai.onUsage = usage.add;
      coach.claude = const ClaudeSettings(enabled: true);
      handler = (request) {
        final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
        if (body.containsKey('ownKey')) {
          return (422, '{"error": "Dein Anthropic-Guthaben ist aufgebraucht.", "code": "claude_billing"}');
        }
        return (200, '{"output": {"ok": true}, "model": "gemini-3.6-flash", "provider": "gemini"}');
      };
      final response = await ai.run('ai_insights');
      expect(response.provider, 'gemini');
      expect(transport.requests, hasLength(2));
      expect(sentBody(0), contains('ownKey'));
      expect(sentBody(1), isNot(contains('ownKey')));
      expect([for (final entry in usage) (entry.provider, entry.ok)], [('anthropic', false), ('gemini', true)]);
      expect(usage.first.error, contains('kostenlosen Standardweg'));
    });

    test('kein Ausweichen: abgeschaltet, Verbindungstest oder Fehler der Anfrage', () async {
      final ai = await client(claudeKey: key);
      handler = (_) => (429, '{"error": "Zu viele Anfragen an Claude.", "code": "claude_rate_limited"}');
      coach.claude = const ClaudeSettings(enabled: true, fallbackToFree: false);
      await expectLater(ai.run('ai_insights'), throwsA(isA<AIHttpError>()));
      expect(transport.requests, hasLength(1));

      coach.claude = const ClaudeSettings(enabled: true);
      await expectLater(ai.run('ping', claudeModel: ClaudeModel.haiku), throwsA(isA<AIHttpError>()));
      expect(transport.requests, hasLength(2));

      handler = (_) => (422, '{"error": "Claude hat die Anfrage abgelehnt.", "code": "claude_refused"}');
      await expectLater(ai.run('ai_insights'), throwsA(isA<AIHttpError>()));
      expect(transport.requests, hasLength(3));
    });

    test('Key speichern, kürzen und löschen', () async {
      final ai = await client();
      await ai.setClaudeKey('  $key\n');
      expect(ai.claudeKey, key);
      await ai.setClaudeKey(null);
      expect(ai.hasClaudeKey, isFalse);
    });

    test('neue Worker-Adresse meldet den Wechsel', () async {
      final ai = await client(claudeKey: key);
      var changes = 0;
      ai.onServerChanged = () => changes += 1;
      await ai.configure(url: 'https://coach-ai.example.workers.dev/', token: '');
      expect(changes, 0);
      await ai.configure(url: 'https://anderer.example.workers.dev', token: 'neu');
      expect(changes, 1);
      expect(ai.claudeKey, key);
    });
  });

  group('ClaudeKeyController', () {
    Future<(ClaudeKeyController, AIClient)> controller({String? claudeKey}) async {
      final ai = await client(claudeKey: claudeKey);
      return (ClaudeKeyController(ai: ai, settings: coach), ai);
    }

    test('ungültiger Key wird nicht gespeichert', () async {
      final (page, ai) = await controller();
      page.setKeyInput('sk-proj-abc');
      await page.saveKey();
      expect(ai.hasClaudeKey, isFalse);
      expect(page.status?.ok, isFalse);
      expect(transport.requests, isEmpty);
    });

    test('erster gültiger Key: speichern, beide Modelle prüfen, einschalten', () async {
      final (page, ai) = await controller();
      page.setKeyInput(' $key ');
      await page.saveKey();
      expect(ai.claudeKey, key);
      expect(page.keyInput, isEmpty);
      expect(
        [for (var i = 0; i < transport.requests.length; i++) (sentBody(i)['ownKey']! as Map)['model']],
        ['claude-haiku-5-5', 'claude-opus-5-5'],
      );
      expect(page.status?.ok, isTrue);
      expect(page.status?.text, contains('Claude Haiku 5.5, Claude Opus 5.5'));
      expect(coach.claude.enabled, isTrue);
      expect(page.isActive, isTrue);
      expect(page.maskedKey, 'sk-ant-…cdef');
    });

    test('abgelehnter Key: Meldung, nicht eingeschaltet', () async {
      final (page, _) = await controller();
      handler = (_) =>
          (422, '{"error": "Anthropic hat deinen Claude-API-Key abgelehnt.", "code": "claude_key_invalid"}');
      page.setKeyInput(key);
      await page.saveKey();
      expect(page.status?.ok, isFalse);
      expect(page.status?.text, contains('abgelehnt'));
      expect(coach.claude.enabled, isFalse);
      expect(transport.requests, hasLength(1));
    });

    test('gleiche Modelle werden nur einmal geprüft', () async {
      final (page, _) = await controller(claudeKey: key);
      page.setModel(ClaudeTaskTier.complex, ClaudeModel.haiku);
      expect(await page.check(), isTrue);
      expect(transport.requests, hasLength(1));
    });

    test('ohne Worker keine Prüfung', () async {
      final (page, _) = await controller(claudeKey: key);
      await store.remove(SettingsKeys.workerURL);
      expect(await page.check(), isFalse);
      expect(page.status?.text, contains('KI-Worker'));
    });

    test('einschalten nur mit Key; löschen schaltet aus', () async {
      final (page, ai) = await controller();
      page.setEnabled(true);
      expect(coach.claude.enabled, isFalse);
      expect(page.status?.text, contains('zuerst'));
      await ai.setClaudeKey(key);
      page.setEnabled(true);
      expect(coach.claude.enabled, isTrue);
      await page.deleteKey();
      expect(ai.hasClaudeKey, isFalse);
      expect(coach.claude.enabled, isFalse);
      expect(page.isActive, isFalse);
    });

    test('Modellwahl wird gespeichert', () async {
      final (page, _) = await controller(claudeKey: key);
      page.setModel(ClaudeTaskTier.simple, ClaudeModel.sonnet);
      expect(CoachSettings(store).claude.simpleModel, ClaudeModel.sonnet);
    });
  });
}
