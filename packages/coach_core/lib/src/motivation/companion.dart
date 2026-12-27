import '../app/app_terms.dart';
import '../calendar/calendar_day.dart';
import '../coach/recovery_level.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import 'adherence.dart';

enum CompanionKind implements RawEnum {
  dog,
  cat,
  coach,

  /// Gezeichnete, animierte Daisy (`DaisyGeometry`).
  daisy;

  @override
  String get rawValue => name;

  String get id => rawValue;

  String get label => switch (this) {
    daisy => tr('{0} (animiert)', [AppTerms.companion]),
    dog => tr('Hund'),
    cat => tr('Katze'),
    coach => tr('Trainer:in'),
  };

  String get symbol => switch (this) {
    dog || daisy => 'dog.fill',
    cat => 'cat.fill',
    coach => 'figure.strengthtraining.functional',
  };
}

/// Optionaler Begleiter (z. B. der eigene Hund), der den Tag in freundlichen Worten kommentiert. Er sagt nichts,
/// was nicht auch die Regeln sagen: Die Stimmung folgt aus Plan, Erholung und Erledigtem. Kein Druck, keine
/// Schuldgefühle – bei schlechter Erholung lobt er das Ausruhen.
final class CompanionSettings {
  CompanionSettings({this.enabled = false, this.name = '', this.kind = CompanionKind.dog});

  bool enabled;
  String name;
  CompanionKind kind;

  /// Anzeigename; ohne Eingabe ein Standardname.
  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return switch (kind) {
      CompanionKind.dog || CompanionKind.daisy => AppTerms.companion,
      CompanionKind.cat => tr('Mimi'),
      CompanionKind.coach => tr('Coach'),
    };
  }

  bool get isActive => enabled;

  /// Hund-Sätze gelten auch für Daisy.
  CompanionKind get voice => kind == CompanionKind.daisy ? CompanionKind.dog : kind;

  Map<String, Object?> toJson() => {'enabled': enabled, 'name': name, 'kind': kind.rawValue};

  /// Tolerant: unbekannte oder fehlende Felder bekommen ihren Standard.
  static CompanionSettings fromJson(Object? json) {
    final map = json is Map ? json : const <String, Object?>{};
    final (enabled, name) = (map['enabled'], map['name']);
    return CompanionSettings(
      enabled: enabled is bool ? enabled : false,
      name: name is String ? name : '',
      kind: enumFromRaw(CompanionKind.values, map['kind']) ?? CompanionKind.dog,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CompanionSettings && other.enabled == enabled && other.name == name && other.kind == kind;

  @override
  int get hashCode => Object.hash(enabled, name, kind);
}

enum CompanionMood implements RawEnum {
  /// Heute trainiert.
  happy,

  /// Woche komplett.
  proud,

  /// Einheit steht heute an.
  excited,

  /// Ruhetag.
  resting,

  /// Erholung niedrig: lieber kuscheln und ausruhen.
  cozy,

  /// Gestern etwas verpasst – heute ist ein neuer Tag.
  hopeful;

  @override
  String get rawValue => name;

  /// Symbol für die Stimmung (neben dem Begleiter).
  String get symbol => switch (this) {
    happy => 'heart.fill',
    proud => 'star.fill',
    excited => 'sparkles',
    resting => 'moon.zzz.fill',
    cozy => 'cup.and.saucer.fill',
    hopeful => 'sun.max.fill',
  };
}

final class CompanionMessage {
  const CompanionMessage({required this.mood, required this.text});

  final CompanionMood mood;
  final String text;
}

final class CompanionContext {
  const CompanionContext({
    required this.plannedToday,
    required this.trainedToday,
    required this.recovery,
    required this.week,
    required this.missedYesterday,
  });

  final List<String> plannedToday;
  final bool trainedToday;
  final RecoveryLevel? recovery;
  final WeekAdherence week;
  final bool missedYesterday;
}

abstract final class CompanionVoice {
  static CompanionMood mood(CompanionContext context) {
    if (context.trainedToday) return context.week.isComplete ? CompanionMood.proud : CompanionMood.happy;
    if (context.recovery == RecoveryLevel.pause) return CompanionMood.cozy;
    if (context.plannedToday.isEmpty) return context.week.isComplete ? CompanionMood.proud : CompanionMood.resting;
    if (context.missedYesterday) return CompanionMood.hopeful;
    return CompanionMood.excited;
  }

  /// Fester Satz je Stimmung und Begleiter. [day] wählt zwischen Varianten, damit es nicht jeden Tag gleich klingt.
  static CompanionMessage message(
    CompanionContext context, {
    required CompanionSettings companion,
    required CalendarDay day,
  }) {
    final mood = CompanionVoice.mood(context);
    final name = companion.displayName;
    final session = context.plannedToday.isEmpty ? tr('Training') : context.plannedToday.first;
    final variants = switch ((companion.voice, mood)) {
      (CompanionKind.dog, CompanionMood.happy) => [
        tr('Wuff! Du warst heute fleißig – {0} wedelt ganz doll mit dem Schwanz.', [name]),
        tr("{0} ist stolz auf dich! Jetzt gibt's Kuscheln und was Leckeres.", [name]),
      ],
      (CompanionKind.dog, CompanionMood.proud) => [
        tr('Alles geschafft diese Woche! {0} dreht vor Freude Kreise.', [name]),
        tr('Wochenziel erreicht – {0} bringt dir zur Feier das Lieblingsspielzeug.', [name]),
      ],
      (CompanionKind.dog, CompanionMood.excited) => [
        tr('Heute steht „{0}“ an. {1} sitzt schon an der Tür und wartet auf dich!', [session, name]),
        tr('{0} stupst dich an: Heute ist „{1}“ dran. Du schaffst das!', [name, session]),
      ],
      (CompanionKind.dog, CompanionMood.resting) => [
        tr('Ruhetag! {0} liegt im Körbchen – mach es genauso und erhol dich.', [name]),
        tr('Heute ist frei. {0} findet: Spaziergang und Sofa sind auch Training für die Seele.', [name]),
      ],
      (CompanionKind.dog, CompanionMood.cozy) => [
        tr('Du wirkst heute müde. {0} kuschelt sich an dich – Ausruhen ist heute das Beste.', [name]),
        tr('{0} meint: Heute lieber langsam. Erholung macht dich stärker.', [name]),
      ],
      (CompanionKind.dog, CompanionMood.hopeful) => [
        tr("Gestern hat's nicht geklappt? Egal! {0} freut sich einfach auf heute: „{1}“.", [name, session]),
        tr('Neuer Tag, neues Glück – {0} wedelt und wartet auf „{1}“.', [name, session]),
      ],
      (CompanionKind.cat, CompanionMood.happy) => [
        tr('{0} schnurrt zufrieden: gut gemacht heute!', [name]),
      ],
      (CompanionKind.cat, CompanionMood.proud) => [
        tr('Wochenziel erreicht. {0} ist (ausnahmsweise) beeindruckt.', [name]),
      ],
      (CompanionKind.cat, CompanionMood.excited) => [
        tr('{0} streckt sich: Heute ist „{1}“ dran. Du auch?', [name, session]),
      ],
      (CompanionKind.cat, CompanionMood.resting) => [
        tr('Ruhetag. {0} zeigt dir, wie Entspannen geht.', [name]),
      ],
      (CompanionKind.cat, CompanionMood.cozy) => [
        tr('{0} rollt sich neben dir ein: Heute ist Erholung angesagt.', [name]),
      ],
      (CompanionKind.cat, CompanionMood.hopeful) => [
        tr('Gestern verpasst? {0} ist nicht nachtragend. Heute: „{1}“.', [name, session]),
      ],
      (CompanionKind.coach, CompanionMood.happy) => [tr('Stark! Einheit erledigt. Jetzt essen, trinken, erholen.')],
      (CompanionKind.coach, CompanionMood.proud) => [
        tr('Wochenziel erreicht. Genau so geht Fortschritt: Woche für Woche.'),
      ],
      (CompanionKind.coach, CompanionMood.excited) => [
        tr('Heute: „{0}“. Ruhig starten, sauber durchziehen.', [session]),
      ],
      (CompanionKind.coach, CompanionMood.resting) => [tr('Ruhetag. Erholung gehört zum Training.')],
      (CompanionKind.coach, CompanionMood.cozy) => [
        tr('Deine Erholung ist niedrig. Heute lieber locker oder frei – das zahlt sich aus.'),
      ],
      (CompanionKind.coach, CompanionMood.hopeful) => [
        tr('Gestern ist vorbei. Heute zählt: „{0}“.', [session]),
      ],
      // Nicht erreicht: `voice` bildet Daisy auf den Hund ab.
      (CompanionKind.daisy, _) => [
        tr('{0} ist bei dir.', [name]),
      ],
    };
    final index = (day.day + day.month * 31).abs() % variants.length;
    return CompanionMessage(mood: mood, text: variants[index]);
  }

  /// Kurzer Zusatz für die Erinnerung, z. B. „Daisy wartet schon“.
  static String? reminderLead(CompanionSettings companion) {
    if (!companion.isActive) return null;
    return switch (companion.kind) {
      CompanionKind.dog || CompanionKind.daisy => tr('{0} wartet schon an der Tür.', [companion.displayName]),
      CompanionKind.cat => tr('{0} schaut erwartungsvoll.', [companion.displayName]),
      CompanionKind.coach => null,
    };
  }
}
