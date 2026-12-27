/// Supplemente zum Abhaken: was die Person nimmt und an welchen Tagen sie es genommen hat. Die App empfiehlt keine
/// Präparate und keine Mengen.
library;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../profile/plan_adjustments.dart';

final class Supplement {
  const Supplement({required this.id, required this._name, this.dose = ''});

  final String id;
  final String _name;
  String get name => tr(_name);

  /// Eigene Angabe, z. B. „5 g“ oder „1 Kapsel“.
  final String dose;

  /// Namen zum schnellen Hinzufügen; eigene kommen dazu.
  static const suggestions = [
    Supplement(id: 'creatine', name: 'Kreatin'),
    Supplement(id: 'vitaminD', name: 'Vitamin D'),
    Supplement(id: 'omega3', name: 'Omega-3'),
    Supplement(id: 'magnesium', name: 'Magnesium'),
    Supplement(id: 'iron', name: 'Eisen'),
    Supplement(id: 'vitaminB12', name: 'Vitamin B12'),
  ];

  Supplement withDose(String dose) => Supplement(id: id, name: _name, dose: dose);

  @override
  bool operator ==(Object other) => other is Supplement && other.id == id && other._name == _name && other.dose == dose;

  @override
  int get hashCode => Object.hash(id, _name, dose);
}

final class SupplementLog {
  const SupplementLog({this.items = const [], this.taken = const {}});

  /// Ältere Tage fallen beim nächsten Abhaken weg.
  static const keptDays = 400;

  final List<Supplement> items;

  /// Tag → Kennungen der genommenen Supplemente.
  final Map<CalendarDay, Set<String>> taken;

  bool isTaken(String id, CalendarDay day) => taken[day]?.contains(id) ?? false;

  List<Supplement> open(CalendarDay day) => [
    for (final item in items)
      if (!isTaken(item.id, day)) item,
  ];

  /// Tage der letzten [days] Tage bis [until], an denen es genommen wurde.
  int count(String id, {required CalendarDay until, int days = 7}) =>
      Iterable<int>.generate(days).where((back) => isTaken(id, until.adding(-back))).length;

  SupplementLog marking(String id, CalendarDay day, {required bool taken}) {
    final ids = {...?this.taken[day]};
    taken ? ids.add(id) : ids.remove(id);
    final oldest = day.adding(-keptDays);
    return SupplementLog(
      items: items,
      taken: {
        for (final MapEntry(:key, :value) in this.taken.entries)
          if (key != day && key >= oldest) key: value,
        if (ids.isNotEmpty) day: ids,
      },
    );
  }

  /// Neu hinzufügen oder die Angabe eines vorhandenen ändern; die Reihenfolge bleibt.
  SupplementLog saving(Supplement item) => SupplementLog(
    items: [
      for (final other in items) other.id == item.id ? item : other,
      if (!items.any((other) => other.id == item.id)) item,
    ],
    taken: taken,
  );

  SupplementLog removing(String id) => SupplementLog(
    items: [
      for (final item in items)
        if (item.id != id) item,
    ],
    taken: taken,
  );

  Map<String, Object?> toJson() => {
    'items': [
      for (final item in items) {'id': item.id, 'name': item._name, 'dose': item.dose},
    ],
    'taken': {for (final MapEntry(:key, :value) in taken.entries) key.iso: value.toList()},
  };

  static SupplementLog? fromJson(Object? json) {
    if (json is! Map) return null;
    final items = json['items'];
    final taken = json['taken'];
    return SupplementLog(
      items: [
        if (items is List)
          for (final item in items)
            if (item case {'id': final String id, 'name': final String name})
              Supplement(id: id, name: name, dose: item['dose'] is String ? item['dose'] as String : ''),
      ],
      taken: {
        if (taken is Map)
          for (final MapEntry(:key, :value) in taken.entries)
            if ((CalendarDay.tryParse('$key'), value) case (final day?, final List<Object?> ids))
              day: {for (final id in ids) '$id'},
      },
    );
  }
}

/// Tägliche Erinnerung an offene Supplemente.
abstract final class SupplementReminder {
  static List<ScheduledNote> notes(
    SupplementLog log, {
    required CalendarDay today,
    required int minutesNow,
    required int hour,
    required int minute,
    int days = 7,
  }) => [
    for (var offset = 0; offset < days; offset++)
      if (!(offset == 0 && minutesNow >= hour * 60 + minute))
        if (log.open(today.adding(offset)) case final open when open.isNotEmpty)
          ScheduledNote(
            kind: ScheduledNoteKind.supplements,
            day: today.adding(offset),
            hour: hour,
            minute: minute,
            title: tr('Supplemente'),
            body: open.map((item) => item.name).join(', '),
          ),
  ];
}
