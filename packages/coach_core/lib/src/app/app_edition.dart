import '../integration/data_provider.dart';

/// Ausgabe der App aus demselben Code: [private] ist die bisherige App mit allen Funktionen, [store] die Fassung für
/// App Store und Play Store. Was im Store fehlt, steht nur hier; Dienste und Screens fragen die Eigenschaften ab.
enum AppEdition {
  private,
  store;

  /// Wert aus `--dart-define=EDITION=…`. Leer ist [private]; ein Tippfehler darf nicht unbemerkt die private Fassung in
  /// den Store bringen und bricht deshalb ab.
  static AppEdition parse(String value) => switch (value) {
    '' || 'private' => private,
    'store' => store,
    _ => throw ArgumentError.value(value, 'EDITION', 'erlaubt sind „private“ und „store“'),
  };

  /// Ausgabe dieses Builds.
  static final AppEdition build = parse(const String.fromEnvironment('EDITION'));

  static const storeTestValue = String.fromEnvironment('STORE_TEST');

  static bool parseStoreTest(String value, AppEdition edition) => switch (value) {
    '' || 'false' => false,
    'true' when edition == store => true,
    _ => throw ArgumentError.value(value, 'STORE_TEST', 'erlaubt ist nur „true“ zusammen mit EDITION=store'),
  };

  static final bool isStoreTest = parseStoreTest(storeTestValue, build);

  static void checkBuild({String storeTest = storeTestValue}) => parseStoreTest(storeTest, build);

  bool get _isPrivate => this == private;

  /// Garmin-Konto und Personal API: beide gelten nur für die eigenen Daten einer Person.
  bool get hasGarminAccess => _isPrivate;

  /// WHOOP: Bis zur Freigabe durch den Anbieter dürfen sich nur zehn Personen verbinden. Danach hier einschalten.
  bool get hasWhoopAccess => _isPrivate;

  /// Datenquellen, die man auswählen kann. Der Store nennt nur, was wirklich geht.
  List<DataProvider> get dataProviders => [
    if (hasGarminAccess) DataProvider.garmin,
    DataProvider.appleHealth,
    if (hasWhoopAccess) DataProvider.whoop,
    if (_isPrivate) ...[DataProvider.polar, DataProvider.fitbit],
  ];

  /// Adresse und Zugang des eigenen Servers, Wahl des KI-Anbieters und dessen Nutzung. Im Store kommt der Server mit der
  /// Anmeldung, und den Anbieter bestimmt der Betreiber.
  bool get showsServerSettings => _isPrivate;

  /// Linke Hälfte des Click v2 ohne Freischaltung durch den Hersteller betreiben.
  bool get canRestartLockedController => _isPrivate;

  /// Katalog der Rennen mit Namen der Veranstalter.
  bool get hasRaceCatalog => _isPrivate;

  /// Kacheln direkt vom Server der OpenStreetMap-Stiftung.
  bool get usesPublicOsmTiles => _isPrivate;

  bool get usesPublicMapServices => _isPrivate;

  bool get hasWatchMap => _isPrivate;

  /// Wetter von Open-Meteo: kostenlos nur für nicht kommerzielle Nutzung. Der Store fragt MET Norway über den Worker.
  bool get usesOpenMeteo => _isPrivate;

  /// Angebote der Woche aus Google-Suche und Prospekten.
  bool get hasGroceryOffers => _isPrivate;

  /// Fest eingebauter Saisonplan.
  bool get hasSeasonPlan => _isPrivate;

  /// Mehrere Benutzer auf einem Gerät.
  bool get hasDeviceUsers => _isPrivate;

  /// Rohantworten und Abrufe der Datenquellen.
  bool get hasDiagnostics => _isPrivate;

  bool get usesRings => _isPrivate;

  /// Prompts zum Kopieren in eine fremde KI.
  bool get hasPromptLibrary => _isPrivate;

  /// Eigener Schlüssel eines KI-Anbieters.
  bool get allowsOwnAIKey => _isPrivate;

  /// Konto für alle mit Apple oder Google; die private App bleibt bei Einladungen.
  bool get hasOpenSignIn => this == store;

  /// Eigene Strecken gleich für alle mit Konto teilen. Sonst bleiben neue privat, bis die Person sie teilt: Eine Strecke
  /// kann den Wohnort verraten.
  bool get sharesRoutesByDefault => _isPrivate;

  /// Einwilligungen einholen, bevor Gesundheitsdaten verarbeitet oder an die KI geschickt werden.
  bool get asksConsent => this == store;

  /// Seite „Wissenschaftliche Quellen“ unter „Rechtliches“: Apple verlangt bei Gesundheitsempfehlungen Belege (Richtlinie
  /// 1.4.1). Die private App zeigt auf Wunsch keine Quellen.
  bool get showsSources => this == store;

  /// Um eine Bewertung bitten und veraltete Versionen zum Store schicken.
  bool get isFromStore => this == store;

  /// Hinweis auf neue Versionen außerhalb des Stores.
  bool get checksForUpdates => _isPrivate;
}
