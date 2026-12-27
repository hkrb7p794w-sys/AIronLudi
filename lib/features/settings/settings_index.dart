import 'package:coach_core/coach_core.dart';

import '../../ui/platform_names.dart';

/// Seiten, die die Suche unter „Ich“ öffnet (Verbesserungen Punkt 12). Der Weg ist der von „Ich“ aus, mit dem Titel
/// der Seite am Ende.
enum SettingsPage {
  general,
  notifications,
  backup,
  motivation,
  training,
  recording,
  gym,
  exercises,
  equipment,
  run,
  bike,
  swim,
  season,
  seasonPlan,
  nutrition,
  lockScreen,
  health,
  sleep,
  dataSources,
  ai,
  aiUsage,
  userSources,
  coachExport,
  coachImport,
  technik,
  garminDiagnostics,
  healthDiagnostics,
  errorLog,
  goals,
  races,
  users,
  friends,
  aiHub,
  heartRateSensor,
  subscription,
  legal;

  List<String> get path => switch (this) {
    general => [tr('Allgemein')],
    notifications => [tr('Mitteilungen')],
    backup => [tr('Allgemein'), tr('Datensicherung')],
    motivation => [tr('Allgemein'), tr('Begleiter & Rangliste')],
    training => [tr('Training und Fitness')],
    gym => [tr('Training und Fitness'), tr('Gym')],
    exercises => [tr('Training und Fitness'), tr('Gym'), tr('Je Übung')],
    equipment => [tr('Training und Fitness'), tr('Gym'), tr('Ausstattung')],
    run => [tr('Training und Fitness'), tr('Laufen')],
    bike => [tr('Training und Fitness'), tr('Rad')],
    swim => [tr('Training und Fitness'), tr('Schwimmen')],
    season => [tr('Training und Fitness'), tr('Saison & Rennen')],
    seasonPlan => [tr('Training und Fitness'), tr('Saisonplan')],
    nutrition => [tr('Ernährung')],
    lockScreen => [tr('Sperrbildschirm')],
    health => [tr('Health und Erholung')],
    sleep => [tr('Health und Erholung'), tr('Schlaf-Coach')],
    dataSources => [tr('Health und Erholung'), tr('Datenquellen')],
    ai => [tr('KI und Automatisierung')],
    aiUsage => [tr('KI und Automatisierung'), tr('KI-Anbieter und Nutzung')],
    userSources => [tr('KI und Automatisierung'), tr('Eigene Quellen')],
    coachExport => [tr('KI und Automatisierung'), tr('Daten für KI exportieren')],
    coachImport => [tr('KI und Automatisierung'), tr('KI-Antwort importieren')],
    technik => [tr('Technik')],
    garminDiagnostics => [tr('Technik'), tr('Garmin-Diagnose')],
    healthDiagnostics => [tr('Technik'), healthStoreName],
    errorLog => [tr('Technik'), tr('Fehlerprotokoll')],
    goals => [tr('Ziele & Prioritäten')],
    races => [tr('Wettkämpfe')],
    users => [tr('Benutzer')],
    friends => [tr('Freunde')],
    aiHub => const ['KI'],
    heartRateSensor => [tr('Training und Fitness'), tr('Pulssender')],
    subscription => [tr('Abo')],
    legal => [tr('Rechtliches')],
    recording => [tr('Training und Fitness'), tr('Aufzeichnung')],
  };

  /// Titel der Seite (letztes Stück des Wegs).
  String get title => path.last;

  /// Nur Seiten, die es für dieses Profil gibt (wie unter „Training und Fitness“ › „Disziplinen“).
  bool availableFor(UserProfile profile, {AppEdition edition = AppEdition.private}) {
    final inSeason = profile.mode == ProfileMode.season;
    bool sport(TrainingSport sport) => inSeason || profile.sports.contains(sport);
    return switch (this) {
      gym || exercises || equipment => sport(TrainingSport.strength),
      run => sport(TrainingSport.run),
      bike => sport(TrainingSport.bike),
      swim => sport(TrainingSport.swim),
      season || seasonPlan => inSeason,
      garminDiagnostics || healthDiagnostics => edition.hasDiagnostics,
      aiUsage => edition.showsServerSettings,
      users => edition.hasDeviceUsers,
      subscription => edition == AppEdition.store,
      _ => true,
    };
  }
}

/// Ein Eintrag der Suche: [title] steht so (Groß-/Kleinschreibung egal) auf der Seite [page]; [keywords] sind
/// weitere Suchbegriffe, die nicht im Titel stehen.
final class SettingsEntry {
  const SettingsEntry(this._title, this.page, [this._keywords = '', this.inEdition, this.inStoreTest = false]);

  final String _title;
  String get title => tr(_title);
  final SettingsPage page;
  final String _keywords;
  String get keywords => tr(_keywords);

  /// Nur in Ausgaben mit dieser Eigenschaft; `null` = in jeder.
  final bool Function(AppEdition edition)? inEdition;

  final bool inStoreTest;

  /// Weg zur Zeile, z. B. „Training und Fitness › Gym“.
  String get trail => page.path.join(' › ');

  @override
  String toString() => '$trail › $title';
}

/// Alle Einträge: je Seite der Titel, dann die Zeilen und Abschnitte darauf. Ein Test öffnet jeden Eintrag über die
/// Suche und prüft, dass der Titel dort steht.
List<SettingsEntry> settingsEntries() => [
  for (final page in SettingsPage.values)
    if (!_rows.any((row) => row.page == page && row.title == page.title)) SettingsEntry(page.title, page),
  ..._rows,
];

bool _hasGarmin(AppEdition edition) => edition.hasGarminAccess;
bool _hasWhoop(AppEdition edition) => edition.hasWhoopAccess;
bool _hasServer(AppEdition edition) => edition.showsServerSettings;
bool _asksConsent(AppEdition edition) => edition.asksConsent;
bool _allowsOwnKey(AppEdition edition) => edition.allowsOwnAIKey;

final _rows = <SettingsEntry>[
  const SettingsEntry('Wettkämpfe', SettingsPage.races, 'Wettbewerbe Rennen Läufe Triathlon Termine Saison'),
  // Allgemein
  const SettingsEntry(
    'Wie System',
    SettingsPage.general,
    'Erscheinungsbild Darstellung Dunkelmodus Hell Dunkel Design',
  ),
  const SettingsEntry('Lizenzen', SettingsPage.legal, 'Impressum AGB Open Source Datenschutzerklärung Kontakt'),
  const SettingsEntry('Datenschutz', SettingsPage.general, 'Privatsphäre KI Messwerte Einordnungen'),
  const SettingsEntry('Einwilligungen', SettingsPage.general, 'widerrufen KI Gesundheitsdaten DSGVO', _asksConsent),
  const SettingsEntry('Sicherung erstellen', SettingsPage.backup, 'Backup exportieren teilen Umzug'),
  const SettingsEntry('Sicherung einspielen', SettingsPage.backup, 'Backup importieren wiederherstellen Umzug'),
  const SettingsEntry('Begleiter anzeigen', SettingsPage.motivation, 'Daisy Motivation'),
  // Mitteilungen
  const SettingsEntry('Mitteilungen', SettingsPage.notifications, 'Benachrichtigungen Erinnerungen Push ausschalten'),
  const SettingsEntry('An Trainingstagen erinnern', SettingsPage.notifications, 'Erinnerung Mitteilung Uhrzeit'),
  const SettingsEntry('Sonntags „Nächste Woche planen“', SettingsPage.notifications, 'Wochenplan Erinnerung'),
  const SettingsEntry('An den FTP-Test erinnern', SettingsPage.notifications, 'Erinnerung AIronQuads'),
  const SettingsEntry('Morgens um 8 Uhr Morgenbericht', SettingsPage.notifications, 'Erinnerung'),
  const SettingsEntry('30 min vor der Schlafenszeit', SettingsPage.notifications, 'Erinnerung Schlaf-Coach Bett'),
  const SettingsEntry('Mahlzeit nachgetragen', SettingsPage.notifications, 'Foto Hintergrund'),
  const SettingsEntry('Neue Wochenanalyse', SettingsPage.notifications, 'KI Empfehlungen'),
  const SettingsEntry('Pause vorbei', SettingsPage.notifications, 'Gym Satzpause Pausenende'),
  const SettingsEntry('Event in AIronQuads', SettingsPage.notifications, 'Squad Start Erinnerung'),
  const SettingsEntry('Abseits der Route', SettingsPage.notifications, 'Route folgen Navigation Warnung'),
  const SettingsEntry('Ziel der Route erreicht', SettingsPage.notifications, 'Route folgen Navigation Ankunft'),
  // Training und Fitness
  const SettingsEntry('Disziplinen', SettingsPage.training, 'Sportarten'),
  const SettingsEntry('Urlaub oder Pause', SettingsPage.training, 'Trainingspause krank Urlaub'),
  const SettingsEntry('Runden', SettingsPage.recording, 'Aufzeichnen Lauf Rad GPS Kilometer Ansage Tracking'),
  const SettingsEntry('Ansagen', SettingsPage.recording, 'Aufzeichnen Stimme Sprachansage Pace Kilometer'),
  const SettingsEntry('Automatische Pause', SettingsPage.recording, 'Aufzeichnen Ampel Auto-Pause'),
  const SettingsEntry('Bildschirm anlassen', SettingsPage.recording, 'Aufzeichnen Display'),
  const SettingsEntry('Garmin-Konto', SettingsPage.training, 'Garmin Connect anmelden abmelden abrufen', _hasGarmin),
  const SettingsEntry('WHOOP', SettingsPage.training, 'Whoop verbinden trennen', _hasWhoop),
  const SettingsEntry('Satzpausen', SettingsPage.gym, 'Pause Pausenzeit zwischen Sätzen'),
  const SettingsEntry('Grundübungen', SettingsPage.gym, 'Pause Satzpause'),
  const SettingsEntry('Isolationsübungen', SettingsPage.gym, 'Pause Satzpause'),
  const SettingsEntry('Nach Aufwärmsätzen', SettingsPage.gym, 'Pause Satzpause Aufwärmen'),
  const SettingsEntry('Pause nach dem Satz sofort starten', SettingsPage.gym, 'Pausentimer automatisch'),
  const SettingsEntry('Pausen und Notizen je Übung', SettingsPage.gym, 'Übung Pause Notiz'),
  const SettingsEntry('Ton am Pausenende', SettingsPage.gym, 'Pausenton Klang Sound Signal'),
  const SettingsEntry('Vibration am Pausenende', SettingsPage.gym, 'Haptik Pausenende'),
  const SettingsEntry(
    'Puls in der Einheit',
    SettingsPage.gym,
    'Herzfrequenz Pulssender Pulsleiste anzeigen ausschalten Pause nach Puls Erholung bereit Schwelle',
  ),
  const SettingsEntry('Satz abhaken', SettingsPage.gym, 'Eintippen Ziffernblock automatisch abhaken'),
  const SettingsEntry('Aufwärmsätze vorschlagen', SettingsPage.gym, 'Aufwärmen'),
  const SettingsEntry('Gewichte automatisch anpassen', SettingsPage.gym, 'Progression Steigerung'),
  const SettingsEntry('Ausstattung, Stange und Scheiben', SettingsPage.gym, 'Hantel Gewichte Equipment'),
  const SettingsEntry('Wiederholungen in Reserve abfragen', SettingsPage.gym, 'RIR RPE'),
  const SettingsEntry('Bildschirm anlassen', SettingsPage.gym, 'Display wach Sperre'),
  const SettingsEntry('Pause auf dem Sperrbildschirm', SettingsPage.gym, 'Live-Aktivität Timer'),
  const SettingsEntry('Mit Garmin Connect abgleichen', SettingsPage.gym, 'Garmin hochladen Upload', _hasGarmin),
  const SettingsEntry('Verlauf aus Backup importieren', SettingsPage.gym, 'GymBook Import'),
  const SettingsEntry('Herzfrequenz', SettingsPage.run, 'HFmax Puls Schwelle Zonen'),
  const SettingsEntry(
    'Pulssender',
    SettingsPage.heartRateSensor,
    'Bluetooth Brustgurt Herzfrequenz übertragen Live-Puls Zone',
  ),
  const SettingsEntry(
    'HRV am Morgen messen',
    SettingsPage.heartRateSensor,
    'Herzratenvariabilität RMSSD Erholung Morgenmessung Brustgurt',
  ),
  const SettingsEntry('Testwerte', SettingsPage.bike, 'FTP Watt Leistung'),
  const SettingsEntry('Testwerte', SettingsPage.swim, 'CSS Schwellentempo'),
  const SettingsEntry('Erinnerung', SettingsPage.swim, 'Ausrüstung am Vorabend Badesachen packen'),
  const SettingsEntry('Hauptrennen', SettingsPage.season, 'Wettkampf Rennen Datum'),
  const SettingsEntry('Zeitrahmen je Phase', SettingsPage.seasonPlan, 'Schwimmen kürzen'),
  const SettingsEntry('Schwimmen an die Uhr', SettingsPage.seasonPlan, 'Garmin-Kalender übertragen'),
  const SettingsEntry('Qualitätsläufe an die Uhr', SettingsPage.seasonPlan, 'Intervalle Garmin übertragen'),
  const SettingsEntry('Rad an Zwift', SettingsPage.seasonPlan, 'intervals.icu übertragen'),
  const SettingsEntry('Anpassungen der KI', SettingsPage.seasonPlan, 'Saisonplan anpassen'),
  // Ernährung und Sperrbildschirm
  const SettingsEntry('Ernährungsziel', SettingsPage.nutrition, 'abnehmen zunehmen Gewicht Ziel Kalorien'),
  const SettingsEntry('Ernährungsweise', SettingsPage.nutrition, 'vegan vegetarisch'),
  const SettingsEntry('Körperwerte', SettingsPage.nutrition, 'Gewicht Größe Alter Grundumsatz Aktivitätsfaktor'),
  const SettingsEntry('Makro-Verteilung', SettingsPage.nutrition, 'Makros Protein Fett Kohlenhydrate'),
  const SettingsEntry('Eigenes Protein', SettingsPage.nutrition, 'Eiweiß g/kg Makros'),
  const SettingsEntry('Eigener Fettanteil', SettingsPage.nutrition, 'Fett Makros'),
  const SettingsEntry('Eigene Makroziele', SettingsPage.nutrition, 'Ruhetage Kohlenhydrate'),
  const SettingsEntry('Erinnerungen an Mahlzeiten', SettingsPage.nutrition, 'Frühstück Mittagessen Abendessen'),
  const SettingsEntry('Abends um 20 Uhr „Tag auswerten“', SettingsPage.nutrition, 'Erinnerung Mitteilung'),
  const SettingsEntry('Eigene Lebensmittel', SettingsPage.nutrition, 'Portion Nährwerte ändern löschen verwalten'),
  const SettingsEntry('Nährwertquellen', SettingsPage.nutrition, 'BLS Open Food Facts Barcode Lebensmittel'),
  const SettingsEntry('Gym-Einheit', SettingsPage.lockScreen, 'Live-Aktivität Dynamic Island'),
  const SettingsEntry('Aufzeichnung unterwegs', SettingsPage.lockScreen, 'Live-Aktivität Dynamic Island Lauf Rad GPS'),
  const SettingsEntry('Fahrt in AIronQuads', SettingsPage.lockScreen, 'Live-Aktivität Dynamic Island Rolle Trainer'),
  const SettingsEntry('Ansicht der Gym-Einheit', SettingsPage.lockScreen, 'Live-Aktivität Layout'),
  const SettingsEntry('Erinnerung an Mahlzeiten', SettingsPage.lockScreen, 'Live-Aktivität Mitteilung'),
  // „Knöpfe zum Schnellstart“ stehen nur auf dem iPhone da; die Seite findet sich über die Stichwörter.
  const SettingsEntry(
    'Sperrbildschirm',
    SettingsPage.lockScreen,
    'Knöpfe Kurzbefehl Kontrollzentrum Aktionstaste Shortcut',
  ),
  // Health und Erholung
  const SettingsEntry('Datenquellen und Vorrang', SettingsPage.health, 'Quelle Gerät Garmin WHOOP Health'),
  const SettingsEntry('Anbieter', SettingsPage.dataSources, 'Quelle Vorrang primäres Gerät Uhr'),
  const SettingsEntry(
    'Morgens automatisch aktualisieren',
    SettingsPage.dataSources,
    'Hintergrund Hintergrundabruf Widgets Kurzbefehl Automation Siri aufwachen',
  ),
  // KI und Automatisierung
  const SettingsEntry('KI nutzen', SettingsPage.ai, 'künstliche Intelligenz an aus Modus'),
  const SettingsEntry('Eigener Claude-Key', SettingsPage.ai, 'Anthropic Schlüssel API', _allowsOwnKey),
  const SettingsEntry('KI-Anbieter und Nutzung', SettingsPage.aiUsage, 'Kosten Anfragen Limit'),
  // Technik
  const SettingsEntry('KI-Worker', SettingsPage.technik, 'Worker Adresse Token Cloudflare', _hasServer, true),
  const SettingsEntry('Garmin Personal API (Rückfall)', SettingsPage.technik, 'Garmin Key Schlüssel', _hasGarmin),
  // „Demo ansehen“ steht nur mit angemeldetem Benutzer da; die Seite findet sich über die Stichwörter.
  const SettingsEntry('Technik', SettingsPage.technik, 'Demo ansehen Beispieldaten ausprobieren'),
  const SettingsEntry('Diagnose', SettingsPage.technik, 'Fehler Abruf'),
  const SettingsEntry('Rohantworten', SettingsPage.garminDiagnostics, 'Abruf JSON'),
  // Oberer Block von „Ich“
  const SettingsEntry('Freunde', SettingsPage.friends, 'Feed Rangliste Challenges Einladung Liga'),
  const SettingsEntry('Schlaf-Coach', SettingsPage.sleep, 'Schlafenszeit Wecker Schlaf'),
  const SettingsEntry('Käufe wiederherstellen', SettingsPage.subscription, 'Abo kündigen verwalten Preis Kosten'),
  const SettingsEntry('Benutzer', SettingsPage.users, 'wechseln hinzufügen Person'),
];

/// Suche im Verzeichnis: alle Wörter der Anfrage müssen in Titel, Weg oder Stichwörtern vorkommen; Umlaute und
/// Groß-/Kleinschreibung zählen nicht. Treffer im Titel stehen vorn.
abstract final class SettingsSearch {
  static String fold(String text) =>
      text.toLowerCase().replaceAll('ä', 'a').replaceAll('ö', 'o').replaceAll('ü', 'u').replaceAll('ß', 'ss');

  static List<SettingsEntry> find(
    String query, {
    required UserProfile profile,
    AppEdition edition = AppEdition.private,
    bool storeTest = false,
    List<SettingsEntry>? entries,
  }) {
    final words = fold(query).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final hits = <(int, int, SettingsEntry)>[];
    for (final (index, entry) in (entries ?? settingsEntries()).indexed) {
      if (!entry.page.availableFor(profile, edition: edition)) continue;
      if (!(entry.inEdition?.call(edition) ?? true) && !(storeTest && entry.inStoreTest)) continue;
      final title = fold(entry.title);
      final text = '$title ${fold(entry.trail)} ${fold(entry.keywords)}';
      if (!words.every(text.contains)) continue;
      final rank = title.startsWith(words.first)
          ? 0
          : words.every(title.contains)
          ? 1
          : 2;
      hits.add((rank, index, entry));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final (_, _, entry) in hits) entry];
  }
}
