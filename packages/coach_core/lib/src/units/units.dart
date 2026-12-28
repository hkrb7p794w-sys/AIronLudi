import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../util/german_format.dart';

/// Maßeinheiten der Anzeige. Gespeichert, gerechnet und exportiert wird immer metrisch.
enum UnitSystem {
  metric('metric', 'Kilometer und Kilogramm'),
  imperial('imperial', 'Meilen und Pfund');

  const UnitSystem(this.code, this.title);

  final String code;

  /// Deutscher Text; angezeigt wird `tr(title)`.
  final String title;

  static const storageKey = 'coach.units';

  /// Länder, die im Alltag in Meilen und Pfund rechnen.
  static const _imperialCountries = {'US', 'LR', 'MM'};

  static UnitSystem? fromStored(String? stored) => values.where((value) => value.code == stored).firstOrNull;

  /// Gespeicherte Wahl, sonst das Land des Geräts.
  static UnitSystem resolve({String? stored, String? country}) =>
      fromStored(stored) ?? (_imperialCountries.contains(country?.toUpperCase()) ? imperial : metric);
}

/// Rechnet metrische Werte für die Anzeige um. `tr` schickt jeden fertigen Text durch [text]; Zahlen, die ohne `tr`
/// entstehen, gehen selbst hindurch. In `L10n.inGerman` (Exporte, Anfragen an die KI) bleibt alles metrisch.
abstract final class Units {
  static UnitSystem system = UnitSystem.metric;
  static bool get isImperial => system == UnitSystem.imperial && !L10n.isPinned;

  static const poundsPerKilogram = 2.2046226218;
  static const metersPerMile = 1609.344;
  static const feetPerMeter = 3.280839895;
  static const millilitersPerFluidOunce = 29.5735295625;
  static const _milesPerKilometer = 1000 / metersPerMile;
  static const _inchesPerCentimeter = 1 / 2.54;

  static String get weightUnit => isImperial ? 'lb' : 'kg';
  static String get distanceUnit => isImperial ? 'mi' : 'km';
  static String get speedUnit => isImperial ? 'mph' : 'km/h';
  static String get paceUnit => isImperial ? '/mi' : '/km';
  static String get heightUnit => isImperial ? 'in' : 'cm';
  static String get fluidUnit => isImperial ? 'fl oz' : 'ml';

  /// Länge einer Einheit für Runden, Abschnitte und Pace: ein Kilometer oder eine Meile.
  static double get splitMeters => isImperial ? metersPerMile : 1000;

  static double fromKilograms(double value) => isImperial ? value * poundsPerKilogram : value;
  static double toKilograms(double value) => isImperial ? value / poundsPerKilogram : value;
  static double fromKilometers(double value) => isImperial ? value * _milesPerKilometer : value;
  static double toKilometers(double value) => isImperial ? value / _milesPerKilometer : value;
  static double fromCentimeters(double value) => isImperial ? value * _inchesPerCentimeter : value;
  static double toCentimeters(double value) => isImperial ? value / _inchesPerCentimeter : value;
  static double fromMilliliters(double value) => isImperial ? value / millilitersPerFluidOunce : value;
  static double toMilliliters(double value) => isImperial ? value * millilitersPerFluidOunce : value;

  static String fluid(double milliliters) => '${fromMilliliters(milliliters).round()} $fluidUnit';

  /// Schritt beim Steigern: Scheiben und Hanteln gibt es in Pfund in anderen Stufen (2,5 kg → 5 lb, 1 kg → 2,5 lb).
  static double weightStep(double kilograms) => switch (kilograms) {
    _ when !isImperial => kilograms,
    <= 1 => toKilograms(2.5),
    <= 2.5 => toKilograms(5),
    _ => toKilograms((kilograms * poundsPerKilogram / 5).round() * 5),
  };

  /// Sekunden je Kilometer bzw. je Meile.
  static double fromPace(num secondsPerKilometer) =>
      isImperial ? secondsPerKilometer / _milesPerKilometer : secondsPerKilometer.toDouble();
  static double toPace(num seconds) => isImperial ? seconds * _milesPerKilometer : seconds.toDouble();

  /// „72,6 kg“ bzw. „160 lb“, ohne den Umweg über den gerundeten kg-Wert.
  static String weight(double kilograms, {bool signed = false}) {
    final text = GermanFormat.decimal(fromKilograms(kilograms));
    return '${signed && kilograms > 0 ? '+' : ''}$text $weightUnit';
  }

  /// Kurze Strecke unterwegs: „300 m“ bzw. „1000 ft“, gerundet auf eine Zahl, die man sich merken kann.
  static String shortDistance(double meters) => isImperial ? '${_feet(meters)} ft' : '${meters.round()} m';

  static int _feet(double meters) {
    final feet = meters * feetPerMeter;
    final step = feet < 100 ? 10 : 50;
    return (feet / step).round() * step;
  }

  /// „850 m“, „10,2 km“, „124 km“ bzw. „700 ft“, „6.3 mi“; in Fuß unter 0,2 Meilen.
  static String distance(double meters) {
    if (isImperial) {
      if (meters < metersPerMile / 5) return shortDistance(meters);
      return '${_long(meters / metersPerMile)} mi';
    }
    return meters < 1000 ? '${meters.round()} m' : '${_long(meters / 1000)} km';
  }

  static String _long(double value) => value >= 100 ? '${value.round()}' : GermanFormat.mark(value.toStringAsFixed(1));

  /// Höhe: „420 m“ bzw. „1,378 ft“.
  static String elevation(num meters) => '${GermanFormat.grouped(number(meters.toDouble(), 'm'))} ${unit('m')}';

  /// Entfernung zum Vorlesen, unter [near] Metern in runden Metern oder Fuß; [dative] für „in 300 Metern“.
  static String spokenDistance(double meters, {int step = 50, double near = 995, bool dative = false}) {
    if (isImperial) {
      if (meters < metersPerMile / 5) return tr('{0} Fuß', [math.max(10, _feet(meters))]);
      final text = GermanFormat.decimal(meters / metersPerMile);
      return text == '1' ? tr('1 Meile') : tr('{0} Meilen', [text]);
    }
    if (meters < near) {
      final rounded = math.max(dative ? 10 : 0, (meters / step).round() * step);
      return dative ? tr('{0} Metern', [rounded]) : tr('{0} Meter', [rounded]);
    }
    final text = GermanFormat.decimal(meters / 1000);
    if (text == '1') return tr('1 Kilometer');
    return dative ? tr('{0} Kilometern', [text]) : tr('{0} Kilometer', [text]);
  }

  /// Bewegtes Gewicht: „3,7 t“ bzw. „8,201 lb“ – Tonnen sagt in den USA im Gym niemand.
  static String volume(double kilograms) => isImperial
      ? '${GermanFormat.grouped(fromKilograms(kilograms))} lb'
      : '${GermanFormat.decimal(kilograms / 1000)} t';

  /// Wert und Einheit, die getrennt angezeigt werden („10,2“ und „km“).
  static ({String value, String unit}) pair(String value, String unit) {
    final from = _units[unit];
    if (!isImperial || from == null) return (value: value, unit: unit);
    final joined = _paceUnit == unit ? text('$value $unit') : _convert(value, from);
    return (value: joined.replaceAll(' ${from.unit}', ''), unit: from.unit);
  }

  static ({String value, String? unit}) pairOf(String value, String? unit) =>
      unit == null ? (value: value, unit: null) : pair(value, unit);

  /// Umgerechnete Zahl zu einer metrischen Einheit, für Diagramme.
  static double number(double value, String unit) {
    final from = _units[unit];
    if (!isImperial || from == null) return value;
    return from.unit == '°F' ? value * 1.8 + 32 : value * from.factor;
  }

  static String unit(String unit) => isImperial ? _units[unit]?.unit ?? unit : unit;

  static const _paceUnit = '/km';
  static const _units = <String, _Unit>{
    'km/h': _Unit('mph', _milesPerKilometer),
    '/km': _Unit('/mi', 1 / _milesPerKilometer),
    'min/km': _Unit('min/mi', 1 / _milesPerKilometer),
    'km': _Unit('mi', _milesPerKilometer),
    'kg': _Unit('lb', poundsPerKilogram),
    'cm': _Unit('in', _inchesPerCentimeter),
    'hm': _Unit('ft', feetPerMeter, whole: true),
    'm': _Unit('ft', feetPerMeter, whole: true),
    '°C': _Unit('°F', 1.8, whole: true),
  };

  static const _seconds = _Unit('s', 1 / _milesPerKilometer, whole: true);

  static const _number = r'\d[\d.,]*(?<![.,])';
  static const _clock = r'\d{1,2}:\d\d';
  static const _join = r'(?:\s?(?:–|/|→|≈)\s?[+−-]?|\s(?:to|of|bis|von|auf)\s)';

  static final _paces = RegExp('($_clock(?:$_join$_clock)*)(\\s?(?:min)?\\s?)/km\\b');
  static final _clocks = RegExp(_clock);

  /// Zahl oder Zahlenreihe vor einer Einheit. „5 × 1 km“ bleibt: Intervalle läuft man überall in Metern.
  static final _values = RegExp(
    '(?<![\\d.,:])([−-]?$_number(?:$_join$_number)*)([\\s\u00a0]?)(km/h|km|kg|cm|hm|°C)(?![\\w/])',
  );
  static final _climbs = RegExp(
    '(?<![\\d.,:])($_number)( ?)m(?= (?:ascent|descent|climb|climbed|of climb|of steps|to the top|bergauf|Anstieg))',
  );
  static final _numbers = RegExp('(?:(?<=^)[−-])?$_number');
  static final _labels = RegExp(r'\((km/h|km|kg|cm)\)|(m:ss|min|Pace)( ?)/km\b');
  static final _marks = RegExp('\\bkm ($_number(?:$_join$_number)*)');
  static final _paceSteps = RegExp('($_number(?:$_join$_number)*)( ?s)/km\\b');
  static final _energy = RegExp('($_number) kcal (je|per) kg\\b');
  static final _interval = RegExp(r'[×x]\s?$');

  /// Ersetzt metrische Angaben in einem fertigen Text; Umgerechnetes bleibt beim zweiten Mal, wie es ist.
  static String text(String text) {
    if (!isImperial) return text;
    return text
        .replaceAllMapped(_paces, (match) {
          final paces = match[1]!.replaceAllMapped(_clocks, (clock) {
            final [minutes, seconds] = clock[0]!.split(':');
            return GermanFormat.minutesSeconds(fromPace(int.parse(minutes) * 60 + int.parse(seconds)).round());
          });
          return '$paces${match[2]}/mi';
        })
        .replaceAllMapped(_values, (match) {
          if (match[3] == 'km' && _interval.hasMatch(text.substring(0, match.start))) return match[0]!;
          final to = _units[match[3]!]!;
          return '${_convert(match[1]!, to)}${match[2]}${to.unit}';
        })
        .replaceAllMapped(_energy, (match) {
          final perPound = toKilograms(_parse(match[1]!).$1);
          return '${GermanFormat.grouped((perPound / 100).round() * 100)} kcal ${match[2]} lb';
        })
        .replaceAllMapped(_marks, (match) => 'mi ${_convert(match[1]!, _units['km']!)}')
        .replaceAllMapped(_paceSteps, (match) => '${_convert(match[1]!, _seconds)}${match[2]}/mi')
        .replaceAllMapped(_climbs, (match) => '${_convert(match[1]!, _units['m']!)}${match[2]}ft')
        .replaceAllMapped(
          _labels,
          (match) => match[1] == null ? '${match[2]}${match[3]}/mi' : '(${_units[match[1]!]!.unit})',
        );
  }

  static String _convert(String values, _Unit to) => values.replaceAllMapped(_numbers, (match) {
    final written = match[0]!;
    final negative = written.startsWith(RegExp('[−-]'));
    final digits = negative ? written.substring(1) : written;
    final (value, decimals) = _parse(digits);
    final signed = negative ? -value : value;
    final result = to.unit == '°F' ? signed * 1.8 + 32 : signed * to.factor;
    final sign = result < 0 && to.unit != '°F' && negative ? written[0] : (result < 0 ? '−' : '');
    final size = result.abs();
    if (to.whole || size >= 1000) return '$sign${GermanFormat.grouped(size)}';
    // Zwei Stellen bleiben nur bei Strecken („5,24 km“), sonst stünde aus gerundeten Werten eine falsche Genauigkeit da.
    if (decimals >= 2 && to.unit == 'mi') return '$sign${GermanFormat.mark(size.toStringAsFixed(2))}';
    return '$sign${GermanFormat.decimal(size)}';
  });

  /// Liest eine angezeigte Zahl in der Schreibweise der Sprache: 1.234,5 / 1,234.5.
  static (double, int) _parse(String text) {
    final english = L10n.isEnglish;
    final plain = text.replaceAll(english ? ',' : '.', '').replaceAll(english ? '.' : ',', '.');
    final mark = plain.indexOf('.');
    return (double.tryParse(plain) ?? 0, mark < 0 ? 0 : plain.length - mark - 1);
  }
}

final class _Unit {
  const _Unit(this.unit, this.factor, {this.whole = false});

  final String unit;
  final double factor;
  final bool whole;
}
