import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('Vorschlag für den Benutzernamen aus dem Namen', () {
    expect(AccountRules.usernameSuggestion('Lena Müller'), 'lena.mueller');
    expect(AccountRules.usernameSuggestion('  Jörg   Groß-Klein '), 'joerg.grossklein');
    expect(AccountRules.usernameSuggestion('Maximiliane Oberhuber-Schmidt'), 'maximiliane.oberhube');
    expect(AccountRules.usernameSuggestion('Abcdefghijklmnopqrs Tuv'), 'abcdefghijklmnopqrs');
  });

  test('kein Vorschlag, wenn er nicht gültig wäre', () {
    for (final name in ['', 'Al', '李雷', 'Admin', '😀']) {
      expect(AccountRules.usernameSuggestion(name), '', reason: name);
    }
  });
}
