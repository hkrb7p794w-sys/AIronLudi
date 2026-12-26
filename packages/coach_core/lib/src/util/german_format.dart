import '../calendar/calendar_day.dart';
import '../l10n/app_language.dart';
import '../l10n/l10n.dart';
import '../units/units.dart';

/// Zahlen und Daten in deutscher Schreibweise (Port von `GermanFormat`).
abstract final class GermanFormat {
  static String get _decimalMark => L10n.pick(german: ',', english: '.');
  static String get _groupMark => L10n.pick(german: '.', english: ',');

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// Dezimalzeichen der gewählten Sprache in einer Zahl mit Punkt.
  static String mark(String number) => number.replaceAll('.', _decimalMark);

  /// Eine Nachkommastelle mit Komma, ohne „,0“ bei ganzen Zahlen: 4,5 / 6.
  static String decimal(double value) {
    final rounded = (value * 10).roundToDouble() / 10;
    if (rounded == rounded.roundToDouble()) return rounded.toInt().toString();
    return rounded.toStringAsFixed(1).replaceAll('.', _decimalMark);
  }

  /// Bis zu zwei Nachkommastellen mit Komma, ohne Nullen am Ende: 52,5 / 13,75 / 55.
  static String number(double value) {
    final rounded = (value * 100).roundToDouble() / 100;
    if (rounded == rounded.roundToDouble()) return rounded.toInt().toString();
    var text = rounded.toStringAsFixed(2);
    while (text.endsWith('0')) {
      text = text.substring(0, text.length - 1);
    }
    return text.replaceAll('.', _decimalMark);
  }

  /// Ganze Zahl mit Tausenderpunkt, kaufmännisch gerundet: 2.400 / 950 / -1.250 (wie `GermanFormat.grouped` der
  /// Widgets und die Training-Seiten mit `de_DE`). Für Kalorien überall in der App (Inkonsistenz I-5).
  static String grouped(num value) {
    final number = value.round();
    final digits = number.abs().toString();
    final buffer = StringBuffer(number < 0 ? '-' : '');
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(_groupMark);
      buffer.write(digits[index]);
    }
    return buffer.toString();
  }

  /// `dd.MM.yyyy`, auf Englisch `25 Dec 2026`: Nur Zahlen ließen offen, was Tag und was Monat ist.
  static String date(CalendarDay day) => L10n.language == AppLanguage.english
      ? (L10n.isAmerican
            ? '${_months[day.month - 1]} ${day.day}, ${day.year}'
            : '${day.day} ${_months[day.month - 1]} ${day.year}')
      : '${_two(day.day)}.${_two(day.month)}.${day.year.toString().padLeft(4, '0')}';

  /// `5.11.`, auf Englisch `5 Nov`.
  static String dayMonth(CalendarDay day) => L10n.pick(
    german: '${day.day}.${day.month}.',
    english: L10n.isAmerican ? '${_months[day.month - 1]} ${day.day}' : '${day.day} ${_months[day.month - 1]}',
  );

  /// `46 %`, auf Englisch `46%`.
  static String percent(Object value) => L10n.pick(german: '$value %', english: '$value%');

  static final _groups = RegExp(r'^[1-9]\d{0,2}([.,])\d{3}(\1\d{3})*$');

  /// Liest eine eingetippte Zahl. Punkt und Komma gelten beide als Dezimalzeichen, denn je nach Tastatur fehlt eins
  /// davon. Ausnahme ist die Schreibweise mit Tausendertrennung der Sprache: deutsch „2.500“, englisch „2,500“.
  static double? parse(String text) {
    var value = text.trim();
    if (_groups.firstMatch(value)?.group(1) == _groupMark) {
      value = value.replaceAll(_groupMark, '');
    } else if (value.contains(_groupMark) && value.contains(_decimalMark)) {
      value = value.replaceAll(_groupMark, '');
    }
    return double.tryParse(value.replaceAll(',', '.'));
  }

  /// Ganze Zahlen mit Tausenderpunkt, sonst eine Nachkommastelle: 2.500 / 3,8.
  static String compact(double value) => value == value.roundToDouble() ? grouped(value) : decimal(value);

  /// Für Eingabefelder: metrisch zwei Nachkommastellen, umgerechnete Werte nur eine.
  static String plain(double value) => Units.isImperial ? decimal(value) : number(value);

  /// Uhrzeit: „9:05“, amerikanisch „9:05 AM“. [padded] setzt auf 24 Stunden eine führende Null.
  static String clock(int hour, int minute, {bool padded = false}) => L10n.isAmerican
      ? '${hour % 12 == 0 ? 12 : hour % 12}:${_two(minute)} ${hour < 12 ? 'AM' : 'PM'}'
      : '${padded ? _two(hour) : hour}:${_two(minute)}';

  /// Volle Stunde: „8 Uhr“, auf Englisch „8:00“, amerikanisch „8 AM“.
  static String hour(int hour) => L10n.isAmerican
      ? '${hour % 12 == 0 ? 12 : hour % 12} ${hour % 24 < 12 ? 'AM' : 'PM'}'
      : L10n.pick(german: '$hour Uhr', english: '$hour:00');

  /// Zeitraum im selben oder in zwei Monaten: „23.–29.11.“, „23–29 Nov“, „Nov 23–29“.
  static String range(CalendarDay from, CalendarDay to) {
    if (from.month != to.month || from.year != to.year) {
      return '${dayMonth(from)}${L10n.pick(german: '–', english: ' – ')}${dayMonth(to)}';
    }
    return L10n.isAmerican
        ? '${dayMonth(from)}–${to.day}'
        : '${from.day}${L10n.pick(german: '.', english: '')}–${dayMonth(to)}';
  }

  /// Durchschnitt: „Ø 190 W“, auf Englisch „Avg 190 W“.
  static String average(Object value) => L10n.pick(german: 'Ø $value', english: 'Avg $value');

  /// `m:ss`
  static String minutesSeconds(int seconds) => '${seconds ~/ 60}:${_two(seconds % 60)}';

  static String _two(int value) => value.toString().padLeft(2, '0');
}
