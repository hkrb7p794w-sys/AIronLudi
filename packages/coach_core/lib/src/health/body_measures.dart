/// Körpermaße mit dem Maßband, gespeichert in Zentimetern. Sie zeigen Veränderungen, die die Waage allein nicht zeigt.
library;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';

enum BodyMeasure implements RawEnum {
  waist('waist', 'Taille', 'Auf Höhe des Bauchnabels, nach dem Ausatmen.'),
  hips('hips', 'Hüfte', 'An der breitesten Stelle des Gesäßes.'),
  chest('chest', 'Brust', 'Auf Höhe der Brustwarzen, Arme hängen locker.'),
  shoulders('shoulders', 'Schultern', 'An der breitesten Stelle, Arme hängen locker.'),
  upperArm('upperArm', 'Oberarm', 'An der dicksten Stelle, immer derselbe Arm.'),
  thigh('thigh', 'Oberschenkel', 'An der dicksten Stelle, immer dasselbe Bein.'),
  calf('calf', 'Wade', 'An der dicksten Stelle, im Stehen.'),
  neck('neck', 'Hals', 'Knapp unter dem Kehlkopf.');

  const BodyMeasure(this.rawValue, this._label, this._hint);

  @override
  final String rawValue;
  final String _label;
  final String _hint;
  String get label => tr(_label);

  /// Wo gemessen wird, damit die Werte vergleichbar bleiben.
  String get hint => tr(_hint);

  static BodyMeasure? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

typedef BodyMeasureEntry = ({CalendarDay day, double centimeters});

final class BodyMeasureLog {
  const BodyMeasureLog([this._values = const {}]);

  static const minCentimeters = 10.0;
  static const maxCentimeters = 250.0;

  final Map<BodyMeasure, Map<CalendarDay, double>> _values;

  static bool isValid(double centimeters) => centimeters >= minCentimeters && centimeters <= maxCentimeters;

  bool get isEmpty => _values.values.every((days) => days.isEmpty);

  /// Werte eines Maßes, ältester zuerst.
  List<BodyMeasureEntry> entries(BodyMeasure measure) => [
    for (final MapEntry(:key, :value) in (_values[measure] ?? const <CalendarDay, double>{}).entries)
      (day: key, centimeters: value),
  ]..sort((a, b) => a.day.compareTo(b.day));

  BodyMeasureEntry? latest(BodyMeasure measure) => entries(measure).lastOrNull;

  /// Veränderung seit dem ersten Wert; `null` mit weniger als zwei Werten.
  double? change(BodyMeasure measure) => switch (entries(measure)) {
    [final first, ..., final last] => last.centimeters - first.centimeters,
    _ => null,
  };

  /// `null` löscht den Wert des Tages.
  BodyMeasureLog saving(BodyMeasure measure, CalendarDay day, double? centimeters) {
    final days = {...?_values[measure]}..remove(day);
    if (centimeters != null && isValid(centimeters)) days[day] = centimeters;
    return BodyMeasureLog({..._values, measure: days});
  }

  Map<String, Object?> toJson() => {
    for (final MapEntry(key: measure, value: days) in _values.entries)
      if (days.isNotEmpty) measure.rawValue: {for (final MapEntry(:key, :value) in days.entries) key.iso: value},
  };

  static BodyMeasureLog? fromJson(Object? json) {
    if (json is! Map) return null;
    return BodyMeasureLog({
      for (final MapEntry(:key, :value) in json.entries)
        if ((BodyMeasure.fromRaw(key), value) case (final measure?, final Map<Object?, Object?> days))
          measure: {
            for (final MapEntry(:key, :value) in days.entries)
              if ((CalendarDay.tryParse('$key'), value) case (final day?, final num number)
                  when isValid(number.toDouble()))
                day: number.toDouble(),
          },
    });
  }
}
