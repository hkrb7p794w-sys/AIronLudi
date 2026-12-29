import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/settings/coach_settings.dart';
import '../../services/ai/ai_client.dart';
import '../../ui/error_text.dart';

/// Ergebnis der letzten Aktion auf der Seite „Eigener Claude-Key“.
final class ClaudeKeyStatus {
  const ClaudeKeyStatus(this.text, {this.ok = false});

  final String text;

  /// `true`: Erfolg (grün), sonst Hinweis oder Fehler.
  final bool ok;
}

/// Zustand der Seite „Eigener Claude-Key“: Key hinterlegen, prüfen, aktivieren, Modelle wählen, löschen. Der Key liegt
/// nur im sicheren Speicher dieses Geräts (je Benutzer); dieser Controller zeigt ihn nie vollständig an.
final class ClaudeKeyController extends ChangeNotifier {
  ClaudeKeyController({required this._ai, required this._settings});

  final AIClient _ai;
  final CoachSettings _settings;

  /// Eingabefeld; nach dem Speichern sofort geleert.
  String keyInput = '';
  ClaudeKeyStatus? status;
  bool isBusy = false;

  bool get hasKey => _ai.hasClaudeKey;
  String? get maskedKey => switch (_ai.claudeKey) {
    final key? => ClaudeKeyFormat.masked(key),
    null => null,
  };

  ClaudeSettings get settings => _settings.claude;

  /// Läuft die KI gerade über den eigenen Key?
  bool get isActive => settings.enabled && hasKey;

  /// Worker eingerichtet? Ohne ihn geht auch der eigene Key nicht (Prompts und Prüfungen liegen im Worker).
  bool get workerConfigured => _ai.isConfigured;

  void setKeyInput(String text) {
    keyInput = text;
    notifyListeners();
  }

  /// Speichert den eingegebenen Key und prüft ihn sofort. Beim ersten gültigen Key wird er auch eingeschaltet.
  Future<void> saveKey() async {
    final key = ClaudeKeyFormat.normalize(keyInput);
    if (!ClaudeKeyFormat.isValid(key)) {
      status = ClaudeKeyStatus(
        tr(
          'Das sieht nicht wie ein Anthropic-API-Key aus. Er beginnt mit „sk-ant-“ und steht in der Claude Console '
          'unter „API Keys“.',
        ),
      );
      notifyListeners();
      return;
    }
    final first = !hasKey;
    await _ai.setClaudeKey(key);
    keyInput = '';
    status = ClaudeKeyStatus(tr('Key im sicheren Speicher abgelegt. Verbindung wird geprüft …'));
    notifyListeners();
    final ok = await check();
    if (ok && first && !settings.enabled) {
      _settings.claude = settings.copyWith(enabled: true);
      status = ClaudeKeyStatus(tr('{0} Der eigene Claude-Key ist jetzt aktiv.', [status!.text]), ok: true);
      notifyListeners();
    }
  }

  /// „Verbindung prüfen“: kurzer Test mit jedem gewählten Modell (kostet Bruchteile eines Cents).
  Future<bool> check() async {
    if (!hasKey) {
      status = ClaudeKeyStatus(tr('Noch kein Key hinterlegt.'));
      notifyListeners();
      return false;
    }
    if (!workerConfigured) {
      status = ClaudeKeyStatus(
        tr(
          'Der KI-Worker ist noch nicht eingerichtet (Ich › Technik › KI-Worker). Der eigene Key läuft über '
          'ihn.',
        ),
      );
      notifyListeners();
      return false;
    }
    isBusy = true;
    notifyListeners();
    try {
      final models = {settings.simpleModel, settings.complexModel};
      final answers = <String>[];
      for (final model in models) {
        final response = await _ai.run('ping', claudeModel: model);
        answers.add(
          response.model == model.rawValue ? model.label : tr('{0} (über {1})', [model.label, response.model]),
        );
      }
      status = ClaudeKeyStatus(tr('Verbindung ok: {0}.', [answers.join(', ')]), ok: true);
      return true;
    } on AIClientError catch (error) {
      status = ClaudeKeyStatus(error.message);
      return false;
    } on Object catch (error) {
      status = ClaudeKeyStatus(userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.')));
      return false;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  void setEnabled(bool value) {
    if (value && !hasKey) {
      status = ClaudeKeyStatus(tr('Bitte zuerst einen Key hinterlegen.'));
      notifyListeners();
      return;
    }
    _settings.claude = settings.copyWith(enabled: value);
    status = null;
    notifyListeners();
  }

  /// Bei leerem Guthaben, erreichtem Limit oder Ausfall von Anthropic über den kostenlosen Standardweg weiter.
  void setFallbackToFree(bool value) {
    _settings.claude = settings.copyWith(fallbackToFree: value);
    notifyListeners();
  }

  void setModel(ClaudeTaskTier tier, ClaudeModel model) {
    _settings.claude = switch (tier) {
      ClaudeTaskTier.simple => settings.copyWith(simpleModel: model),
      ClaudeTaskTier.complex => settings.copyWith(complexModel: model),
    };
    notifyListeners();
  }

  /// Löscht den Key aus dem sicheren Speicher und schaltet den eigenen Key aus; danach gilt der Standardweg.
  Future<void> deleteKey() async {
    await _ai.setClaudeKey(null);
    _settings.claude = settings.copyWith(enabled: false);
    keyInput = '';
    status = ClaudeKeyStatus(tr('Key gelöscht. Die KI läuft wieder über den Standardweg.'));
    notifyListeners();
  }
}
