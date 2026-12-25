import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => L10n.language = AppLanguage.german);

  test('Ein eigenes Isolate übernimmt die Sprache der App', () async {
    L10n.language = AppLanguage.english;
    expect(await L10n.isolate(() => tr('Koordinaten')), 'Coordinates');
    L10n.language = AppLanguage.german;
    expect(await L10n.isolate(() => tr('Koordinaten')), 'Koordinaten');
  });
}
