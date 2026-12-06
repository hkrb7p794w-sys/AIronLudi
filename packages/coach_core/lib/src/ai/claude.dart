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
    haiku => 'Schnell und sehr günstig. Gut für kurze Notizen, Hinweise und Etiketten.',
    sonnet => 'Ausgewogen: zügig und gründlich.',
    opus => 'Am gründlichsten, dafür langsamer und teurer. Für Analysen, Pläne und den Chat.',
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
    ClaudeTaskTier.simple =>
      'Tagesnotiz, Gym-Tipps, Etiketten, Korrekturen an Mahlzeiten, „Was jetzt?“, Verbindungstest',
    ClaudeTaskTier.complex => 'KI-Analyse, Chat, Mahlzeit-Fotos, Ernährungsauswertung, Trainingspläne, Rezepte',
  };
}

/// Einstellungen für den eigenen Claude-Key. Der Key selbst liegt nur im sicheren Speicher des Geräts und je Benutzer
/// (nie hier, nie in Sicherungen). Aktiv wirkt nur mit hinterlegtem Key; sonst bleibt der Standardweg über den Worker.
final class ClaudeSettings {
  const ClaudeSettings({
    this.enabled = false,
    this.simpleModel = ClaudeModel.haiku,
    this.complexModel = ClaudeModel.opus,
  });

  final bool enabled;
  final ClaudeModel simpleModel;
  final ClaudeModel complexModel;

  ClaudeModel model(ClaudeTaskTier tier) => switch (tier) {
    ClaudeTaskTier.simple => simpleModel,
    ClaudeTaskTier.complex => complexModel,
  };

  ClaudeModel modelFor(String task) => model(ClaudeRouting.tier(task));

  ClaudeSettings copyWith({bool? enabled, ClaudeModel? simpleModel, ClaudeModel? complexModel}) => ClaudeSettings(
    enabled: enabled ?? this.enabled,
    simpleModel: simpleModel ?? this.simpleModel,
    complexModel: complexModel ?? this.complexModel,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'simpleModel': simpleModel.rawValue,
    'complexModel': complexModel.rawValue,
  };

  /// Tolerant: unbekannte Modelle (z. B. aus einer neueren Version) fallen auf die Standards zurück.
  static ClaudeSettings fromJson(Object? json) {
    if (json is! Map) return const ClaudeSettings();
    return ClaudeSettings(
      enabled: json['enabled'] == true,
      simpleModel: enumFromRaw(ClaudeModel.values, json['simpleModel']) ?? ClaudeModel.haiku,
      complexModel: enumFromRaw(ClaudeModel.values, json['complexModel']) ?? ClaudeModel.opus,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClaudeSettings &&
      other.enabled == enabled &&
      other.simpleModel == simpleModel &&
      other.complexModel == complexModel;

  @override
  int get hashCode => Object.hash(enabled, simpleModel, complexModel);

  @override
  String toString() => 'ClaudeSettings($enabled, ${simpleModel.rawValue}, ${complexModel.rawValue})';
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
