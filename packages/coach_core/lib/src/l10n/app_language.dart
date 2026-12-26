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

  /// Englisch ist in beiden Ausgaben wählbar; `--dart-define=ENGLISH=false` schaltet es ab. Tests setzen es auf
  /// `false`, weil ihr Gerät Englisch spricht (`test/flutter_test_config.dart`).
  static bool offersEnglish = const bool.fromEnvironment('ENGLISH', defaultValue: true);

  static AppLanguage? fromStored(String? stored) => values.where((value) => value.code == stored).firstOrNull;

  /// Gespeicherte Wahl, sonst die Sprache des Geräts: Deutsch für Deutsch, Englisch für alles andere.
  static AppLanguage resolve({String? stored, required String device, bool? enabled}) {
    if (!(enabled ?? offersEnglish)) return german;
    return fromStored(stored) ?? (device.toLowerCase().startsWith(german.code) ? german : english);
  }
}
