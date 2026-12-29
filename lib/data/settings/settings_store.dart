import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart';

import '../db/database.dart';

/// Schlüssel der Einstellungen, wie in der Swift-App (`CoachSettings` und die übrigen UserDefaults-Schlüssel). Die
/// Namen dürfen sich nicht ändern: Sicherungen und der Umzug von der Swift-App hängen daran.
abstract final class SettingsKeys {
  static const season = 'coach.season';
  static const privacy = 'coach.privacy';
  static const consents = 'coach.consents';
  static const lastBikePlace = 'coach.lastBikePlace';
  static const ai = 'coach.ai';

  /// Eigener Claude-Key: aktiv und Modellwahl (neu in AIronLudi). Der Key selbst nur im sicheren Speicher.
  static const claude = 'coach.aiClaude';

  /// Wochenanalyse: automatisch einmal je Kalenderwoche (neu in AIronLudi).
  static const weeklyAnalysis = 'coach.aiWeekly';
  static const aiUsage = 'coach.aiUsage';
  static const insights = 'coach.insights';
  static const customPrompts = 'coach.customPrompts';
  static const favoriteMeals = 'coach.favoriteMeals';
  static const nutritionDashboard = 'coach.nutritionDashboard';
  static const nutrition = 'coach.nutrition';
  static const heartRate = 'coach.heartRate';

  /// HRV-Messungen am Morgen mit Pulssender (`HrvMeasurementLog`, Verbesserung 23); mit der Sicherung.
  static const hrvMeasurements = 'coach.hrvMeasurements';
  static const competition = 'coach.competitionDecisions';
  static const tests = 'coach.tests';
  static const profile = 'coach.profile';
  static const adjustments = 'coach.planAdjustments';
  static const reminders = 'coach.reminders';
  static const companion = 'coach.companion';
  static const league = 'coach.league';
  static const gym = 'coach.gym';

  /// Tage, an denen die KI einen Gym-Plan erstellt hat (Grenze der Store-Ausgabe).
  static const gymPlansCreated = 'coach.gymPlansCreated';

  /// Kaufbildschirm nach der Einrichtung noch zeigen (Store-Ausgabe).
  static const introducesPlus = 'coach.introducesPlus';
  static const recipes = 'coach.recipes';
  static const weights = 'coach.weights';
  static const sleep = 'coach.sleep';
  static const morningChecks = 'coach.morningChecks';
  static const healthDashboard = 'coach.healthDashboard';
  static const todayDashboard = 'coach.todayDashboard';
  static const mobility = 'coach.mobility';
  static const sentWorkouts = 'coach.sentWorkouts';
  static const sources = 'coach.sources';
  static const importedNotes = 'coach.importedNotes';
  static const userSources = 'coach.userSources';
  static const ownRecipes = 'coach.ownRecipes';
  static const pantry = 'coach.pantry';
  static const cookPartners = 'coach.cookPartners';
  static const cookRelease = 'coach.cookRelease';
  static const showsEvidence = 'coach.showsEvidence';
  static const illness = 'coach.illnessDay';
  static const trainingBreak = 'coach.trainingBreak';
  static const handledMissed = 'coach.handledMissed';

  /// Tag, seit dem der dauerhafte Wochenplan gilt (Einrichtung oder letzte Änderung); frühere Tage zählen nicht als
  /// verpasst.
  static const scheduleSince = 'coach.scheduleSince';
  static const efforts = 'coach.efforts';

  /// Eigene Notizen je Aktivität (Schlüssel: Aktivitäts-ID).
  static const activityNotes = 'coach.activityNotes';

  /// Schuhe, Räder und Radteile mit Zuordnung (`GearLibrary`).
  static const gear = 'coach.gear';

  /// Gewohnheiten und Antworten je Tag (`HabitLog`).
  static const habits = 'coach.habits';

  /// Supplemente und an welchen Tagen sie genommen wurden (`SupplementLog`).
  static const supplements = 'coach.supplements';

  /// Körpermaße je Tag in Zentimetern (`BodyMeasureLog`).
  static const bodyMeasures = 'coach.bodyMeasures';
  static const closedReviews = 'coach.closedReviews';
  static const dismissedSuggestions = 'coach.dismissedSuggestions';
  static const wakeAlarm = 'coach.wakeAlarm';
  static const demo = 'coach.demo';
  static const note = 'coach.note';

  /// Adaptiver Ausdauerplan (Laufen, Rad, Schwimmen) des Benutzers, neu in AIronLudi.
  static const endurancePlan = 'coach.endurancePlan';

  /// Saisonplan (neu in AIronLudi): übernommene KI-Anpassungen, Zeitrahmen fürs Schwimmen und automatische
  /// Übertragung an Uhr und Zwift samt Stand (`SeasonPlanSettings`).
  static const seasonPlan = 'coach.seasonPlan';

  /// Routenplaner (neu in AIronLudi): gespeicherte Routen, Erkundung/Gebiete und Planer-Einstellungen des Benutzers.
  static const routes = 'coach.routes';
  static const exploration = 'coach.exploration';
  static const routePlanner = 'coach.routePlanner';
  static const favoritePlaces = 'coach.favoritePlaces';
  static const routeTemplates = 'coach.routeTemplates';
  static const runRouteSuggestions = 'coach.runRouteSuggestions';

  /// Fuel Planner (neu in AIronLudi): Profil, eigene Produkte und Mischungen, gespeicherte Pläne des Benutzers.
  static const fuelPlanner = 'coach.fuelPlanner';

  /// Eigene Workouts für AIronQuads (`CustomWorkout`, Liste); in der Sicherung.
  static const trainerWorkouts = 'coach.trainerWorkouts';

  /// Bestzeiten in AIronQuads (`RideRecords`): je Strecke und Ziel, an Anstiegen, mit Spur für den Ghost.
  static const trainerRecords = 'coach.trainerRecords';

  /// AIronQuads: W/kg mit dem Squad teilen (verrät mit den Watt ungefähr das Gewicht; Standard aus).
  static const squadShareWkg = 'coach.squadShareWkg';

  /// Worker-Adresse (gehört zur Sicherung, `AppBackup.isBackedUp`).
  static const workerURL = 'ai.workerURL';

  // Gerätestand, nicht in der Sicherung.
  static const garminLastSync = 'garmin.lastSync';
  static const garminProfile = 'garmin.profile';
  static const garminProfileDate = 'garmin.profileDate';
  static const garminWeights = 'garmin.weights';
  static const garminRacePredictions = 'garmin.racePredictions';
  static const garminKeyExpiry = 'garmin.keyExpiry';
  static const garminActivityBackfill = 'garmin.activityBackfill';
  static const garminReportFailures = 'garmin.reportFailures';
  static const healthLastImport = 'health.lastImport';
  static const healthImportEnabled = 'health.importEnabled';
  static const healthWeights = 'health.weights';
  static const whoopState = 'whoop.state';
  static const whoopProfile = 'whoop.profile';
  static const whoopBody = 'whoop.body';
  static const whoopLastSync = 'whoop.lastSync';
  static const whoopLastResult = 'whoop.lastResult';

  /// Tag der einmaligen Wiederherstellung zu Unrecht entfernter WHOOP-Trainings (Abgleich bis 03.12.2026).
  static const whoopWorkoutsRestored = 'whoop.workoutsRestored';
  static const healthRecordingFailures = 'health.recordingFailures';
  static const healthBackfilled = 'health.backfilled';
  static const healthBackfillAttempts = 'health.backfillAttempts';
  static const healthHistoryDeclined = 'health.historyDeclined';
  static const gymActiveSession = 'gym.activeSession';

  /// Gekoppelter Pulssender per Bluetooth (`PairedHeartRateSensor`); die Kennung gilt nur auf diesem Telefon.
  static const heartRateSensor = 'bluetooth.heartRateSensor';

  /// Zwischenstand des Pulses der laufenden Gym-Einheit (`HeartRateRecorder`); wie `gym.activeSession` nur für den
  /// Fall, dass das System die App beendet.
  static const heartRateRecording = 'bluetooth.heartRateRecording';

  /// Gekoppelter Smart-Trainer und bis zu zwei Zwift-Controller (z. B. beide Hälften des Click v2) für AIronQuads
  /// (`PairedTrainerDevice`); nur auf diesem Telefon.
  static const trainerDevice = 'bluetooth.trainer';
  static const trainerController = 'bluetooth.controller';
  static const trainerController2 = 'bluetooth.controller2';

  /// Eigener Wattmesser und Trittfrequenzsensor am Rad (`PairedTrainerDevice`); nur auf diesem Telefon.
  static const powerMeter = 'bluetooth.power';
  static const cadenceSensor = 'bluetooth.cadence';

  /// Linke Zwift-Click-Hälfte ohne Freischaltung durch die Zwift-App betreiben: gesperrt neu starten (Standard an,
  /// fehlt der Wert, gilt an). Nur auf diesem Telefon, nicht in der Sicherung.
  static const leftKeepAlive = 'bluetooth.leftKeepAlive';

  /// Gewählte Schaltung in AIronQuads (`ShiftingMode`); ohne Wahl entscheidet der Trainer.
  static const trainerShifting = 'trainer.shifting';

  /// Glättung der Höhen auf Strecken in AIronQuads (0–5, `RouteSmoothing`).
  static const trainerSmoothing = 'trainer.smoothing';

  /// Steigungsgefühl in AIronQuads auf Strecken (50–150 %).
  static const trainerGradeFeel = 'trainer.gradeFeel';

  /// Wie schwer die oberen Gänge in AIronQuads sind (100–160 %, `GearHardness`; fehlt = wie Zwift).
  static const trainerGearHardness = 'trainer.gearHardness';

  /// Steigung in Prozent, die der Trainer im SIM-Modus schafft (0 = keine Grenze; fehlt = Vorschlag je Trainer).
  static const trainerMaxGrade = 'trainer.maxGrade';

  /// Wind auf Strecken in AIronQuads (`WindSetting`).
  static const trainerWind = 'trainer.wind';

  /// Verpflegung zur Fahrt planen (Schalter in der Vorschau einer Strecke, zuletzt gewählt).
  static const trainerFuel = 'trainer.fuel';

  /// Automatische Pause in AIronQuads (fehlt = an).
  static const trainerAutoPause = 'trainer.autoPause';

  /// Belegung der Controller-Tasten (`ControllerMapping`, nur Abweichungen von der Vorgabe).
  static const trainerButtons = 'trainer.buttons';

  /// Ansagen und Töne während der Fahrt (`RideCueMode.name`; fehlt = Ansagen).
  static const trainerCues = 'trainer.cues';

  /// Fahrt auf dem Sperrbildschirm (Live-Aktivität bzw. laufende Mitteilung; fehlt = an).
  static const trainerLiveActivity = 'trainer.liveActivity';

  /// Karte der Fahrt in AIronQuads in 3D (fehlt = an); nur auf diesem Telefon.
  static const trainerMap3d = 'trainer.map3d';

  /// Nach Distanz oder Zeit aus „Wie weit?“ weiterfahren statt die Fahrt zu beenden (fehlt = aus).
  static const trainerOnward = 'trainer.onward';

  /// Nach dem Workout auf der Strecke weiterfahren (fehlt = an).
  static const trainerAfterWorkout = 'trainer.afterWorkout';

  /// Verfügbare Zeit in Minuten für den Workout-Vorschlag.
  static const trainerMinutes = 'trainer.minutes';

  /// Angefangene Strecken (`RouteProgress`, höchstens fünf); die Strecken selbst liegen auch nur auf diesem Telefon.
  static const trainerProgress = 'trainer.routeProgress';

  /// Feste Watt: zuletzt gewählte Leistung und Watt je Schaltvorgang (`PowerHold.steps`).
  static const trainerHoldWatts = 'trainer.holdWatts';
  static const trainerHoldStep = 'trainer.holdStep';

  /// Radtyp für die Fahrphysik (`BikeType.name`; fehlt = Rennrad).
  static const trainerBike = 'trainer.bike';

  /// Radtyp auch am Trainer spüren (Luft- und Rollwiderstand, Gewicht; fehlt = an).
  static const trainerBikeFeel = 'trainer.bikeFeel';

  /// Fehlende Fahrten, die nicht mehr zum Zurückholen angeboten werden (Kennungen).
  static const trainerIgnoredRides = 'trainer.ignoredRides';

  /// Aufzeichnung unterwegs (`TrackSettings`: Sportart, Runden, Ansagen, automatische Pause, Sperrbildschirm).
  static const recordSettings = 'record.settings';

  static const gymShowsList = 'gym.showsList';
  static const gymRestPanelCollapsed = 'gym.restPanelCollapsed';
  static const pendingAnalyses = 'nutrition.pendingAnalyses';
  static const socialSharedPosts = 'social.sharedPosts';
  static const socialAutoShare = 'social.autoShare';
  static const socialAutoShareSince = 'social.autoShareSince';

  /// Hinweis „Freunde sehen deine Trainings nicht“ im Verlauf weggeklickt.
  static const socialAutoShareHintDismissed = 'social.autoShareHintDismissed';

  /// „Alle Werte teilen“ aus: Freunde sehen nur die Eckdaten eines Trainings (Standard: alle Werte, seit 06.12.2026).
  static const socialShareSummaryOnly = 'social.shareSummaryOnly';

  /// Erreichte Trophäen (Kennung → Tag) und gewonnene Challenges; beides kommt in die Sicherung.
  static const trophies = 'coach.trophies';
  static const trophyWins = 'coach.trophyWins';

  /// Trophäen vor Freunden verbergen (fehlt = sichtbar).
  static const trophiesHidden = 'coach.trophiesHidden';

  /// Zuletzt gemeldeter Stand samt Konto; nur auf diesem Gerät.
  static const trophiesPublished = 'social.trophiesPublished';

  /// Neue Trophäen, die noch niemand angesehen hat; nur auf diesem Gerät.
  static const trophyNews = 'social.trophyNews';
  static const backupLastAuto = 'backup.lastAuto';
  static const backupLastError = 'backup.lastError';

  /// Hinweis auf eine zu alte Sicherung (`BackupReminder`): zuletzt von Hand gesichert, seit wann die App ohne Sicherung
  /// läuft und wann „In zwei Wochen erinnern“ gewählt wurde.
  static const backupLastManual = 'backup.lastManual';
  static const backupWatchedSince = 'backup.watchedSince';
  static const backupSnoozedAt = 'backup.snoozedAt';
  static const backupFolder = 'backup.folder';

  /// iPhone: Lesezeichen des Sicherungsordners (Base64); [backupFolder] ist dann nur der Name.
  static const backupBookmark = 'backup.bookmark';
  static const accountProfile = 'account.profile';
  static const garminConnectEmail = 'garminConnect.email';
  static const garminConnectDisplayName = 'garminConnect.displayName';
  static const sourcesMigrated = 'sources.migrated';
  static const sourcesSyncStates = 'sources.syncStates';

  /// Tag, an dem zu Unrecht entfernte Trainings eines zweiten Geräts (WHOOP neben Garmin, bis 20.12.2026 nur eins
  /// behalten) zum Wiederherstellen freigegeben wurden.
  static const sourcesParallelRestored = 'sources.parallelRestored';
  static const recipesChecked = 'recipes.checked';

  /// Als Mahlzeit eingetragene Rezepte des aktuellen Plans (Haken in der Tagesliste).
  static const recipesLogged = 'recipes.logged';
  static const recipesPeriodDays = 'recipes.periodDays';
  static const recipesPeriodStart = 'recipes.periodStart';

  /// Lieblingsmärkte („Lidl, Edeka“): Ihre Angebote sucht die App selbst; vorbelegt beim Einlesen eines Prospekts.
  static const recipesOfferStore = 'recipes.offerStore';

  /// Angebote nicht automatisch suchen (Standard: automatisch).
  static const recipesOffersAutoOff = 'recipes.offersAutoOff';

  /// Automatische Suche je Markt pausiert bis (JSON: Schlüssel des Markts → ISO-Zeit): nach einem Fehlschlag sechs
  /// Stunden, nach dem Entfernen der gefundenen Angebote bis zum nächsten Angebotswechsel.
  static const recipesOfferSearchPaused = 'recipes.offerSearchPaused';

  /// Angebote bei den Rezeptideen nicht berücksichtigen (Standard: berücksichtigen).
  static const recipesOffersIgnored = 'recipes.offersIgnored';
  static const mealsLiveActivity = 'mealsLiveActivity';

  /// Erinnerung an Mahlzeiten auf dem Sperrbildschirm („Mahlzeiten heute“) statt als Mitteilung.
  static const mealsLiveReminders = 'mealsLiveReminders';

  /// Ende des letzten Hintergrundlaufs (eigenes Isolate mit eigenem Speicher). Ist der Wert in der Datenbank neuer als
  /// im Speicher der App, liest sie beim Zurückkehren alle Einstellungen neu ein. Gerätestand, nicht in der Sicherung.
  static const backgroundRun = 'background.lastRun';
}

/// Einstellungen in der Datenbank, wie die UserDefaults der Swift-App: je Schlüssel ein typisierter Wert
/// ([BackupValue]). Strukturierte Werte liegen als JSON-Bytes vor. Gelesen wird aus einem Zwischenspeicher, der beim
/// Start geladen wird; Schreiben ändert ihn sofort und speichert im Hintergrund.
final class SettingsStore {
  SettingsStore._(this._db, this._values);

  final CoachDatabase _db;
  final Map<String, BackupValue> _values;
  final _changes = StreamController<String>.broadcast();

  /// Lädt alle Einstellungen aus der Datenbank.
  static Future<SettingsStore> open(CoachDatabase db) async {
    final rows = await db.select(db.settingRecords).get();
    final values = <String, BackupValue>{};
    for (final row in rows) {
      final value = _decode(row);
      if (value != null) values[row.key] = value;
    }
    return SettingsStore._(db, values);
  }

  /// Geänderte Schlüssel (für Provider, die neu lesen müssen).
  Stream<String> get changes => _changes.stream;

  Iterable<String> get keys => _values.keys;

  BackupValue? raw(String key) => _values[key];

  bool contains(String key) => _values.containsKey(key);

  // Lesen

  String? string(String key) => switch (_values[key]) {
    BackupString(:final value) => value,
    _ => null,
  };

  /// Wahrheitswert; fehlt er, `false` (wie `UserDefaults.bool`).
  bool boolValue(String key) => switch (_values[key]) {
    BackupBool(:final value) => value,
    BackupInt(:final value) => value != 0,
    _ => false,
  };

  /// Schon einmal gesetzt (sonst gilt der Standard des Bausteins).
  bool hasValue(String key) => _values.containsKey(key);

  int? intValue(String key) => switch (_values[key]) {
    BackupInt(:final value) => value,
    BackupDouble(:final value) => value.truncate(),
    _ => null,
  };

  double? doubleValue(String key) => switch (_values[key]) {
    BackupDouble(:final value) => value,
    BackupInt(:final value) => value.toDouble(),
    _ => null,
  };

  Uint8List? data(String key) => switch (_values[key]) {
    BackupData(:final bytes) => bytes,
    _ => null,
  };

  /// JSON-Wert eines Schlüssels; `null`, wenn er fehlt oder kein gültiges JSON ist.
  Object? json(String key) {
    final bytes = data(key);
    if (bytes == null) return null;
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }

  /// Gelesener und umgewandelter Wert, sonst [fallback] (wie `try? JSONDecoder().decode(…) ?? Standard`).
  T read<T>(String key, T? Function(Object? json) decode, T fallback) {
    final json = this.json(key);
    if (json == null) return fallback;
    try {
      return decode(json) ?? fallback;
    } on Object {
      return fallback;
    }
  }

  /// Zeitpunkt (nur Gerätestand wie `garmin.lastSync`, wird nicht gesichert): ISO-Text, als Zahl Sekunden seit 1970.
  DateTime? date(String key) => switch (_values[key]) {
    BackupString(:final value) => DateTime.tryParse(value)?.toLocal(),
    BackupDouble(:final value) => DateTime.fromMicrosecondsSinceEpoch((value * 1e6).round()),
    _ => null,
  };

  // Schreiben

  Future<void> setValue(String key, BackupValue? value) {
    // Nach einem Benutzerwechsel: späte Schreibvorgänge des alten Benutzers landen nirgends.
    if (_closed) return Future.value();
    _writtenDuringReload?.add(key);
    if (value == null) {
      _values.remove(key);
      _changes.add(key);
      return _track((_db.delete(_db.settingRecords)..where((row) => row.key.equals(key))).go());
    }
    _values[key] = value;
    _changes.add(key);
    return _track(_db.into(_db.settingRecords).insertOnConflictUpdate(_encode(key, value)));
  }

  /// Laufende Schreibvorgänge: [reload] wartet auf sie, damit es nichts Eigenes mit dem alten Stand überschreibt.
  final Set<Future<void>> _inFlight = {};

  /// Während [reload]: Schlüssel, die die App in der Zwischenzeit selbst geschrieben hat (ihr Wert gilt).
  Set<String>? _writtenDuringReload;

  Future<void> _track(Future<Object?> write) {
    late final Future<void> tracked;
    tracked = write.then<void>((_) {}).whenComplete(() => _inFlight.remove(tracked));
    _inFlight.add(tracked);
    return tracked;
  }

  Future<void> flush() async {
    while (_inFlight.isNotEmpty) {
      await Future.wait(_inFlight.toList());
    }
  }

  /// Wert eines Schlüssels, wie er gerade in der Datenbank steht (nicht aus dem Zwischenspeicher).
  Future<BackupValue?> storedValue(String key) async {
    final row = await (_db.select(_db.settingRecords)..where((row) => row.key.equals(key))).getSingleOrNull();
    return row == null ? null : _decode(row);
  }

  /// Alle Werte neu aus der Datenbank lesen, wenn ein anderer Teil der App (der Hintergrundabruf in seinem eigenen
  /// Isolate) dort geschrieben hat; dieser Speicher sieht das sonst nicht. Wartet auf eigene laufende Schreibvorgänge;
  /// was die App während des Lesens schreibt, bleibt. Meldet geänderte Schlüssel über [changes] und liefert sie.
  Future<Set<String>> reload() async {
    if (_closed) return const {};
    final written = _writtenDuringReload = {};
    try {
      await flush();
      final rows = await _db.select(_db.settingRecords).get();
      if (_closed) return const {};
      final stored = <String, BackupValue>{for (final row in rows) row.key: ?_decode(row)};
      final changed = <String>{};
      for (final key in {..._values.keys, ...stored.keys}) {
        if (written.contains(key)) continue;
        final value = stored[key];
        if (value == _values[key]) continue;
        changed.add(key);
        if (value == null) {
          _values.remove(key);
        } else {
          _values[key] = value;
        }
      }
      changed.forEach(_changes.add);
      return changed;
    } finally {
      _writtenDuringReload = null;
    }
  }

  Future<void> setString(String key, String? value) => setValue(key, value == null ? null : BackupString(value));

  Future<void> setBool(String key, bool value) => setValue(key, BackupBool(value));

  Future<void> setInt(String key, int? value) => setValue(key, value == null ? null : BackupInt(value));

  Future<void> setDouble(String key, double? value) => setValue(key, value == null ? null : BackupDouble(value));

  /// Speichert einen JSON-Wert (Map, Liste, Zahl, Text) bzw. ein Objekt mit `toJson()` als JSON-Bytes.
  Future<void> setJson(String key, Object? value) =>
      setValue(key, value == null ? null : BackupData(utf8.encode(jsonEncode(value))));

  Future<void> setDate(String key, DateTime? value) => setString(key, value?.toUtc().toIso8601String());

  Future<void> remove(String key) => setValue(key, null);

  /// Alle Werte, die zur Sicherung gehören (`AppBackup.isBackedUp`).
  Map<String, BackupValue> get backedUp => {
    for (final MapEntry(:key, :value) in _values.entries)
      if (AppBackup.isBackedUp(key)) key: value,
  };

  /// Einstellungen aus einer Sicherung übernehmen (ersetzen); nur Schlüssel, die zur Sicherung gehören.
  Future<int> restore(Map<String, BackupValue> settings) async {
    if (_closed) return 0;
    final accepted = {
      for (final MapEntry(:key, :value) in settings.entries)
        if (AppBackup.isBackedUp(key)) key: value,
    };
    await _db.transaction(() async {
      for (final MapEntry(:key, :value) in accepted.entries) {
        await _db.into(_db.settingRecords).insertOnConflictUpdate(_encode(key, value));
      }
    });
    _values.addAll(accepted);
    accepted.keys.forEach(_changes.add);
    return accepted.length;
  }

  bool _closed = false;

  /// Geschlossen (Benutzerwechsel): Lesen liefert weiter den letzten Stand, Schreiben wird ignoriert.
  bool get isClosed => _closed;

  Future<void> close() {
    _closed = true;
    return _changes.close();
  }

  static SettingRecordsCompanion _encode(String key, BackupValue value) => SettingRecordsCompanion.insert(
    key: key,
    type: value.type,
    value: switch (value) {
      BackupData(:final bytes) => bytes,
      BackupString(:final value) => utf8.encode(value),
      BackupBool(:final value) => utf8.encode('$value'),
      BackupInt(:final value) => utf8.encode('$value'),
      BackupDouble(:final value) => utf8.encode('$value'),
    },
  );

  static BackupValue? _decode(SettingRow row) {
    final text = row.type == 'data' ? null : utf8.decode(row.value, allowMalformed: true);
    return switch (row.type) {
      'data' => BackupData(row.value),
      'string' => BackupString(text!),
      'bool' => BackupBool(text == 'true'),
      'int' => switch (int.tryParse(text!)) {
        final value? => BackupInt(value),
        null => null,
      },
      'double' => switch (double.tryParse(text!)) {
        final value? => BackupDouble(value),
        null => null,
      },
      _ => null,
    };
  }
}
