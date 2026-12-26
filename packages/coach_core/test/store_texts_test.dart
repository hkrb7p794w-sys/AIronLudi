import 'package:coach_core/coach_core.dart';
import 'package:coach_core/src/l10n/store_texts.dart';
import 'package:test/test.dart';

/// Begriffe aus dem Betrieb und fremde KI-Apps: In der Store-Ausgabe sagen sie niemandem etwas.
final _technical = RegExp(
  r'Worker(?!s AI)|App-Token|SideStore|docs/|Repository|Cloudflare Workers|Entitlement|Developer-|OAuth|Claude|ChatGPT',
);

/// Nur mit Funktionen zu sehen, die `AppEdition` im Store abschaltet.
final _privateOnly = [
  // `hasGroceryOffers`
  RegExp('^Die automatische Suche braucht'),
  // `allowsOwnAIKey` und die Meldungen des Servers zu eigenen Schlüsseln
  RegExp('Der eigene Key läuft über ihn|Claude-Key|Claude-API-Key|Anthropic|Claude Console|Claude-Modell'),
  RegExp(r'^(Die Anfrage ist für Claude|Zu viele Anfragen an Claude|Claude |Die Antwort von Claude)'),
  RegExp(r'^Aus: Die KI läuft über den Standardweg|^KI-Anfragen laufen (nur )?über'),
  // `hasPromptLibrary`
  RegExp('Mit Claude auswerten|Prompt wählen, in Claude|In Claude öffnen|Claude-Konto'),
  // `hasWhoopAccess`
  RegExp('WHOOP|Polar-Client|Fitbit'),
  // `showsServerSettings`
  RegExp('^KI-Worker\$|^App-Token|Cloudflare|SideStore-Quelle|^Worker Adresse|im Worker (ein|nicht)|Im Worker'),
  // `hasDiagnostics`, `hasDeviceUsers`
  RegExp('docs/integrationen|Entitlement fehlt|^Jeder Benutzer hat'),
];

void main() {
  tearDown(() {
    AppTerms.edition = AppEdition.private;
    L10n.language = AppLanguage.german;
  });

  test('Store: keine Begriffe aus dem Betrieb, in beiden Sprachen', () {
    AppTerms.edition = AppEdition.store;
    for (final language in AppLanguage.values) {
      L10n.language = language;
      expect([
        for (final german in englishCatalog.keys)
          if (_technical.hasMatch(tr(german)) && !_privateOnly.any((pattern) => pattern.hasMatch(german))) german,
      ], isEmpty);
    }
  });

  test('jede eigene Fassung gehört zu einem Text und füllt nur vorhandene Platzhalter', () {
    Set<String> holes(String text) => {for (final match in RegExp(r'\{\d+\}').allMatches(text)) match[0]!};
    for (final MapEntry(:key, :value) in storeTexts.entries) {
      expect(englishCatalog, contains(key));
      expect(holes(value.de), holes(key), reason: key);
      expect(holes(value.en), holes(key), reason: key);
      expect(_technical.hasMatch(value.de) || _technical.hasMatch(value.en), isFalse, reason: key);
    }
  });

  test('private App behält ihre Texte', () {
    const text = 'Dafür den KI-Worker in den Einstellungen einrichten.';
    expect(tr(text), text);
    AppTerms.edition = AppEdition.store;
    expect(tr(text), 'Dafür brauchst du ein Konto. Melde dich unter „Ich“ an.');
    L10n.language = AppLanguage.english;
    expect(tr(text), 'This needs an account. Sign in under "Me".');
  });
}
