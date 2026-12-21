// Eigener Claude-Key (neu in AIronLudi, docs/decisions.md „Eigener Claude-Key“).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Aufgaben des Workers (`worker/src/tasks.ts`, `TASKS`).
const workerTasks = [
  'ping',
  'daily_note',
  'personal_note',
  'meal_analyze',
  'meal_amend',
  'meal_leftovers',
  'nutrition_label',
  'nutrition_review',
  'gym_hints',
  'gym_plan',
  'coach_chat',
  'ai_insights',
  'meal_now',
  'weekly_menu',
  'weekly_recipes',
  'pantry_recipes',
  'offer_scan',
  'offer_search',
  'cook_plan',
];

/// Fehlercodes des eigenen Keys im Worker (`worker/src/anthropic.ts`, `errorFor`, `textOf`, `generateWithOwnKey`).
const workerClaudeCodes = [
  'claude_key_format',
  'claude_model_unknown',
  'claude_image_type',
  'claude_key_invalid',
  'claude_billing',
  'claude_forbidden',
  'claude_model_unavailable',
  'claude_too_large',
  'claude_spend_limit',
  'claude_rate_limited',
  'claude_rejected',
  'claude_unavailable',
  'claude_refused',
  'claude_truncated',
  'claude_timeout',
  'claude_unreachable',
];

void main() {
  group('ClaudeModel', () {
    test('Modell-IDs wie in der Anthropic-API und im Worker', () {
      expect(ClaudeModel.values.map((model) => model.rawValue), [
        'claude-haiku-5-5',
        'claude-sonnet-5-5',
        'claude-opus-5-5',
      ]);
    });

    test('schnelles Modell ist das günstigste', () {
      final prices = ClaudeModel.values.map((model) => model.pricePerMillion.$2).toList();
      expect(prices, orderedEquals([...prices]..sort()));
    });
  });

  group('ClaudeRouting', () {
    test('kurze Aufgaben sind einfach, Analysen, Fotos und Pläne anspruchsvoll', () {
      for (final task in ['ping', 'daily_note', 'personal_note', 'gym_hints', 'meal_amend', 'nutrition_label']) {
        expect(ClaudeRouting.tier(task), ClaudeTaskTier.simple, reason: task);
      }
      for (final task in ['ai_insights', 'coach_chat', 'nutrition_review', 'meal_analyze', 'gym_plan']) {
        expect(ClaudeRouting.tier(task), ClaudeTaskTier.complex, reason: task);
      }
      expect(ClaudeRouting.tier('weekly_recipes'), ClaudeTaskTier.complex);
    });

    test('neue Aufgaben gelten als anspruchsvoll', () {
      expect(ClaudeRouting.tier('neue_aufgabe'), ClaudeTaskTier.complex);
    });

    test('jede einfache Aufgabe gibt es im Worker', () {
      expect(workerTasks, containsAll(ClaudeRouting.simpleTasks));
    });

    test('kostenlos weiter nur bei Konto- und Verfügbarkeitsfehlern', () {
      expect(workerClaudeCodes, containsAll(ClaudeRouting.fallbackCodes));
      for (final code in ['claude_billing', 'claude_spend_limit', 'claude_rate_limited', 'claude_key_invalid']) {
        expect(ClaudeRouting.fallsBack(code), isTrue, reason: code);
      }
      // Liegt es an der Anfrage selbst oder dauert es schon lange, hilft ein zweiter Anbieter nicht.
      for (final code in ['claude_refused', 'claude_truncated', 'claude_too_large', 'claude_timeout', 'ai_invalid']) {
        expect(ClaudeRouting.fallsBack(code), isFalse, reason: code);
      }
      expect(ClaudeRouting.fallsBack(null), isFalse);
    });
  });

  group('ClaudeSettings', () {
    test('Standard: aus, Haiku für Einfaches, Opus für Anspruchsvolles, sonst kostenlos weiter', () {
      const settings = ClaudeSettings();
      expect(settings.enabled, isFalse);
      expect(settings.fallbackToFree, isTrue);
      expect(settings.modelFor('daily_note'), ClaudeModel.haiku);
      expect(settings.modelFor('ai_insights'), ClaudeModel.opus);
    });

    test('Modellwahl je Stufe', () {
      const settings = ClaudeSettings(simpleModel: ClaudeModel.sonnet, complexModel: ClaudeModel.sonnet);
      for (final task in workerTasks) {
        expect(settings.modelFor(task), ClaudeModel.sonnet);
      }
    });

    test('JSON hin und zurück, ohne Key', () {
      const settings = ClaudeSettings(
        enabled: true,
        simpleModel: ClaudeModel.sonnet,
        complexModel: ClaudeModel.haiku,
        fallbackToFree: false,
      );
      final json = settings.toJson();
      expect(json, {
        'enabled': true,
        'simpleModel': 'claude-sonnet-5-5',
        'complexModel': 'claude-haiku-5-5',
        'fallbackToFree': false,
      });
      expect(ClaudeSettings.fromJson(json), settings);
    });

    test('liest tolerant', () {
      expect(ClaudeSettings.fromJson(null), const ClaudeSettings());
      expect(ClaudeSettings.fromJson({'enabled': 'ja', 'simpleModel': 'claude-9'}), const ClaudeSettings());
      expect(ClaudeSettings.fromJson({'enabled': true}).enabled, isTrue);
      // Gespeichert vor der Einstellung „kostenlos weiter“: Standard an.
      expect(ClaudeSettings.fromJson({'enabled': true}).fallbackToFree, isTrue);
    });
  });

  group('ClaudeKeyFormat', () {
    const key = 'sk-ant-api03-TESTKEY_nicht_echt_0123456789abcdef';

    test('erkennt die Form eines API-Keys', () {
      expect(ClaudeKeyFormat.isValid(key), isTrue);
      expect(ClaudeKeyFormat.isValid('sk-ant-admin01-abcdefghijklmnopqrstuvwxyz'), isFalse);
      expect(ClaudeKeyFormat.isValid('sk-proj-abcdefghijklmnopqrstuvwxyz'), isFalse);
      expect(ClaudeKeyFormat.isValid('$key x'), isFalse);
      expect(ClaudeKeyFormat.isValid(''), isFalse);
    });

    test('bereinigt eingefügten Text', () {
      expect(ClaudeKeyFormat.normalize('  $key\n'), key);
    });

    test('zeigt den Key nur gekürzt', () {
      expect(ClaudeKeyFormat.masked(key), 'sk-ant-…cdef');
      expect(ClaudeKeyFormat.masked('kurz'), '••••');
    });
  });

  group('Fehlertexte und Protokoll', () {
    test('Meldungen des Workers zum eigenen Key kommen unverändert an', () {
      const text = 'Dein Anthropic-Guthaben ist aufgebraucht.';
      expect(AIErrorText.message(status: 422, code: 'claude_billing', detail: text), text);
      expect(AIErrorText.message(status: 429, code: 'claude_rate_limited', detail: text), text);
      expect(AIErrorText.message(status: 502, code: 'claude_unavailable', detail: text), text);
      expect(AIErrorText.isTemporary(422), isFalse);
    });

    test('Anbietername für Claude mit eigenem Key', () {
      expect(AIUsageLog.providerLabel('anthropic'), 'Claude (eigener Key)');
      expect(AIUsageLog.providerLabel('gemini'), 'Google Gemini');
      expect(AIUsageLog.providerLabel('–'), 'ohne Antwort');
    });
  });
}
