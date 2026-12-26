import 'package:coach_core/coach_core.dart' show AppLanguage, L10n;
import 'package:flutter/widgets.dart' show Locale;
import 'package:intl/intl.dart';

/// Datum und Uhrzeit in der Sprache der App. [german] ist das deutsche Muster; auf Englisch entfallen die Punkte:
/// „Fr., 25. Dez.“ wird „Fri, 25 Dec“, „25.12.“ wird „25/12“.
DateFormat dateFormat(String german) => switch (L10n.language) {
  AppLanguage.german => DateFormat(german, AppLanguage.german.locale),
  AppLanguage.english => DateFormat(
    L10n.isAmerican ? americanDatePattern(german) : englishDatePattern(german),
    L10n.locale,
  ),
};

String englishDatePattern(String german) => german
    .replaceAllMapped(RegExp(r'\b(dd?)\.(MM?)\.(y*)(?!M)'), (match) {
      final year = match[3]!;
      return '${match[1]}/${match[2]}${year.isEmpty ? '' : '/$year'}';
    })
    .replaceAll('d. MMM', 'd MMM');

/// Monat vor dem Tag und zwölf Stunden: „Fri, Dec 25“, „12/25“, „6:30 PM“.
String americanDatePattern(String german) =>
    englishDatePattern(german)
        .replaceAllMapped(RegExp(r'\bd (MMMM?)( y)?'), (match) => '${match[1]} d${match[2] == null ? '' : ', y'}')
        .replaceAllMapped(RegExp(r'\b(dd?)/(MM?)\b'), (match) => '${match[2]}/${match[1]}')
        .replaceAllMapped(RegExp(r'HH?:mm(:ss)?'), (match) => 'h:mm${match[1] ?? ''} a');

/// Sprache für die Datums- und Zeitwähler des Systems.
Locale get pickerLocale {
  final [code, country] = L10n.locale.split('_');
  return Locale(code, country);
}
