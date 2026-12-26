import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => L10n.language = AppLanguage.german);

  test('Deutsch: Punkt trennt Tausender, beide Zeichen gehen als Dezimalzeichen', () {
    const cases = {
      '2.500': 2500.0,
      '1.234.567': 1234567.0,
      '1.234,5': 1234.5,
      '82,5': 82.5,
      '82.5': 82.5,
      '0.125': 0.125,
      '1,125': 1.125,
      ' 70 ': 70.0,
      '': null,
      'abc': null,
      '-3,5': -3.5,
    };
    cases.forEach((text, value) => expect(GermanFormat.parse(text), value, reason: text));
  });

  test('Englisch: Komma trennt Tausender', () {
    L10n.language = AppLanguage.english;
    const cases = {'2,500': 2500.0, '1,234.5': 1234.5, '82.5': 82.5, '82,5': 82.5, '1.125': 1.125};
    cases.forEach((text, value) => expect(GermanFormat.parse(text), value, reason: text));
  });
}
