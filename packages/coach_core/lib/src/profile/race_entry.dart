/// Weitere Wettkämpfe neben dem Hauptwettkampf (Wunsch vom 21.12.2026): Name, Datum, Art, Priorität A/B/C und
/// Zielzeit. Sie stehen im Profil (`coach.profile`, Schlüssel `races`, Teil der Sicherung) und fließen in den
/// Ausdauerplan (bekannte Ziele), den KI-Chat, die Auswertungen der KI und den Export für Claude ein; Claude kann im
/// Block `wettkaempfe` neue vorschlagen.
library;

import '../calendar/calendar_day.dart';
import '../endurance/endurance_plan.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import '../util/text_prefix.dart';

/// Wie wichtig ein Wettkampf ist (übliche Einteilung im Ausdauersport).
enum RacePriority implements RawEnum {
  /// Saisonhöhepunkt: volle Vorbereitung mit Taper.
  a('A', 'Saisonhöhepunkt'),

  /// Wichtig: kurze Entlastung davor.
  b('B', 'Wichtig'),

  /// Trainingswettkampf: aus dem Training heraus.
  c('C', 'Trainingswettkampf');

  const RacePriority(this.short, this._label);

  final String short;
  final String _label;
  String get label => tr(_label);

  @override
  String get rawValue => name;

  /// „A“, „b“, „1“, „Hauptrennen“ … aus Antworten der KI.
  static RacePriority? lenient(Object? raw) {
    final text = '${raw ?? ''}'.trim().toLowerCase();
    if (text.isEmpty) return null;
    // „A-Rennen“, „Priorität C“, „B (wichtig)“: der einzelne Buchstabe entscheidet.
    if (RegExp(r'(?:^|[^a-zäöüß0-9])([abc])(?=$|[^a-zäöüß0-9])').firstMatch(text) case final letter?) {
      return values.byName(letter.group(1)!);
    }
    if (text == 'a' ||
        text == '1' ||
        text.contains('haupt') ||
        text.contains('hoehepunkt') ||
        text.contains('höhepunkt')) {
      return a;
    }
    if (text == 'b' || text == '2' || text.contains('wichtig')) return b;
    if (text == 'c' || text == '3' || text.contains('training') || text.contains('test')) return c;
    return null;
  }
}

/// Ein Wettkampf in der Liste.
final class RaceEntry {
  const RaceEntry({
    required this.id,
    required this.name,
    required this.day,
    required this.event,
    this.priority = RacePriority.b,
    this.targetMinutes,
    this.note = '',
  });

  final String id;
  final String name;
  final CalendarDay day;
  final EnduranceEvent event;
  final RacePriority priority;

  /// Zielzeit in Minuten (optional).
  final int? targetMinutes;
  final String note;

  /// Längste erlaubte Zielzeit (Langdistanz mit Reserve).
  static const maxTargetMinutes = 20 * 60;

  RaceEntry copyWith({
    String? name,
    CalendarDay? day,
    EnduranceEvent? event,
    RacePriority? priority,
    int? Function()? targetMinutes,
    String? note,
  }) => RaceEntry(
    id: id,
    name: name ?? this.name,
    day: day ?? this.day,
    event: event ?? this.event,
    priority: priority ?? this.priority,
    targetMinutes: targetMinutes == null ? this.targetMinutes : targetMinutes(),
    note: note ?? this.note,
  );

  /// Zielzeit „5:30 h“ bzw. „45 min“.
  static String targetText(int minutes) =>
      minutes >= 60 ? '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')} h' : tr('{0} min', [minutes]);

  /// Eine Zeile für KI und Export: „Challenge Roth (Triathlon Langdistanz, A – Saisonhöhepunkt) am 05.07.2027,
  /// Ziel 11:30 h“.
  String get summary => [
    tr('{0} ({1}, {2} – {3}) am {4}', [name, event.label, priority.short, priority.label, GermanFormat.date(day)]),
    if (targetMinutes case final minutes?) tr('Ziel {0}', [targetText(minutes)]),
    if (note.isNotEmpty) note,
  ].join(', ');

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'day': day.iso,
    'event': event.rawValue,
    'priority': priority.rawValue,
    'targetMinutes': ?targetMinutes,
    if (note.isNotEmpty) 'note': note,
  };

  static RaceEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final day = CalendarDay.tryParse('${json['day']}');
    final event = enumFromRaw(EnduranceEvent.values, json['event']);
    if (id is! String || name is! String || day == null || event == null) return null;
    final target = json['targetMinutes'];
    final note = json['note'];
    return RaceEntry(
      id: id,
      name: name,
      day: day,
      event: event,
      priority: enumFromRaw(RacePriority.values, json['priority']) ?? RacePriority.b,
      targetMinutes: target is num ? target.round() : null,
      note: note is String ? note : '',
    );
  }

  /// Gespeicherte Liste; unlesbare Einträge fallen einzeln weg.
  static List<RaceEntry> listFromJson(Object? json) => [
    if (json is List)
      for (final item in json) ?fromJson(item),
  ];

  @override
  bool operator ==(Object other) =>
      other is RaceEntry &&
      other.id == id &&
      other.name == name &&
      other.day == day &&
      other.event == event &&
      other.priority == priority &&
      other.targetMinutes == targetMinutes &&
      other.note == note;

  @override
  int get hashCode => Object.hash(id, name, day, event, priority, targetMinutes, note);
}

abstract final class Races {
  /// Höchstens so viele Wettkämpfe in der Liste.
  static const maxEntries = 30;

  /// Sortiert nach Datum.
  static List<RaceEntry> sorted(Iterable<RaceEntry> races) => [...races]..sort((a, b) => a.day.compareTo(b.day));

  /// Ab heute, der nächste zuerst.
  static List<RaceEntry> upcoming(Iterable<RaceEntry> races, {required CalendarDay today}) =>
      sorted(races.where((race) => race.day >= today));

  /// Zeilen für KI-Chat und Auswertungen: kommende Wettkämpfe (höchstens 8).
  static List<String> contextLines(Iterable<RaceEntry> races, {required CalendarDay today}) {
    final next = upcoming(races, today: today).take(8).toList();
    if (next.isEmpty) return const [];
    return [
      tr('Weitere Wettkämpfe (A/B/C = Priorität): {0}.', [next.map((race) => race.summary).join('; ')]),
    ];
  }

  /// Kennung für einen neuen Eintrag.
  static String newId(DateTime now) => 'r${now.microsecondsSinceEpoch}';

  /// Art aus Text der KI („Halbmarathon“, „70.3“, „Ironman“, „olympisch“, „Radmarathon“ …).
  static EnduranceEvent? eventFrom(String raw) {
    if (enumFromRaw(EnduranceEvent.values, raw) case final event?) return event;
    final text = raw.toLowerCase().replaceAll('ä', 'ae').replaceAll('ö', 'oe').replaceAll('ü', 'ue');
    if (text.contains('70.3') || text.contains('mittel') || text.contains('half ironman')) {
      return EnduranceEvent.triMiddle;
    }
    if (text.contains('ironman') || text.contains('langdistanz') || text.contains('140.6')) {
      return EnduranceEvent.triFull;
    }
    // Challenge-Rennen sind Triathlons, meist Mitteldistanz (Langdistanz z. B. Roth: dann „Ironman“/„Langdistanz“).
    if (text.contains('challenge') || text.contains('almere')) return EnduranceEvent.triMiddle;
    if (text.contains('sprint')) return EnduranceEvent.triSprint;
    if (text.contains('olymp') || text.contains('kurzdistanz') || text.contains('triathlon')) {
      return EnduranceEvent.triOlympic;
    }
    if (RegExp(r'\brad').hasMatch(text) ||
        text.contains('bike') ||
        text.contains('gran fondo') ||
        text.contains('zeitfahren')) {
      return EnduranceEvent.bikeEvent;
    }
    if (text.contains('schwimm') || text.contains('swim') || text.contains('freiwasser')) {
      return EnduranceEvent.swimEvent;
    }
    if (text.contains('halbmarathon') || text.contains('half marathon') || text.contains('21')) {
      return EnduranceEvent.halfMarathon;
    }
    if (text.contains('marathon')) return EnduranceEvent.marathon;
    if (RegExp(r'\b10\s*(k|km)\b').hasMatch(text) || text.contains('10 kilometer')) return EnduranceEvent.run10k;
    if (RegExp(r'\b5\s*(k|km)\b').hasMatch(text) || text.contains('5 kilometer')) return EnduranceEvent.run5k;
    return null;
  }

  /// Zielzeit aus „5:30“, „5:30 h“, „45 min“ oder Minuten als Zahl.
  static int? minutesFrom(Object? raw) {
    if (raw is num) return raw > 0 ? raw.round() : null;
    final text = '${raw ?? ''}'.trim().toLowerCase();
    if (RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(text) case final match?) {
      final first = int.parse(match.group(1)!);
      final second = int.parse(match.group(2)!);
      // „45:30 min“ sind Minuten und Sekunden, sonst Stunden und Minuten.
      if (text.contains('min') && match.group(3) == null) return first + (second >= 30 ? 1 : 0);
      return first * 60 + second;
    }
    if (RegExp(r'(\d+)\s*min').firstMatch(text) case final match?) return int.parse(match.group(1)!);
    return null;
  }

  /// Wettkämpfe aus dem Block `wettkaempfe` einer KI-Antwort. Nur kommende, mit Name, Datum und erkennbarer Art;
  /// ein Eintrag mit gleichem Namen und Datum wie ein vorhandener aktualisiert diesen.
  static List<RaceEntry> read(
    JsonValue json, {
    required List<RaceEntry> existing,
    required CalendarDay today,
    required DateTime now,
    required List<String> corrections,
  }) {
    final list = json['wettkaempfe'];
    if (list == null) return [];
    final result = <RaceEntry>[];
    var index = 0;
    for (final entry in list['liste']?.arrayValue ?? list.arrayValue ?? const <JsonValue>[]) {
      final name = textPrefix((entry['name']?.stringValue ?? entry['titel']?.stringValue ?? '').trim(), 60);
      final dayText = entry['datum']?.stringValue ?? entry['date']?.stringValue ?? entry['tag']?.stringValue ?? '';
      final day = CalendarDay.tryParse(dayText.trim()) ?? _germanDay(dayText.trim());
      final kindText = entry['art']?.stringValue ?? entry['typ']?.stringValue ?? entry['event']?.stringValue ?? '';
      final event = eventFrom(kindText) ?? eventFrom(name);
      final label = name.isEmpty ? tr('ohne Namen') : tr('„{0}“', [name]);
      if (name.isEmpty || day == null || event == null) {
        corrections.add(tr('Wettkampf {0} ignoriert: name, datum (JJJJ-MM-TT) und art nötig.', [label]));
        continue;
      }
      if (day < today) {
        corrections.add(tr('Wettkampf {0} ignoriert: Das Datum liegt in der Vergangenheit.', [label]));
        continue;
      }
      final known = existing.where((race) => race.day == day && race.name.toLowerCase() == name.toLowerCase());
      var target = minutesFrom(entry['zielzeit']?.raw ?? entry['ziel']?.raw ?? entry['target']?.raw);
      if (target != null && target > RaceEntry.maxTargetMinutes) target = null;
      final note = textPrefix((entry['notiz']?.stringValue ?? entry['note']?.stringValue ?? '').trim(), 120);
      final race = RaceEntry(
        id: known.firstOrNull?.id ?? 'r${now.microsecondsSinceEpoch + index++}',
        name: name,
        day: day,
        event: event,
        priority: RacePriority.lenient(entry['prioritaet']?.raw ?? entry['priority']?.raw) ?? RacePriority.b,
        targetMinutes: target ?? known.firstOrNull?.targetMinutes,
        note: note.isEmpty ? known.firstOrNull?.note ?? '' : note,
      );
      if (known.firstOrNull == race) continue;
      if (result.any((other) => other.day == day && other.name.toLowerCase() == name.toLowerCase())) continue;
      result.add(race);
      if (result.length == 10) break;
    }
    return result;
  }

  /// „05.07.2027“ → Tag.
  static CalendarDay? _germanDay(String text) {
    final match = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(text);
    if (match == null) return null;
    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return CalendarDay(int.parse(match.group(3)!), month, day);
  }

  /// Liste nach dem Übernehmen: gleiche Kennung ersetzt, neue kommen dazu (sortiert, höchstens [maxEntries]).
  static List<RaceEntry> merge(List<RaceEntry> existing, Iterable<RaceEntry> incoming) {
    final byId = {for (final race in existing) race.id: race};
    for (final race in incoming) {
      byId[race.id] = race;
    }
    return sorted(byId.values).take(maxEntries).toList();
  }
}
