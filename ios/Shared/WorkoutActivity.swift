import ActivityKit
import AppIntents
import Foundation

/// Live-Aktivität der laufenden Krafteinheit (Sperrbildschirm, Dynamic Island). Die Datei gehört zur App und zur
/// Widget-Erweiterung; deshalb ohne CoachCore und ohne Bindung an den MainActor.
nonisolated struct WorkoutActivityAttributes: ActivityAttributes {
  nonisolated struct ContentState: Codable, Hashable, Sendable {
    /// Übung des nächsten offenen Satzes.
    var exercise: String
    /// „Satz 2 von 4 · 62,5 kg × 8“.
    var detail: String
    var restEndsAt: Date?
    var doneSets: Int
    /// Alle Sätze erledigt – nur noch beenden.
    var allDone: Bool
    /// Werte des aktuellen Satzes zum Ändern auf dem Sperrbildschirm („80 kg“, „10 Wdh.“) und die Schrittweiten.
    var weight: String? = nil
    var reps: String? = nil
    var weightStep: String? = nil
    var repsStep: String? = nil
    /// „Danach: Schulterdrücken“.
    var next: String? = nil
    /// Ansicht aus den Einstellungen (`WorkoutActivityLayout`): `timer`, `exercise` oder `combined` (Standard, auch
    /// für Aktivitäten älterer Versionen ohne das Feld).
    var layout: String? = nil
    /// Aktueller Satz und Sätze der Übung („3/5“); fehlen bei älteren Ständen.
    var setNumber: Int? = nil
    var setCount: Int? = nil
    /// Seit wann der Satz dran ist (in der Pause: deren Ende) – die Uhr zählt danach hoch.
    var setStartedAt: Date? = nil
    /// Puls vom Pulssender (Verbesserung 21) und seine Zone (0 = unter Zone 1); fehlen ohne Sender oder Messung.
    var heartRate: Int? = nil
    var heartRateZone: Int? = nil
  }

  var title: String
}

/// Was die Knöpfe der Live-Aktivität auslösen. Die App setzt `handler` beim Start; in der Erweiterung bleibt er leer.
/// Intents mit `LiveActivityIntent` laufen im Prozess der App (Apple: „perform() runs in the app's process“).
@MainActor
enum WorkoutActions {
  enum Action: Sendable {
    case completeSet
    case skipRest
    /// Gewicht um ganze Schritte der Übung (z. B. ±2,5 kg) ändern.
    case weight(Int)
    /// Wiederholungen um ±1 (Halteübungen ±5 s) ändern.
    case reps(Int)
    /// Fahrt in AIronQuads: Pause bzw. weiterfahren.
    case ridePause
    /// Fahrt in AIronQuads: fällige Verpflegung abhaken (mit Eintrag im Ernährungstagebuch).
    case rideFuel
  }

  static var handler: (@MainActor (Action) -> Void)?

  static func run(_ action: Action) {
    handler?(action)
  }
}

nonisolated struct CompleteSetIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Satz erledigt"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.completeSet)
    return .result()
  }
}

/// Gewicht und Wiederholungen des aktuellen Satzes vom Sperrbildschirm aus ändern (ohne Entsperren). Je Richtung
/// ein eigener Intent ohne Parameter: `@Parameter` geht in `nonisolated`-Strukturen nicht.
nonisolated struct WeightDownIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Gewicht verringern"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.weight(-1))
    return .result()
  }
}

nonisolated struct WeightUpIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Gewicht erhöhen"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.weight(1))
    return .result()
  }
}

nonisolated struct RepsDownIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Wiederholungen verringern"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.reps(-1))
    return .result()
  }
}

nonisolated struct RepsUpIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Wiederholungen erhöhen"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.reps(1))
    return .result()
  }
}

nonisolated struct SkipRestIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Pause überspringen"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.skipRest)
    return .result()
  }
}

// MARK: Fahrt in AIronQuads

/// Live-Aktivität der laufenden Fahrt in AIronQuads (Sperrbildschirm, Dynamic Island): Abschnitt mit Ziel, Restzeit,
/// Watt, Trittfrequenz und Puls. Ebenso die Aufzeichnung unterwegs (Strecke, Zeit, Pace). Den Inhalt rechnet Dart (`RideLiveState`); die Uhren laufen hier von selbst, damit die
/// App nur bei Änderungen schicken muss.
nonisolated struct RideActivityAttributes: ActivityAttributes {
  nonisolated struct ContentState: Codable, Hashable, Sendable {
    /// „Schwelle · 260 W“ bzw. auf einer Strecke ohne Workout „5 % Steigung · 31 km/h“.
    var headline: String
    /// „Abschnitt 3 von 8“ bzw. „12,4 von 42,0 km“.
    var detail: String
    /// „Danach: Erholung · 150 W“.
    var next: String? = nil
    var watts: Int? = nil
    /// Ziel-Watt im ERG bzw. aus Workout oder Rennplan.
    var target: Int? = nil
    var cadence: Int? = nil
    var heartRate: Int? = nil
    var heartRateZone: Int? = nil
    /// Beginn der Fahrzeit ohne Pausen (die Uhr zählt hoch); fehlt in der Pause, dann gilt `elapsed`.
    var startedAt: Date? = nil
    /// Fahrzeit in Sekunden beim letzten Stand.
    var elapsed: Int
    /// Ende des Abschnitts (die Uhr zählt herunter); fehlt in der Pause und ohne Workout.
    var segmentEndsAt: Date? = nil
    /// Fortschritt der ganzen Fahrt 0–1; fehlt ohne Ziel.
    var progress: Double? = nil
    var paused: Bool
    /// Fällige Verpflegung („1 × Gel klassisch“); fehlt, wenn nichts fällig ist.
    var fuel: String? = nil
    /// Aufzeichnung unterwegs: Symbol („figure.run“), Schild („Lauf“) und Werte statt Watt und Trittfrequenz.
    var symbol: String? = nil
    var badge: String? = nil
    var metrics: [Metric]? = nil
  }

  /// Wert mit kleiner Beschriftung („5:32“, „Schnitt /km“) und dem Namen zum Vorlesen („Schnitt Pace“).
  nonisolated struct Metric: Codable, Hashable, Sendable {
    var value: String
    var caption: String
    var spoken: String
  }

  var title: String
}

nonisolated struct RidePauseIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Pause / Weiter"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.ridePause)
    return .result()
  }
}

nonisolated struct RideFuelIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Verpflegung abhaken"

  init() {}

  func perform() async throws -> some IntentResult {
    await WorkoutActions.run(.rideFuel)
    return .result()
  }
}
