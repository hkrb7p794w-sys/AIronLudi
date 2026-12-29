/// Schuhe, Räder und Radteile mit gefahrenen Kilometern (Funktionswunsch vom 22.12.2026).
library;

import '../calendar/calendar_day.dart';
import '../garmin/garmin_activity.dart';
import '../l10n/l10n.dart';
import '../nutrition/meal.dart' show newUuid;
import '../util/enum_codec.dart';

/// Art des Materials. [limit]: Vorschlag, nach wie vielen Kilometern ein Wechsel ansteht (je Teil änderbar).
enum GearKind implements RawEnum {
  shoes('Laufschuhe', 700),
  bike('Rad', null),
  chain('Kette', 3000),
  cassette('Kassette', 9000),
  tires('Reifen', 4000, indoor: false),
  brakePads('Bremsbeläge', 3000, indoor: false),
  other('Anderes Teil', null);

  const GearKind(this._label, this.limit, {this.indoor = true});

  final String _label;
  String get label => tr(_label);
  final int? limit;

  /// Nutzt sich auch auf dem Trainer ab.
  final bool indoor;

  @override
  String get rawValue => name;

  /// Gehört zu einem Rad.
  bool get isPart => this != shoes && this != bike;

  ActivitySport get sport => this == shoes ? ActivitySport.run : ActivitySport.bike;
}

enum GearStatus { fine, soon, due }

final class GearItem {
  const GearItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.start,
    this.end,
    this.startKilometers = 0,
    this.limitKilometers,
    this.bikeID,
    this.isDefault = false,
    this.indoor = true,
  });

  final String id;
  final GearKind kind;
  final String name;

  /// Im Einsatz seit bzw. bis (abgelegt oder gewechselt); beide Tage zählen mit.
  final CalendarDay start;
  final CalendarDay? end;

  /// Schon vor dem Anlegen gefahren.
  final double startKilometers;
  final double? limitKilometers;

  /// Teile: Rad, an dem sie montiert sind.
  final String? bikeID;

  /// Schuhe und Räder: gilt für alle Aktivitäten ohne eigene Zuordnung.
  final bool isDefault;

  /// Fahrten auf dem Trainer (bzw. Läufe auf dem Laufband) zählen mit.
  final bool indoor;

  bool get isActive => end == null;

  bool usedOn(CalendarDay day) => day >= start && (end == null || day <= end!);

  GearItem copyWith({
    String? name,
    CalendarDay? start,
    CalendarDay? Function()? end,
    double? startKilometers,
    double? Function()? limitKilometers,
    bool? isDefault,
    bool? indoor,
  }) => GearItem(
    id: id,
    kind: kind,
    name: name ?? this.name,
    start: start ?? this.start,
    end: end == null ? this.end : end(),
    startKilometers: startKilometers ?? this.startKilometers,
    limitKilometers: limitKilometers == null ? this.limitKilometers : limitKilometers(),
    bikeID: bikeID,
    isDefault: isDefault ?? this.isDefault,
    indoor: indoor ?? this.indoor,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.rawValue,
    'name': name,
    'start': start.iso,
    'end': ?end?.iso,
    'startKilometers': startKilometers,
    'limitKilometers': ?limitKilometers,
    'bikeID': ?bikeID,
    'isDefault': isDefault,
    'indoor': indoor,
  };

  static GearItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = enumFromRaw(GearKind.values, json['kind']);
    final start = json['start'] is String ? CalendarDay.tryParse(json['start'] as String) : null;
    if (json['id'] is! String || json['name'] is! String || kind == null || start == null) return null;
    return GearItem(
      id: json['id'] as String,
      kind: kind,
      name: json['name'] as String,
      start: start,
      end: json['end'] is String ? CalendarDay.tryParse(json['end'] as String) : null,
      startKilometers: (json['startKilometers'] as num?)?.toDouble() ?? 0,
      limitKilometers: (json['limitKilometers'] as num?)?.toDouble(),
      bikeID: json['bikeID'] as String?,
      isDefault: json['isDefault'] == true,
      indoor: json['indoor'] != false,
    );
  }
}

/// Alles Material eines Benutzers und die Zuordnung einzelner Aktivitäten.
final class GearLibrary {
  const GearLibrary({this.items = const [], this.assignments = const {}});

  final List<GearItem> items;

  /// Aktivitäts-ID → Kennung des Schuhs bzw. Rads; [none] = ohne Material.
  final Map<String, String> assignments;

  static const none = '';

  /// Ab diesem Anteil der Grenze kommt der Hinweis „bald wechseln“.
  static const soonShare = 0.9;

  static bool isIndoor(GarminActivity activity) {
    final key = activity.typeKey?.toLowerCase() ?? '';
    return key.contains('indoor') || key.contains('virtual') || key.contains('treadmill');
  }

  GearItem? item(String? id) => items.where((item) => item.id == id).firstOrNull;

  /// Schuh bzw. Rad einer Aktivität: eigene Zuordnung, sonst das Standard-Material ihrer Sportart.
  GearItem? gearOf(GarminActivity activity) {
    final day = activity.day;
    if (day == null) return null;
    if (assignments['${activity.id}'] case final id?) return item(id);
    final indoor = isIndoor(activity);
    return items
        .where(
          (item) =>
              item.isDefault &&
              !item.kind.isPart &&
              item.kind.sport == activity.sport &&
              item.usedOn(day) &&
              (item.indoor || !indoor),
        )
        .firstOrNull;
  }

  /// Kilometer je Kennung, einschließlich der schon vorher gefahrenen.
  Map<String, double> kilometers(Iterable<GarminActivity> activities) {
    final result = {for (final item in items) item.id: item.startKilometers};
    for (final activity in activities) {
      final meters = activity.distanceMeters ?? 0;
      if (!activity.counts || meters <= 0) continue;
      final gear = gearOf(activity);
      if (gear == null) continue;
      final kilometers = meters / 1000;
      result[gear.id] = result[gear.id]! + kilometers;
      if (gear.kind != GearKind.bike) continue;
      final indoor = isIndoor(activity);
      for (final part in items) {
        if (part.bikeID != gear.id || !part.usedOn(activity.day!) || (indoor && !part.indoor)) continue;
        result[part.id] = result[part.id]! + kilometers;
      }
    }
    return result;
  }

  bool inUse(GearItem part) => part.isActive && (item(part.bikeID)?.isActive ?? true);

  GearStatus statusOf(GearItem part, double kilometers) => inUse(part) ? status(part, kilometers) : GearStatus.fine;

  static GearStatus status(GearItem item, double kilometers) {
    final limit = item.limitKilometers;
    if (limit == null || limit <= 0 || !item.isActive) return GearStatus.fine;
    if (kilometers >= limit) return GearStatus.due;
    return kilometers >= limit * soonShare ? GearStatus.soon : GearStatus.fine;
  }

  /// Anlegen oder ändern. Je Art gibt es höchstens ein Standard-Material im Einsatz.
  GearLibrary saving(GearItem changed) {
    final exists = items.any((item) => item.id == changed.id);
    GearItem adjusted(GearItem item) =>
        changed.isDefault && changed.isActive && item.kind == changed.kind && item.isActive
        ? item.copyWith(isDefault: false)
        : item;
    return GearLibrary(
      items: [for (final item in items) item.id == changed.id ? changed : adjusted(item), if (!exists) changed],
      assignments: assignments,
    );
  }

  /// Gegen ein neues desselben Typs tauschen: das alte endet am Vortag, das neue beginnt [day] mit 0 km. Radteile am
  /// getauschten Rad bleiben am alten.
  GearLibrary replacing(String id, {required CalendarDay day}) {
    final old = item(id);
    if (old == null || !old.isActive) return this;
    final last = day.adding(-1);
    final fresh = GearItem(
      id: newUuid(),
      kind: old.kind,
      name: old.name,
      start: day,
      limitKilometers: old.limitKilometers,
      bikeID: old.bikeID,
      isDefault: old.isDefault,
      indoor: old.indoor,
    );
    return GearLibrary(
      items: [
        for (final item in items)
          if (item.id == id) item.copyWith(end: () => last < item.start ? item.start : last) else item,
        fresh,
      ],
      assignments: assignments,
    );
  }

  /// Löschen samt Teilen und Zuordnungen.
  GearLibrary deleting(String id) => GearLibrary(
    items: [
      for (final item in items)
        if (item.id != id && item.bikeID != id) item,
    ],
    assignments: {
      for (final MapEntry(:key, :value) in assignments.entries)
        if (value != id) key: value,
    },
  );

  /// Zuordnung einer Aktivität; `null` = wieder automatisch, [none] = ohne Material.
  GearLibrary assigning(int activityID, String? gearID) => GearLibrary(
    items: items,
    assignments: {
      for (final MapEntry(:key, :value) in assignments.entries)
        if (key != '$activityID') key: value,
      '$activityID': ?gearID,
    },
  );

  Map<String, Object?> toJson() => {
    'items': [for (final item in items) item.toJson()],
    'assignments': assignments,
  };

  static GearLibrary? fromJson(Object? json) {
    if (json is! Map) return null;
    return GearLibrary(
      items: [
        if (json['items'] case final List<Object?> list)
          for (final item in list) ?GearItem.fromJson(item),
      ],
      assignments: {
        if (json['assignments'] case final Map<Object?, Object?> map)
          for (final MapEntry(:key, :value) in map.entries)
            if (value is String) '$key': value,
      },
    );
  }
}
