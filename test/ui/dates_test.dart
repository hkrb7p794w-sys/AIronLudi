import 'package:aironludi/ui/dates.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  final date = DateTime(2026, 12, 25, 18, 5);
  setUpAll(() async {
    for (final language in AppLanguage.values) {
      await initializeDateFormatting(language.locale);
    }
  });
  tearDown(() => L10n.language = AppLanguage.german);

  test('Datum steht in der Sprache der App', () {
    expect(dateFormat('EEE, d. MMM y, HH:mm').format(date), 'Fr., 25. Dez. 2026, 18:05');
    expect(dateFormat('d.M.').format(date), '25.12.');
    L10n.language = AppLanguage.english;
    expect(dateFormat('EEE, d. MMM y, HH:mm').format(date), 'Fri, 25 Dec 2026, 18:05');
    expect(dateFormat('EEEE, d. MMMM').format(date), 'Friday, 25 December');
    expect(dateFormat('d.M.').format(date), '25/12');
    expect(dateFormat('EEE, d.M.').format(date), 'Fri, 25/12');
    expect(dateFormat('dd.MM.yy').format(date), '25/12/26');
    expect(pickerLocale.languageCode, 'en');
  });
}
