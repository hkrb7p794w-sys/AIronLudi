/// Sprache der App. Deutsch ist die Quelle aller Texte, Englisch steht in `l10n/en/`.
enum AppLanguage {
  german('de', 'Deutsch', 'de_DE'),
  english('en', 'English', 'en_GB');

  const AppLanguage(this.code, this.title, this.locale);

  final String code;

  /// Name in der eigenen Sprache, bleibt in jeder Sprache gleich.
  final String title;

  /// Gebiet für Datum und Zahlen (`intl`). Britisches Englisch: Tag vor Monat, 24 Stunden, Kilometer.
  final String locale;

  static const storageKey = 'coach.language';

  /// Englisch ist wählbar, sobald alle Texte übersetzt sind. Bis dahin nur in Builds mit
  /// `--dart-define=ENGLISH=true`, damit niemand eine halb übersetzte App sieht.
  static const offersEnglish = bool.fromEnvironment('ENGLISH');

  static AppLanguage? fromStored(String? stored) => values.where((value) => value.code == stored).firstOrNull;

  /// Gespeicherte Wahl, sonst die Sprache des Geräts: Deutsch für Deutsch, Englisch für alles andere.
  static AppLanguage resolve({String? stored, required String device, bool enabled = offersEnglish}) {
    if (!enabled) return german;
    return fromStored(stored) ?? (device.toLowerCase().startsWith(german.code) ? german : english);
  }
}
