import '../l10n/l10n.dart';
import '../util/german_format.dart';
import 'app_edition.dart';

/// Begriffe, die in der Store-Ausgabe anders heißen, weil sie Marken anderer Anbieter sind oder deren Skala nachbilden.
/// Die private App behält ihre Texte. Neue Texte mit solchen Namen gehören durch [pick] oder [bodyBattery];
/// `test/app/store_terms_test.dart` prüft das.
abstract final class AppTerms {
  /// Ausgabe dieses Builds; nur Tests setzen sie um.
  static AppEdition edition = AppEdition.build;

  static T pick<T>(T private, T store) => switch (edition) {
    AppEdition.private => private,
    AppEdition.store => store,
  };

  static const _storeName = String.fromEnvironment('APP_NAME');

  /// Name der App. Der Store-Name steht nur in `store/store.json` und kommt mit `--dart-define-from-file` herein; bis er
  /// feststeht, gilt ein neutraler Platzhalter.
  static String get appName => pick('AIronLudi', _storeName.isEmpty ? 'Fitness Coach' : _storeName);

  /// Bereich für Fahrten auf dem Smart-Trainer.
  static String get indoor => pick('AIronQuads', 'Indoor Ride');

  /// Anfang der Dateinamen von Sicherungen und Exporten. Eingespielt wird unabhängig vom Namen.
  static String get filePrefix => pick('IronLudi', appName.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-'));

  /// Kennung in Anfragen an Kartendienste und Lebensmitteldatenbank.
  static String get userAgent => pick('AIronLudi', filePrefix);

  /// Setzt in Texten, die den Namen der privaten App enthalten, den der Ausgabe ein. `tr` ruft es für jeden Text auf.
  static String brand(String text) => switch (edition) {
    AppEdition.private => text,
    AppEdition.store =>
      text.replaceAll('AIronQuads', indoor).replaceAll('AIronLudi', appName).replaceAll('IronLudi', appName),
  };

  static const _bodyBattery = 'Body Battery';

  static String get bodyBattery => pick(_bodyBattery, tr('Energiereserve'));

  /// Ersetzt feste Begriffe in Texten, die `const` sein müssen (Namen in Enums).
  static String text(String value) => brand(value).replaceAll(_bodyBattery, bodyBattery);

  /// Höchster Wert der angezeigten Belastung. Gerechnet und gespeichert wird immer auf der Skala 0–21.
  static int get strainMaximum => pick(21, 100);

  /// Belastung (0–21) als Zahl auf der angezeigten Skala.
  static double strainShown(double strain) => pick(strain, (strain / 21 * 100).roundToDouble());

  /// Belastung (0–21) als Text: „11,3“, im Store „54“.
  static String strain(double strain) => strainText(strainShown(strain));

  /// Schon umgerechnete Belastung als Text.
  static String strainText(double shown) => GermanFormat.mark(shown.toStringAsFixed(pick(1, 0)));

  /// Vorgegebener Name des gezeichneten Begleiters.
  static String get companion => pick(tr('Daisy'), tr('Buddy'));

  /// Einheit der Belastungspunkte einer Einheit.
  static String get loadUnit => pick('TSS', tr('Punkte'));
}
