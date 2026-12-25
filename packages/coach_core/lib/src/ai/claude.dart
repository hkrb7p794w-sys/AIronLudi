import '../l10n/l10n.dart';
import '../util/enum_codec.dart';

/// Claude-Modelle für den eigenen Anthropic-Key („Bring Your Own Key“). Rohwert = Modell-ID der Anthropic-API; der
/// Worker kennt dieselbe Liste (`worker/src/anthropic.ts`, `CLAUDE_MODELS`).
enum ClaudeModel implements RawEnum {
  haiku('claude-haiku-5-5'),
  sonnet('claude-sonnet-5-5'),
  opus('claude-opus-5-5');

  const ClaudeModel(this.rawValue);

  @override
  final String rawValue;

  String get label => switch (this) {
    haiku => 'Claude Haiku 5.5',
    sonnet => 'Claude Sonnet 5.5',
    opus => 'Claude Opus 5.5',
  };

  /// Listenpreis in US-Dollar je Million Tokens (Eingabe, Ausgabe), Stand 12/2026.
  (double, double) get pricePerMillion => switch (this) {
    haiku => (0.1, 0.5),
    sonnet => (2, 10),
    opus => (4, 20),
  };

  String get detail => switch (this) {
    haiku => tr('Schnell und sehr günstig. Gut für kurze Notizen, Hinweise und Etiketten.'),
    sonnet => tr('Ausgewogen: zügig und gründlich.'),
    opus => tr('Am gründlichsten, dafür langsamer und teurer. Für Analysen, Pläne und den Chat.'),
  };
}

/// Wie anspruchsvoll eine KI-Aufgabe ist: bestimmt, welches der beiden gewählten Modelle sie bekommt.
enum ClaudeTaskTier {
  /// Kurze, klar umrissene Antworten.
  simple,

  /// Analysen, Gespräche, Fotos und lange Pläne.
  complex,
}

/// Zuordnung der Worker-Aufgaben (`worker/src/tasks.ts`) zu den beiden Modellstufen.
abstract final class ClaudeRouting {
  static const simpleTasks = {
    'ping',
    'daily_note',
    'personal_note',
    'gym_hints',
    'meal_amend',
    'nutrition_label',
    'meal_now',
  };

  /// Unbekannte (neue) Aufgaben gelten als anspruchsvoll: lieber gründlich als falsch.
  static ClaudeTaskTier tier(String task) =>
      simpleTasks.contains(task) ? ClaudeTaskTier.simple : ClaudeTaskTier.complex;

  /// Für die Einstellungen: was unter „einfach“ bzw. „anspruchsvoll“ läuft.
  static String describe(ClaudeTaskTier tier) => switch (tier) {
    ClaudeTaskTier.simple => tr(
      'Tagesnotiz, Gym-Tipps, Etiketten, Korrekturen an Mahlzeiten, „Was jetzt?“, Verbindungstest',
    ),
    ClaudeTaskTier.complex => tr('KI-Analyse, Chat, Mahlzeit-Fotos, Ernährungsauswertung, Trainingspläne, Rezepte'),
  };

  /// Fehler des eigenen Keys (`code` des Workers, `worker/src/anthropic.ts`), bei denen die Anfrage auf Wunsch über den
  /// kostenlosen Standardweg wiederholt wird: Guthaben leer, Ausgaben- oder Ratenlimit, Key ungültig oder gesperrt,
  /// Modell oder Anthropic nicht erreichbar. Nicht dabei: Ablehnung, abgeschnittene oder zu große Anfrage und falsches
  /// Bildformat (das läge an der Anfrage, nicht am Konto) sowie Zeitüberschreitung (sonst wartet man doppelt so lange).
  static const fallbackCodes = {
    'claude_billing',
    'claude_spend_limit',
    'claude_rate_limited',
    'claude_key_invalid',
    'claude_forbidden',
    'claude_model_unavailable',
    'claude_unavailable',
    'claude_unreachable',
  };

  static bool fallsBack(String? code) => code != null && fallbackCodes.contains(code);
}

/// Einstellungen für den eigenen Claude-Key. Der Key selbst liegt nur im sicheren Speicher des Geräts und je Benutzer
/// (nie hier, nie in Sicherungen). Aktiv wirkt nur mit hinterlegtem Key; sonst bleibt der Standardweg über den Worker.
final class ClaudeSettings {
  const ClaudeSettings({
    this.enabled = false,
    this.simpleModel = ClaudeModel.haiku,
    this.complexModel = ClaudeModel.opus,
    this.fallbackToFree = true,
  });

  final bool enabled;
  final ClaudeModel simpleModel;
  final ClaudeModel complexModel;

  /// Ist das Guthaben leer, ein Limit erreicht oder Anthropic nicht erreichbar ([ClaudeRouting.fallbackCodes]): die
  /// Anfrage über den kostenlosen Standardweg des Workers wiederholen statt mit einem Fehler abzubrechen.
  final bool fallbackToFree;

  ClaudeModel model(ClaudeTaskTier tier) => switch (tier) {
    ClaudeTaskTier.simple => simpleModel,
    ClaudeTaskTier.complex => complexModel,
  };

  ClaudeModel modelFor(String task) => model(ClaudeRouting.tier(task));

  ClaudeSettings copyWith({bool? enabled, ClaudeModel? simpleModel, ClaudeModel? complexModel, bool? fallbackToFree}) =>
      ClaudeSettings(
        enabled: enabled ?? this.enabled,
        simpleModel: simpleModel ?? this.simpleModel,
        complexModel: complexModel ?? this.complexModel,
        fallbackToFree: fallbackToFree ?? this.fallbackToFree,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'simpleModel': simpleModel.rawValue,
    'complexModel': complexModel.rawValue,
    'fallbackToFree': fallbackToFree,
  };

  /// Tolerant: unbekannte Modelle (z. B. aus einer neueren Version) fallen auf die Standards zurück.
  static ClaudeSettings fromJson(Object? json) {
    if (json is! Map) return const ClaudeSettings();
    return ClaudeSettings(
      enabled: json['enabled'] == true,
      simpleModel: enumFromRaw(ClaudeModel.values, json['simpleModel']) ?? ClaudeModel.haiku,
      complexModel: enumFromRaw(ClaudeModel.values, json['complexModel']) ?? ClaudeModel.opus,
      // Fehlt der Schlüssel (gespeichert vor dieser Einstellung), gilt der Standard „ausweichen“.
      fallbackToFree: json['fallbackToFree'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClaudeSettings &&
      other.enabled == enabled &&
      other.simpleModel == simpleModel &&
      other.complexModel == complexModel &&
      other.fallbackToFree == fallbackToFree;

  @override
  int get hashCode => Object.hash(enabled, simpleModel, complexModel, fallbackToFree);

  @override
  String toString() =>
      'ClaudeSettings($enabled, ${simpleModel.rawValue}, ${complexModel.rawValue}, fallback: $fallbackToFree)';
}

/// Form eines Anthropic-API-Keys (wie der Worker prüft): `sk-ant-…`, keine Leer- oder Steuerzeichen, kein Admin-Key.
/// Nur eine Vorprüfung beim Eingeben; ob der Key gilt, zeigt erst „Verbindung prüfen“.
abstract final class ClaudeKeyFormat {
  static final _pattern = RegExp(r'^sk-ant-[A-Za-z0-9_-]{20,250}$');

  static bool isValid(String key) => _pattern.hasMatch(key) && !key.startsWith('sk-ant-admin');

  /// Eingefügten Text bereinigen: Leerzeichen und Zeilenumbrüche am Rand (häufig beim Kopieren) fallen weg.
  static String normalize(String text) => text.trim();

  /// Anzeige ohne den Key preiszugeben: Anfang und die letzten vier Zeichen.
  static String masked(String key) {
    if (key.length <= 12) return '••••';
    return '${key.substring(0, 7)}…${key.substring(key.length - 4)}';
  }
}
