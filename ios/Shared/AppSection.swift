import AppIntents
import Foundation

// Bereiche, die Siri, die Knöpfe am Sperrbildschirm und im Kontrollzentrum und das Sperrbildschirm-Widget „Kurzbefehl“
// öffnen. Die Datei gehört zur App und zur Widget-Erweiterung: iOS öffnet die App aus einem Knopf nur, wenn beide den
// Intent kennen.

/// Rohwert = Route der App (`AppRoute`, Link `coach://open/<route>`).
nonisolated enum AppSection: String, AppEnum {
  case logMeal, photoMeal, scanFood, startWorkout, record, indoor, health, sleep, week, plan, aiAnalysis

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bereich"
  static let caseDisplayRepresentations: [AppSection: DisplayRepresentation] = [
    .logMeal: DisplayRepresentation(title: "Mahlzeit erfassen", synonyms: ["Essen erfassen"]),
    .photoMeal: DisplayRepresentation(title: "Mahlzeit fotografieren", synonyms: ["Essen fotografieren"]),
    .scanFood: DisplayRepresentation(title: "Barcode scannen", synonyms: ["Barcode", "Produkt scannen"]),
    .startWorkout: DisplayRepresentation(title: "Training starten", synonyms: ["Gym", "Krafttraining"]),
    .record: DisplayRepresentation(title: "Aufzeichnen", synonyms: ["Lauf starten", "Radfahrt starten"]),
    .indoor: DisplayRepresentation(title: "AIronQuads", synonyms: ["Rolle", "Smart-Trainer"]),
    .health: DisplayRepresentation(title: "Morgenbericht", synonyms: ["Gesundheit"]),
    .sleep: DisplayRepresentation(title: "Schlaf"),
    .week: DisplayRepresentation(title: "Woche", synonyms: ["Wochenplan"]),
    .plan: DisplayRepresentation(title: "Trainingsplan", synonyms: ["Plan"]),
    .aiAnalysis: DisplayRepresentation(title: "KI-Analyse", synonyms: ["Analyse"]),
  ]

  var title: String {
    switch self {
    case .logMeal: tr("Mahlzeit erfassen")
    case .photoMeal: tr("Mahlzeit fotografieren")
    case .scanFood: tr("Barcode scannen")
    case .startWorkout: tr("Training starten")
    case .record: tr("Aufzeichnen")
    case .indoor: "AIronQuads"
    case .health: tr("Morgenbericht")
    case .sleep: tr("Schlaf")
    case .week: tr("Woche")
    case .plan: tr("Trainingsplan")
    case .aiAnalysis: tr("KI-Analyse")
    }
  }

  var symbol: String {
    switch self {
    case .logMeal: "fork.knife"
    case .photoMeal: "camera.fill"
    case .scanFood: "barcode.viewfinder"
    case .startWorkout: "dumbbell.fill"
    case .record: "figure.run"
    case .indoor: "bicycle"
    case .health: "heart.fill"
    case .sleep: "bed.double.fill"
    case .week: "calendar"
    case .plan: "list.bullet.clipboard"
    case .aiAnalysis: "sparkles"
    }
  }

  var url: URL { URL(string: "coach://open/\(rawValue)")! }
}

/// Aktion der Knöpfe: iOS öffnet die App (gesperrt erst nach Face ID) und führt `perform` dort aus. `OpenURLIntent`
/// ist laut Apple für Universal Links gedacht, `coach://` ist keiner; deshalb die eigene Übergabe.
struct OpenAppSectionIntent: OpenIntent {
  static let title: LocalizedStringResource = "AIronLudi öffnen"
  /// Für die Kurzbefehle-App gibt es schon „Bereich öffnen“.
  static let isDiscoverable = false

  @Parameter(title: "Bereich") var target: AppSection

  init() {}

  init(_ target: AppSection) {
    self.target = target
  }

  @MainActor func perform() async throws -> some IntentResult {
    AppSectionHandoff.open(target.url)
    return .result()
  }
}

/// Reicht den Link an die App weiter; in der Erweiterung meldet sich niemand an. Kommt er vor der Anmeldung, wartet er.
@MainActor enum AppSectionHandoff {
  private static var handler: ((URL) -> Void)?
  private static var waiting: URL?

  static func connect(_ handler: @escaping (URL) -> Void) {
    self.handler = handler
    if let url = waiting {
      waiting = nil
      handler(url)
    }
  }

  static func open(_ url: URL) {
    if let handler { handler(url) } else { waiting = url }
  }
}
