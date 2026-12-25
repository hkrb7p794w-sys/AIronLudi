import 'package:coach_core/coach_core.dart' show AppLanguage, L10n;
import 'package:flutter/widgets.dart' show Locale;
import 'package:intl/intl.dart';

/// Datum und Uhrzeit in der Sprache der App. [german] ist das deutsche Muster; auf Englisch entfallen die Punkte:
/// „Fr., 25. Dez.“ wird „Fri, 25 Dec“, „25.12.“ wird „25/12“.
DateFormat dateFormat(String german) => switch (L10n.language) {
  AppLanguage.german => DateFormat(german, AppLanguage.german.locale),
  AppLanguage.english => DateFormat(englishDatePattern(german), AppLanguage.english.locale),
};

String englishDatePattern(String german) => german
    .replaceAllMapped(RegExp(r'\b(dd?)\.(MM?)\.(y*)(?!M)'), (match) {
      final year = match[3]!;
      return '${match[1]}/${match[2]}${year.isEmpty ? '' : '/$year'}';
    })
    .replaceAll('d. MMM', 'd MMM');

/// Sprache für die Datums- und Zeitwähler des Systems.
Locale get pickerLocale {
  final [code, country] = L10n.language.locale.split('_');
  return Locale(code, country);
}
