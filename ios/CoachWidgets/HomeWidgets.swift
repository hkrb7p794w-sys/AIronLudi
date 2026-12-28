import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// Homescreen- und Sperrbildschirm-Widgets. Sie lesen nur den Stand, den die App in die App Group schreibt
// (`WidgetStore`); interaktiv ist allein „+250 ml Wasser“ (Warteschlange, die App übernimmt beim Öffnen).
// Diese Erweiterung läuft ohne MainActor-Voreinstellung (project.yml), damit `@Parameter` in den
// Konfigurations-Intents geht.

enum WidgetEdition {
  static let isStore = false

  static func showsBar(_ tile: WidgetTile) -> Bool {
    switch tile {
    case .sleep, .recovery, .strain: isStore
    default: false
    }
  }

  static func showsBar(_ metric: HealthMetric) -> Bool {
    switch metric {
    case .sleep, .recovery: isStore
    default: false
    }
  }
}

// MARK: - Zeitleiste

struct HomeEntry<Config: Sendable>: TimelineEntry {
  let date: Date
  /// `nil`: noch kein Stand (App nie geöffnet oder keine App Group).
  let display: WidgetSnapshot.Display?
  let config: Config
}

enum HomeTimeline {
  /// Jetzt und je ein Eintrag für die nächsten Mitternächte (neuer Tag ohne Mahlzeiten, mit dem Plan aus `upcoming`).
  /// Ab der ersten Mitternacht liest das Widget neu; die weiteren Tage gelten, falls iOS das hinauszögert.
  static func entries<Config: Sendable>(config: Config, now: Date = .now) -> Timeline<HomeEntry<Config>> {
    let snapshot = WidgetStore.loadSnapshot()
    let queue = WidgetStore.loadQueue()
    let calendar = Calendar.current
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    let midnight = tomorrow.addingTimeInterval(60)
    let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
    let entries = ([now] + days).map { date in
      HomeEntry(
        date: date, display: snapshot?.display(on: CalendarDay(date: date), queue: queue), config: config)
    }
    return Timeline(entries: entries, policy: .after(midnight))
  }

  static func preview<Config: Sendable>(config: Config) -> HomeEntry<Config> {
    HomeEntry(date: .now, display: SampleSnapshot.value.display(on: SampleSnapshot.value.day), config: config)
  }
}

struct ConfiguredHomeProvider<Intent: WidgetConfigurationIntent>: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> HomeEntry<Intent> { HomeTimeline.preview(config: Intent()) }

  func snapshot(for configuration: Intent, in context: Context) async -> HomeEntry<Intent> {
    context.isPreview
      ? HomeTimeline.preview(config: configuration) : HomeTimeline.entries(config: configuration).entries[0]
  }

  func timeline(for configuration: Intent, in context: Context) async -> Timeline<HomeEntry<Intent>> {
    HomeTimeline.entries(config: configuration)
  }
}

/// Für Widgets ohne Einstellungen.
struct NoWidgetConfig: Sendable {}

struct StaticHomeProvider: TimelineProvider {
  func placeholder(in context: Context) -> HomeEntry<NoWidgetConfig> { HomeTimeline.preview(config: NoWidgetConfig()) }

  func getSnapshot(in context: Context, completion: @escaping (HomeEntry<NoWidgetConfig>) -> Void) {
    completion(
      context.isPreview
        ? HomeTimeline.preview(config: NoWidgetConfig())
        : HomeTimeline.entries(config: NoWidgetConfig()).entries[0])
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry<NoWidgetConfig>>) -> Void) {
    completion(HomeTimeline.entries(config: NoWidgetConfig()))
  }
}

// MARK: - Darstellung (Automatisch, Liquid Glass, Dunkel)

/// Hintergrund der Homescreen-Widgets. Standard folgt dem System (hell/dunkel) wie alle übrigen Widgets.
enum WidgetStyle: String, AppEnum {
  case automatic, liquid, dark

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Darstellung"
  static let caseDisplayRepresentations: [WidgetStyle: DisplayRepresentation] = [
    .automatic: "Automatisch (hell/dunkel)",
    .liquid: "Liquid Glass",
    .dark: "Dunkel",
  ]
}

/// Liquid Glass wie in der App (Clean Liquid Design, `LiquidTheme`): ruhiger Grund mit weichen Farbflächen, darüber
/// eine halb deckende Glasschicht und eine Lichtkante. Deckend gerendert, damit Text auf jedem Hintergrundbild
/// lesbar bleibt; im iOS-Modus „Klar“/„Getönt“ ersetzt das System den Hintergrund ohnehin durch echtes Glas.
struct LiquidWidgetBackground: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    ZStack {
      LinearGradient(
        colors: dark
          ? [Color(red: 0.03, green: 0.04, blue: 0.07), Color(red: 0.01, green: 0.02, blue: 0.04)]
          : [Color(red: 0.95, green: 0.96, blue: 0.98), Color(red: 0.91, green: 0.93, blue: 0.96)],
        startPoint: .top, endPoint: .bottom)
      glow(dark ? Color(red: 0.17, green: 0.42, blue: 1) : Color(red: 0.48, green: 0.72, blue: 1), .topLeading, 0.35)
      glow(dark ? Color(red: 0.48, green: 0.24, blue: 1) : Color(red: 0.76, green: 0.65, blue: 1), .trailing, 0.28)
      glow(
        dark ? Color(red: 0.08, green: 0.78, blue: 0.66) : Color(red: 0.52, green: 0.91, blue: 0.82), .bottomLeading,
        0.22)
      // Glasschicht und Lichtkante (oben hell, unten fast unsichtbar).
      (dark ? Color(red: 0.11, green: 0.12, blue: 0.15) : Color.white).opacity(dark ? 0.55 : 0.5)
      ContainerRelativeShape()
        .strokeBorder(
          LinearGradient(
            colors: [Color.white.opacity(dark ? 0.28 : 0.95), Color.white.opacity(dark ? 0.04 : 0.25)],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          lineWidth: 1)
    }
  }

  private func glow(_ color: Color, _ point: UnitPoint, _ opacity: Double) -> some View {
    RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: point, startRadius: 0, endRadius: 190)
  }
}

/// Dunkle Karte (Stil von Ring-Widgets): fester dunkler Verlauf, Inhalte im dunklen Farbschema.
struct DarkWidgetBackground: View {
  var body: some View {
    LinearGradient(colors: [Color(white: 0.24), Color(white: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
  }
}

/// Hintergrund nach Darstellung; Sperrbildschirm-Größen bleiben beim System-Hintergrund.
private struct WidgetBackgroundModifier: ViewModifier {
  let style: WidgetStyle
  @Environment(\.widgetFamily) private var family

  func body(content: Content) -> some View {
    let accessory = family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    if accessory || style == .automatic {
      content.containerBackground(.fill.tertiary, for: .widget)
    } else if style == .liquid {
      content.containerBackground(for: .widget) { LiquidWidgetBackground() }
    } else {
      content
        .environment(\.colorScheme, .dark)
        .containerBackground(for: .widget) { DarkWidgetBackground() }
    }
  }
}

extension View {
  func widgetBackground(_ style: WidgetStyle) -> some View { modifier(WidgetBackgroundModifier(style: style)) }
}

extension Color {
  /// Farbe je Farbschema (hell kräftiger, damit Kontrast auf hellem Grund reicht).
  static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
    Color(
      uiColor: UIColor { traits in
        let value = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(red: value.0, green: value.1, blue: value.2, alpha: 1)
      })
  }
}

// MARK: - Konfiguration

struct TodayWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Heute"
  static let description = IntentDescription("Vier Anzeigen frei wählbar (klein: die ersten beiden).")

  @Parameter(title: "Anzeige 1", default: .training) var slot1: WidgetTile
  @Parameter(title: "Anzeige 2", default: .calories) var slot2: WidgetTile
  @Parameter(title: "Anzeige 3", default: .bodyBattery) var slot3: WidgetTile
  @Parameter(title: "Anzeige 4", default: .week) var slot4: WidgetTile

  @Parameter(title: "Überschrift", default: .dayStatus) var headerLeft: WidgetTile
  @Parameter(title: "Kopfzeile rechts", default: .streak) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  init() {}

  var slots: [WidgetTile] { [slot1, slot2, slot3, slot4] }
}

enum NutritionWidgetDisplay: String, AppEnum {
  case remaining, eaten, protein, carbs, fat, lastMeal

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Anzeige"
  static let caseDisplayRepresentations: [NutritionWidgetDisplay: DisplayRepresentation] = [
    .remaining: "Verbleibende Kalorien",
    .eaten: "Tageskalorien",
    .protein: "Protein",
    .carbs: "Kohlenhydrate",
    .fat: "Fett",
    .lastMeal: "Letzte Mahlzeit",
  ]
}

struct NutritionWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Ernährung"

  @Parameter(title: "Anzeige", default: .remaining) var display: NutritionWidgetDisplay

  @Parameter(title: "Anzeige 1 (mittel)", default: .calories) var slot1: WidgetTile
  @Parameter(title: "Anzeige 2 (mittel)", default: .protein) var slot2: WidgetTile
  @Parameter(title: "Anzeige 3 (mittel)", default: .addWater) var slot3: WidgetTile
  @Parameter(title: "Anzeige 4 (mittel)", default: .capture) var slot4: WidgetTile
  @Parameter(title: "Kopfzeile rechts", default: .mealStreak) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var slots: [WidgetTile] { [slot1, slot2, slot3, slot4] }
  init() {}
}

struct MealsWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Mahlzeiten"

  @Parameter(title: "Frühstück", default: true) var breakfast: Bool
  @Parameter(title: "Mittagessen", default: true) var lunch: Bool
  @Parameter(title: "Abendessen", default: true) var dinner: Bool
  @Parameter(title: "Snacks", default: true) var snack: Bool
  @Parameter(title: "Kopfzeile rechts", default: .mealStreak) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  /// Gezeigte Mahlzeiten in fester Reihenfolge.
  var categories: Set<MealCategory> {
    var result = Set<MealCategory>()
    if breakfast { result.insert(.breakfast) }
    if lunch { result.insert(.lunch) }
    if dinner { result.insert(.dinner) }
    if snack { result.insert(.snack) }
    return result
  }
  init() {}
}

enum HealthWidgetMetric: String, AppEnum {
  case bodyBattery, sleep, hrv, recovery, restingHeartRate, stress

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wert"
  static let caseDisplayRepresentations: [HealthWidgetMetric: DisplayRepresentation] = [
    .bodyBattery: "Body Battery",
    .sleep: "Schlaf",
    .hrv: "HRV",
    .recovery: "Erholung",
    .restingHeartRate: "Ruhepuls",
    .stress: "Stress",
  ]

  var metric: HealthMetric { HealthMetric(rawValue: rawValue) ?? .bodyBattery }

  /// Seite des Werts in der App (Schlaf-Coach, Body Battery, sonst Gesundheit).
  var route: AppRoute {
    switch self {
    case .sleep: .sleep
    case .bodyBattery: .bodyBattery
    default: .health
    }
  }
}

struct HealthWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Health"

  @Parameter(title: "Wert", default: .bodyBattery) var metric: HealthWidgetMetric

  @Parameter(title: "Kopfzeile rechts", default: .streak) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  init() {}
}

enum GymWidgetFocus: String, AppEnum {
  case next, last, week

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Anzeige"
  static let caseDisplayRepresentations: [GymWidgetFocus: DisplayRepresentation] = [
    .next: "Nächste Einheit",
    .last: "Letzte Einheit",
    .week: "Wochenfortschritt",
  ]
}

struct GymWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Gym"

  @Parameter(title: "Anzeige", default: .next) var focus: GymWidgetFocus

  @Parameter(title: "Anzeige 1 (mittel)", default: .next) var slot1: GymWidgetFocus
  @Parameter(title: "Anzeige 2 (mittel)", default: .last) var slot2: GymWidgetFocus
  @Parameter(title: "Anzeige 3 (mittel)", default: .week) var slot3: GymWidgetFocus
  @Parameter(title: "Kopfzeile rechts", default: .streak) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var slots: [GymWidgetFocus] { [slot1, slot2, slot3] }
  init() {}
}

struct AddWaterIntent: AppIntent {
  static let title: LocalizedStringResource = "250 ml Wasser"
  static let isDiscoverable = false

  @Parameter(title: "Menge", default: 250.0) var milliliters: Double

  init() {}

  init(milliliters: Double) {
    self.milliliters = milliliters
  }

  func perform() async throws -> some IntentResult {
    // Ohne App Group ginge der Eintrag still verloren.
    guard WidgetStore.isAvailable else { throw WaterUnavailable() }
    let amount = milliliters
    WidgetStore.updateQueue { $0.addWater(amount, at: .now) }
    // Der Knopf am Sperrbildschirm gehört zu keinem Widget; iOS lädt sie dann nicht von selbst neu.
    WidgetCenter.shared.reloadAllTimelines()
    return .result()
  }
}

struct WaterUnavailable: Error, CustomLocalizedStringResourceConvertible {
  var localizedStringResource: LocalizedStringResource { "Bitte AIronLudi einmal öffnen." }
}

// MARK: - Widgets

struct TodayHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.today, intent: TodayWidgetIntent.self,
      provider: ConfiguredHomeProvider<TodayWidgetIntent>()
    ) { entry in
      TodayWidgetView(
        display: entry.display, slots: entry.config.slots, headerLeft: entry.config.headerLeft,
        headerRight: entry.config.headerRight)
        .widgetURL(AppRoute.today.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Heute")
    .description("Tagesampel und frei wählbare Anzeigen – antippen öffnet die passende Seite.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct NutritionHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.nutrition, intent: NutritionWidgetIntent.self,
      provider: ConfiguredHomeProvider<NutritionWidgetIntent>()
    ) { entry in
      NutritionWidgetView(
        display: entry.display, choice: entry.config.display, slots: entry.config.slots,
        headerRight: entry.config.headerRight)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Ernährung")
    .description("Kalorien, Protein oder letzte Mahlzeit – mittelgroß mit Wasser-Knopf.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

/// Mahlzeiten wie bei gängigen Ernährungs-Apps: je Mahlzeit ein Ring (gegessen gegen Richtwert) und „+“, das die App
/// direkt beim Erfassen dieser Mahlzeit öffnet. Auf dem Sperrbildschirm kompakt (Tippen öffnet das Erfassen).
struct MealsHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.meals, intent: MealsWidgetIntent.self,
      provider: ConfiguredHomeProvider<MealsWidgetIntent>()
    ) { entry in
      MealsWidgetView(
        display: entry.display, categories: entry.config.categories, headerRight: entry.config.headerRight)
        .widgetURL(AppRoute.logMeal.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Mahlzeiten")
    .description("Kalorien je Mahlzeit mit „+“ zum Eintragen – auch für den Sperrbildschirm.")
    .supportedFamilies([.systemMedium, .accessoryRectangular, .accessoryCircular])
  }
}

struct HealthHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.health, intent: HealthWidgetIntent.self,
      provider: ConfiguredHomeProvider<HealthWidgetIntent>()
    ) { entry in
      HealthWidgetView(
        display: entry.display, metric: entry.config.metric.metric, headerRight: entry.config.headerRight)
        .widgetURL(entry.config.metric.route.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Health")
    .description("Body Battery, Schlaf, HRV, Erholung, Ruhepuls oder Stress der letzten Nacht.")
    .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct GymHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.gym, intent: GymWidgetIntent.self, provider: ConfiguredHomeProvider<GymWidgetIntent>()
    ) { entry in
      GymWidgetView(
        display: entry.display, focus: entry.config.focus, slots: entry.config.slots,
        headerRight: entry.config.headerRight)
        // „Nächstes Training“ startet bzw. öffnet die Einheit direkt; sonst der Gym-Bereich.
        .widgetURL(entry.config.focus == .next ? AppRoute.startWorkout.url : AppRoute.gym.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Gym")
    .description("Nächste Einheit, letzte Einheit oder Wochenfortschritt.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

// MARK: - Ansichten

/// Ohne Stand: kurz erklären statt leerer Zahlen.
private struct NoDataView: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Image(systemName: "arrow.up.forward.app").font(.title3)
      Text(WidgetStore.isAvailable ? tr("AIronLudi einmal öffnen") : tr("Widget-Daten nicht verfügbar"))
        .font(.caption.bold())
      if !WidgetStore.isAvailable {
        Text(tr("Die App-Gruppe fehlt (Installation über SideStore prüfen).")).font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

enum Style {
  static func color(_ level: RecoveryLevel?) -> Color {
    switch level {
    case .normal?: .green
    case .locker?: .orange
    case .pause?: .red
    case nil: .gray
    }
  }

  static func color(_ status: MorningReport.Status) -> Color {
    switch status {
    case .good: .green
    case .normal: .blue
    case .attention: .orange
    case .missing: .gray
    }
  }

  static func label(_ status: MorningReport.Status) -> String {
    switch status {
    case .good: tr("gut")
    case .normal: tr("üblich")
    case .attention: tr("auffällig")
    case .missing: tr("fehlt")
    }
  }

  /// Farbe der Ringe und Plaketten.
  static let accent = Color.blue

  /// Flamme der Serie.
  static let flame = Color(red: 1, green: 0.27, blue: 0.23)

  static func kcal(_ value: Double) -> String { "\(Int(value.rounded()))" }
  static func grams(_ value: Double) -> String { "\(Int(value.rounded())) g" }
  static func water(_ milliliters: Double, fluidOunces: Bool) -> String {
    "\(waterNumber(milliliters, fluidOunces: fluidOunces)) \(fluidOunces ? "fl oz" : "l")"
  }
  static func waterNumber(_ milliliters: Double, fluidOunces: Bool) -> String {
    fluidOunces ? GermanFormat.grouped(milliliters / 29.5735295625) : GermanFormat.decimal(milliliters / 1_000)
  }
}

// MARK: - Kacheln (frei wählbare Anzeigen)

/// Anzeigen, die in den Widgets frei belegt werden können. Jede Kachel kennt ihr Ziel in der App: Antippen öffnet
/// direkt die passende Seite (Erfassen, Gym, Trainingsplan, Gesundheit …) statt „Heute“.
enum WidgetTile: String, AppEnum, CaseIterable {
  case training, gym, calories, protein, water, week, bodyBattery, recovery, strain, sleep, hrv, steps, stress
  case activeCalories, heartRate, streak, mealStreak, restingHeartRate
  case carbs, fat
  /// Tage bis zum nächsten Wettkampf.
  case race
  /// Tagesampel mit Empfehlung („Locker / verkürzt“) – Standard der Überschrift im Heute-Widget.
  case dayStatus
  /// „+250 ml Wasser“ als Knopf (wie im Ernährungs-Widget) bzw. „Mahlzeit erfassen“ als Verknüpfung.
  case addWater, capture
  /// Platz leer lassen (Anzeige ausblenden).
  case hidden

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Anzeige"
  static let caseDisplayRepresentations: [WidgetTile: DisplayRepresentation] = [
    .training: "Training heute",
    .gym: "Gym (nächste Einheit)",
    .calories: "Kalorien übrig",
    .protein: "Protein",
    .water: "Wasser",
    .week: "Woche",
    .bodyBattery: "Body Battery",
    .recovery: "Erholung",
    .strain: "Belastung",
    .sleep: "Schlaf",
    .hrv: "HRV",
    .steps: "Schritte",
    .stress: "Stress",
    .activeCalories: "Aktivkalorien",
    .heartRate: "Ø Puls heute",
    .streak: "Serie",
    .mealStreak: "Mahlzeiten-Serie",
    .restingHeartRate: "Ruhepuls",
    .carbs: "Kohlenhydrate",
    .fat: "Fett",
    .race: "Wettkampf (Countdown)",
    .dayStatus: "Tagesampel (Empfehlung)",
    .addWater: "Wasser +250 ml (Knopf)",
    .capture: "Mahlzeit erfassen",
    .hidden: "Leer (ausblenden)",
  ]

  /// Kurzer Titel unter dem Ring bzw. über dem Wert.
  var title: String {
    switch self {
    case .training: "Training"
    case .gym: "Gym"
    case .calories: tr("Kalorien")
    case .protein: "Protein"
    case .water: tr("Wasser")
    case .week: tr("Woche")
    case .bodyBattery: "Battery"
    case .recovery: tr("Erholung")
    case .strain: tr("Belastung")
    case .sleep: tr("Schlaf")
    case .hrv: "HRV"
    case .steps: tr("Schritte")
    case .stress: "Stress"
    // Nicht „Kalorien“: So heißt schon die Kachel der übrigen Kalorien.
    case .activeCalories: tr("Aktiv")
    case .heartRate: tr("Ø Puls")
    case .streak: tr("Serie")
    case .mealStreak: tr("Mahlzeiten")
    case .restingHeartRate: tr("Ruhepuls")
    case .carbs: tr("KH")
    case .fat: tr("Fett")
    case .race: tr("Wettkampf")
    case .dayStatus: tr("Heute")
    case .addWater: tr("Wasser")
    case .capture: tr("Erfassen")
    case .hidden: ""
    }
  }

  /// Ziel in der App.
  var route: AppRoute {
    switch self {
    case .training: .plan
    case .gym: .startWorkout
    case .calories: .logMeal
    case .protein, .water, .carbs, .fat: .nutrition
    case .race: .plan
    case .week: .week
    case .bodyBattery: .bodyBattery
    case .recovery, .hrv, .steps, .stress, .heartRate, .restingHeartRate: .health
    case .dayStatus: .today
    case .strain, .activeCalories: .today
    case .sleep: .sleep
    case .streak, .hidden: .today
    case .mealStreak, .addWater: .nutrition
    case .capture: .logMeal
    }
  }

  /// Wert für die Anzeige; ohne Daten „–“ und ausgegraut, das Ziel bleibt.
  func value(in display: WidgetSnapshot.Display) -> TileValue {
    let snapshot = display.snapshot
    let vitals = snapshot.vitals
    let health = display.healthIsOld ? nil : snapshot.health(self.healthMetric ?? .bodyBattery)
    var tile = TileValue(
      symbol: symbol, title: title, value: "–", short: "–", fraction: nil, tint: Style.accent, active: false,
      route: route, isBar: WidgetEdition.showsBar(self))
    switch self {
    case .training:
      let today = snapshot.today
      let done = today.sessions.filter(\.done).count
      let total = today.sessions.count
      let next = today.nextSession
      tile.symbol = next?.symbol ?? (total > 0 ? "checkmark" : "moon.zzz.fill")
      tile.fraction = total > 0 ? Double(done) / Double(total) : nil
      tile.badge = total > 0 && next == nil ? .check : .hidden
      tile.value = next?.title ?? (total > 0 ? tr("erledigt") : tr("frei"))
      tile.short = total > 0 ? "\(done)/\(total)" : tr("frei")
      tile.active = total > 0
    case .gym:
      guard let gym = snapshot.gym else { break }
      tile.badge = .play
      tile.value = gym.running ? (gym.runningTitle ?? tr("läuft")) : (gym.next ?? tr("starten"))
      tile.short = gym.weekPlanned.map { "\(gym.weekDone)/\($0)" } ?? "\(gym.weekDone)"
      if let planned = gym.weekPlanned, planned > 0 { tile.fraction = min(Double(gym.weekDone) / Double(planned), 1) }
      tile.active = true
    case .calories:
      guard let nutrition = snapshot.nutrition else { break }
      tile.emoji = "🍽️"
      tile.fraction = nutrition.kcalFraction
      if let remaining = nutrition.kcalRemaining {
        tile.value = remaining >= 0 ? tr("{0} übrig", Style.kcal(remaining)) : tr("{0} drüber", Style.kcal(-remaining))
        tile.short = Style.kcal(abs(remaining))
      } else {
        tile.value = "\(Style.kcal(nutrition.kcal)) kcal"
        tile.short = Style.kcal(nutrition.kcal)
      }
      tile.active = true
    case .protein:
      guard let nutrition = snapshot.nutrition else { break }
      tile.emoji = "💪"
      tile.fraction = nutrition.proteinFraction
      tile.value = Style.grams(nutrition.protein)
      tile.short = "\(Int(nutrition.protein.rounded()))"
      tile.active = nutrition.protein > 0
    case .carbs:
      guard let nutrition = snapshot.nutrition, let carbs = nutrition.carbs else { break }
      tile.emoji = "🍞"
      tile.fraction = nutrition.carbsFraction
      tile.value = Style.grams(carbs)
      tile.short = "\(Int(carbs.rounded()))"
      tile.active = carbs > 0
    case .fat:
      guard let nutrition = snapshot.nutrition, let fat = nutrition.fat else { break }
      tile.emoji = "🥑"
      tile.fraction = nutrition.fatFraction
      tile.value = Style.grams(fat)
      tile.short = "\(Int(fat.rounded()))"
      tile.active = fat > 0
    case .race:
      guard let race = snapshot.races?.first else { break }
      let days = display.day.days(until: race.day)
      tile.fraction = 1
      tile.value = RaceText.countdown(days)
      tile.short = days == 0 ? tr("heute") : "\(days)"
      tile.active = true
    case .water:
      guard let nutrition = snapshot.nutrition else { break }
      tile.emoji = "💧"
      tile.fraction = nutrition.waterFraction
      tile.value = Style.water(nutrition.waterMilliliters, fluidOunces: snapshot.showsFluidOunces)
      tile.short = Style.waterNumber(nutrition.waterMilliliters, fluidOunces: snapshot.showsFluidOunces)
      tile.active = nutrition.waterMilliliters > 0
    case .week:
      let today = snapshot.today
      guard let week = today.week else { break }
      tile.fraction = today.weekFraction
      tile.value = String(week.split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces)
      tile.short = tile.value.split(separator: " ").first.map(String.init) ?? tile.value
      tile.active = true
    case .bodyBattery:
      guard let health, let gauge = health.gauge else { break }
      tile.fraction = gauge / 100
      tile.value = "\(Int(gauge.rounded()))"
      tile.short = tile.value
      tile.tint = Style.color(health.status)
      tile.active = true
    case .recovery:
      guard let vitals else { break }
      tile.fraction = vitals.recoveryFraction
      tile.value = vitals.recovery
      tile.short = vitals.recovery
      tile.tint = RingStyle.color(vitals.recoveryStatus)
      tile.active = vitals.recovery != "–"
    case .strain:
      guard let vitals else { break }
      tile.fraction = vitals.strainFraction
      tile.value = vitals.strain
      tile.short = vitals.strain
      tile.tint = RingStyle.strain
      tile.active = true
    case .sleep:
      if let sleep = vitals?.sleep, sleep != "–" {
        tile.fraction = vitals?.sleepFraction
        tile.value = sleep
      } else if let value = health?.value {
        tile.fraction = 1
        tile.value = value
      } else {
        break
      }
      tile.short = tile.value
      tile.tint = RingStyle.sleep
      tile.active = true
    case .hrv:
      guard let hrv = vitals?.hrv else { break }
      tile.fraction = 1
      tile.value = "\(Int(hrv.rounded())) ms"
      tile.short = "\(Int(hrv.rounded()))"
      tile.tint = health.map { Style.color($0.status) } ?? Style.accent
      tile.active = true
    case .steps:
      guard let steps = vitals?.steps else { break }
      tile.fraction = min(steps / WidgetSnapshot.Vitals.stepGoal, 1)
      tile.value = GermanFormat.grouped(steps)
      tile.short = tile.value
      tile.tint = LockStyle.steps
      tile.active = true
    case .stress:
      guard let stress = vitals?.stress else { break }
      tile.fraction = min(max(stress / 100, 0), 1)
      tile.value = "\(Int(stress.rounded()))"
      tile.short = tile.value
      tile.tint = LockStyle.stress
      tile.active = true
    case .activeCalories:
      guard let kcal = vitals?.activeKilocalories else { break }
      tile.fraction = 1
      tile.value = "\(GermanFormat.grouped(kcal)) kcal"
      tile.short = GermanFormat.grouped(kcal)
      tile.tint = LockStyle.kcal
      tile.active = true
    case .heartRate:
      guard let pulse = vitals?.averageHeartRate else { break }
      tile.fraction = 1
      tile.value = "\(Int(pulse.rounded())) bpm"
      tile.short = "\(Int(pulse.rounded()))"
      tile.tint = LockStyle.heart
      tile.active = true
    case .streak, .mealStreak:
      guard let streak = self == .streak ? snapshot.streak : snapshot.mealStreak, streak.days > 0 else { break }
      tile.value = streak.days == 1 ? tr("1 Tag") : tr("{0} Tage", streak.days)
      tile.short = "\(streak.days)"
      tile.fraction = 1
      tile.tint = streak.activeToday ? RingStyle.flame : .secondary
      tile.active = true
    case .restingHeartRate:
      guard let health, let text = health.value else { break }
      tile.fraction = 1
      tile.value = text
      tile.short = text.split(separator: " ").first.map(String.init) ?? text
      tile.tint = Style.color(health.status)
      tile.active = true
    case .dayStatus:
      tile.value = snapshot.today.headline
      tile.short = snapshot.today.headline
      tile.tint = Style.color(snapshot.today.level)
      tile.fraction = 1
      tile.active = true
    case .addWater:
      guard let nutrition = snapshot.nutrition else { break }
      tile.emoji = "💧"
      tile.badge = .plus
      tile.fraction = nutrition.waterFraction
      tile.value = Style.water(nutrition.waterMilliliters, fluidOunces: snapshot.showsFluidOunces)
      tile.short = Style.waterNumber(nutrition.waterMilliliters, fluidOunces: snapshot.showsFluidOunces)
      tile.active = true
    case .capture:
      tile.badge = .plus
      tile.value = tr("Foto, Text")
      tile.short = "+"
      tile.active = true
    case .hidden:
      tile.value = ""
      tile.short = ""
    }
    return tile
  }

  /// Gesundheitswert des Morgenberichts zur Kachel (für Einordnung und Ersatzwerte).
  private var healthMetric: HealthMetric? {
    switch self {
    case .bodyBattery: .bodyBattery
    case .sleep: .sleep
    case .hrv: .hrv
    case .recovery: .recovery
    case .stress: .stress
    case .restingHeartRate: .restingHeartRate
    default: nil
    }
  }

  var symbol: String {
    switch self {
    case .training: "figure.run"
    case .gym: "dumbbell.fill"
    case .calories: "fork.knife"
    case .protein: "bolt.fill"
    case .water: "drop.fill"
    case .week: "calendar"
    case .bodyBattery: "bolt.fill"
    case .recovery: "arrow.clockwise.heart"
    case .strain: "figure.strengthtraining.traditional"
    case .sleep: "moon.fill"
    case .hrv: "waveform.path.ecg"
    case .steps: "shoeprints.fill"
    case .stress: "gauge.with.needle"
    case .activeCalories: "flame.fill"
    case .heartRate: "heart.fill"
    case .streak, .mealStreak: "flame.fill"
    case .restingHeartRate: "heart.circle.fill"
    case .carbs: "leaf.fill"
    case .fat: "drop.halffull"
    case .race: "flag.checkered"
    case .dayStatus: "circle.fill"
    case .addWater: "drop.fill"
    case .capture: "camera.fill"
    case .hidden: "circle.dashed"
    }
  }
}

/// Fertiger Wert einer Kachel.
struct TileValue {
  var symbol: String
  var emoji: String?
  var title: String
  /// Text unter dem Titel („2687 übrig“).
  var value: String
  /// Kurzer Wert für Ringe und Sperrbildschirm („2687“).
  var short: String
  var fraction: Double?
  var tint: Color
  var badge: RingTile.Badge = .hidden
  var active: Bool
  var route: AppRoute
  var isBar = false

  func showing(_ value: String) -> TileValue {
    var copy = self
    copy.value = value
    return copy
  }
}

/// Kachel an ihrem Platz: „Wasser +250 ml“ ist ein Knopf (läuft im Widget), sonst öffnet Antippen die Seite der
/// Anzeige (mittelgroß; kleine Widgets haben unter iOS nur ein Ziel).
struct TileCell: View {
  let tile: WidgetTile
  let display: WidgetSnapshot.Display
  var size: CGFloat = 46
  var links = true

  var body: some View {
    let value = tile.value(in: display)
    if tile == .addWater, WidgetStore.isAvailable {
      let fluidOunces = display.snapshot.showsFluidOunces
      Button(intent: AddWaterIntent(milliliters: fluidOunces ? 237 : 250)) {
        TileView(value: fluidOunces ? value.showing("+8 fl oz") : value, size: size)
      }
        .buttonStyle(.plain)
        .accessibilityLabel(
          fluidOunces ? tr("8 Flüssigunzen Wasser eintragen") : tr("250 Milliliter Wasser eintragen"))
    } else if links {
      Link(destination: value.route.url) { TileView(value: value, size: size) }
    } else {
      TileView(value: value, size: size)
    }
  }
}

/// Rechts in der Kopfzeile: Serie (Standard), Mahlzeiten-Serie, jede andere Anzeige oder nichts.
struct HeaderCorner {
  let streak: WidgetSnapshot.Streak?
  let value: TileValue?

  init(_ tile: WidgetTile, display: WidgetSnapshot.Display) {
    switch tile {
    case .streak:
      streak = display.snapshot.streak
      value = nil
    case .mealStreak:
      streak = display.snapshot.mealStreak
      value = nil
    case .hidden:
      streak = nil
      value = nil
    default:
      streak = nil
      let value = tile.value(in: display)
      self.value = value.active ? value : nil
    }
  }
}

/// Kachel im Stil der Heute-Widgets: Ring mit Symbol, darunter Titel und Wert.
struct TileView: View {
  let value: TileValue
  var size: CGFloat = 46

  var body: some View {
    RingTile(
      emoji: value.emoji, symbol: value.symbol, fraction: value.fraction, badge: value.badge, title: value.title,
      value: value.value, active: value.active, tint: value.tint, size: size, isBar: value.isBar)
  }
}

// MARK: - Bausteine im gemeinsamen Stil

/// Kopfzeile aller Widgets: kurzer Satz links, Serie mit Flamme rechts.
struct WidgetHeader: View {
  let title: String
  let streak: WidgetSnapshot.Streak?
  var dot: Color?
  /// Frei gewählte Anzeige rechts statt der Serie (`HeaderCorner`).
  var corner: TileValue?

  init(title: String, streak: WidgetSnapshot.Streak?, dot: Color? = nil) {
    self.title = title
    self.streak = streak
    self.dot = dot
  }

  init(title: String, corner: HeaderCorner, dot: Color? = nil) {
    self.title = title
    self.streak = corner.streak
    self.corner = corner.value
    self.dot = dot
  }

  var body: some View {
    HStack(spacing: 6) {
      if let dot { Circle().fill(dot).frame(width: 9, height: 9) }
      Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
      Spacer(minLength: 4)
      if let corner {
        Link(destination: corner.route.url) {
          HStack(spacing: 3) {
            Image(systemName: corner.symbol).foregroundStyle(corner.tint)
            Text(corner.short).fontWeight(.heavy).monospacedDigit()
          }
          .font(.subheadline)
        }
        .accessibilityLabel("\(corner.title) \(corner.value)")
      } else if let streak, streak.days > 0 {
        HStack(spacing: 3) {
          Image(systemName: "flame.fill")
          Text("\(streak.days)").fontWeight(.heavy).monospacedDigit()
        }
        .font(.subheadline)
        .foregroundStyle(streak.activeToday ? Style.flame : Color.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Serie: {0} Tage", streak.days))
      }
    }
  }
}

/// Kachel: Fortschrittsring mit Symbol in der Mitte, Plakette unten rechts, darunter Titel und Wert.
struct RingTile: View {
  enum Badge { case hidden, plus, check, play }

  var emoji: String?
  var symbol: String?
  var fraction: Double?
  var badge: Badge = .hidden
  let title: String
  let value: String
  /// Ausgegraut, solange nichts erfasst ist.
  var active = true
  var tint: Color = Style.accent
  var size: CGFloat = 46
  var isBar = false

  private var badgeSymbol: String {
    switch badge {
    case .plus: "plus"
    case .check: "checkmark"
    case .play: "play.fill"
    case .hidden: ""
    }
  }

  var body: some View {
    if isBar { barTile } else { ringTile }
  }

  private var barTile: some View {
    VStack(spacing: 3) {
      VStack(spacing: 5) {
        RingValueText(text: value, size: size * 0.42)
        ValueBar(fraction: fraction ?? 0, color: tint).frame(height: 8)
      }
      .frame(height: size)
      Text(title).font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
    }
    .foregroundStyle(active ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title): \(value)")
  }

  private var ringTile: some View {
    VStack(spacing: 3) {
      ZStack(alignment: .bottomTrailing) {
        ZStack {
          Circle().stroke(Color.primary.opacity(0.12), lineWidth: size * 0.11)
          Circle().trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
            .stroke(tint, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
            .rotationEffect(.degrees(-90))
          if let emoji {
            Text(emoji).font(.system(size: size * 0.42))
          } else if let symbol {
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .semibold))
          }
        }
        .frame(width: size, height: size)
        if badge != .hidden {
          Image(systemName: badgeSymbol)
            .font(.system(size: size * 0.2, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size * 0.4, height: size * 0.4)
            .background(Style.accent, in: Circle())
            .offset(x: size * 0.1, y: size * 0.1)
        }
      }
      Text(title).font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(active ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
      Text(value).font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(active ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title): \(value)")
  }
}

// MARK: - Bausteine für den Sperrbildschirm (einfarbig)

/// Kopfzeile auf dem Sperrbildschirm: kurzer Text links, Serie mit Flamme rechts.
private struct LockHeader: View {
  let title: String
  let streak: WidgetSnapshot.Streak?

  var body: some View {
    HStack(spacing: 2) {
      Text(title).lineLimit(1).minimumScaleFactor(0.7)
      Spacer(minLength: 2)
      if let streak, streak.days > 0 {
        Image(systemName: streak.activeToday ? "flame.fill" : "flame")
        Text("\(streak.days)").fontWeight(.heavy).monospacedDigit()
      }
    }
    .font(.system(size: 10, weight: .semibold))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(streak.map { tr("{0}, Serie: {1} Tage", title, $0.days) } ?? title)
  }
}

/// Ring mit Symbol und optionaler Plakette; iOS zeichnet ihn auf dem Sperrbildschirm einfarbig.
private struct LockRing: View {
  let symbol: String
  var fraction: Double?
  /// SF-Symbol der Plakette unten rechts, z. B. `plus.circle.fill`.
  var badge: String?
  var size: CGFloat = 28

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      ZStack {
        Circle().stroke(Color.primary.opacity(0.25), lineWidth: size * 0.11)
        Circle().trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
          .stroke(Color.primary, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold))
      }
      .frame(width: size, height: size)
      if let badge {
        Image(systemName: badge).font(.system(size: size * 0.4, weight: .bold))
          .offset(x: size * 0.14, y: size * 0.1)
      }
    }
  }
}

/// Kachel auf dem Sperrbildschirm: Ring, darunter Titel und Wert.
private struct LockTile: View {
  let symbol: String
  var fraction: Double?
  var badge: String?
  let title: String
  let value: String
  var active = true
  var isBar = false

  var body: some View {
    VStack(spacing: 1) {
      if isBar {
        VStack(spacing: 3) {
          Text(value).font(.system(size: 15, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
          LockBar(fraction: fraction)
        }
        .frame(height: 28)
        .padding(.horizontal, 3)
      } else {
        LockRing(symbol: symbol, fraction: fraction, badge: badge)
      }
      Text(title).font(.system(size: 9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
      if !isBar {
        Text(value).font(.system(size: 9)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
      }
    }
    .frame(maxWidth: .infinity)
    .opacity(active ? 1 : 0.75)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title): \(value)")
  }
}

/// Rundes Sperrbildschirm-Widget: Ring über die ganze Fläche, innen Symbol und Wert.
private struct LockCircle: View {
  let symbol: String
  var fraction: Double?
  let value: String
  var showsArc = true

  var body: some View {
    ZStack {
      if showsArc {
        Circle().stroke(Color.primary.opacity(0.25), lineWidth: 5)
        Circle().trim(from: 0, to: min(max(fraction ?? 0, 0), 1))
          .stroke(Color.primary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }
      VStack(spacing: 0) {
        Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
        Text(value).font(.system(size: 14, weight: .bold)).monospacedDigit().lineLimit(1)
          .minimumScaleFactor(0.5)
      }
      .padding(.horizontal, 8)
    }
    .padding(2.5)
    .widgetAccentable()
  }
}

/// Rechteckiges Sperrbildschirm-Widget mit einem Ring links und drei Zeilen rechts.
private struct LockRow: View {
  let symbol: String
  var fraction: Double?
  var badge: String?
  let title: String
  let value: String
  let detail: String
  let streak: WidgetSnapshot.Streak?
  var isBar = false

  var body: some View {
    VStack(spacing: 3) {
      LockHeader(title: title, streak: streak)
      if isBar { barContent } else { ringContent }
    }
    .widgetAccentable()
  }

  private var barContent: some View {
    VStack(spacing: 4) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(value).font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        Spacer(minLength: 0)
        Text(detail).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
      }
      LockBar(fraction: fraction, height: 8)
    }
  }

  private var ringContent: some View {
    HStack(spacing: 8) {
      LockRing(symbol: symbol, fraction: fraction, badge: badge, size: 34)
      VStack(alignment: .leading, spacing: 0) {
        Text(value).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        Text(detail).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
      }
      Spacer(minLength: 0)
    }
  }
}

private struct LockBar: View {
  let fraction: Double?
  var height: CGFloat = 6

  var body: some View {
    ValueBar(fraction: fraction ?? 0, color: .primary, track: Color.primary.opacity(0.25)).frame(height: height)
  }
}

struct TodayWidgetView: View {
  let display: WidgetSnapshot.Display?
  var slots: [WidgetTile] = [.training, .calories, .bodyBattery, .week]
  var headerLeft: WidgetTile = .dayStatus
  var headerRight: WidgetTile = .streak
  @Environment(\.widgetFamily) private var family

  /// Überschrift: Tagesampel (Standard), eine andere Anzeige („Erholung 77 %“) oder nichts.
  private func heading(_ display: WidgetSnapshot.Display) -> (text: String, dot: Color?) {
    switch headerLeft {
    case .hidden: return ("", nil)
    case .dayStatus: return (display.snapshot.today.headline, Style.color(display.snapshot.today.level))
    default:
      let value = headerLeft.value(in: display)
      return ("\(headerLeft.title) \(value.value)", value.active ? value.tint : nil)
    }
  }

  var body: some View {
    if let display {
      let headline = heading(display)
      VStack(alignment: .leading, spacing: 8) {
        WidgetHeader(
          title: family == .systemSmall ? (headerLeft == .hidden ? "" : tr("Heute")) : headline.text,
          corner: HeaderCorner(headerRight, display: display), dot: headline.dot)
        if family == .systemSmall, !headline.text.isEmpty {
          Text(headline.text).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
        }
        if family == .systemSmall {
          Spacer(minLength: 0)
          // Kleine Widgets haben nur ein Ziel (iOS): Antippen öffnet „Heute“.
          HStack(alignment: .top, spacing: 0) {
            ForEach(Array(slots.filter { $0 != .hidden }.prefix(2).enumerated()), id: \.offset) { _, tile in
              TileCell(tile: tile, display: display, size: 40, links: false)
            }
          }
        } else {
          Spacer(minLength: 0)
          HStack(alignment: .top, spacing: 0) {
            ForEach(Array(slots.filter { $0 != .hidden }.enumerated()), id: \.offset) { _, tile in
              TileCell(tile: tile, display: display, size: 46)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      NoDataView()
    }
  }
}

struct MealsWidgetView: View {
  let display: WidgetSnapshot.Display?
  var categories: Set<MealCategory> = [.breakfast, .lunch, .dinner, .snack]
  var headerRight: WidgetTile = .mealStreak
  @Environment(\.widgetFamily) private var family

  private static func symbol(_ category: MealCategory) -> String {
    switch category {
    case .breakfast: "cup.and.saucer.fill"
    case .lunch: "fork.knife"
    case .dinner: "moon.stars.fill"
    case .snack, .other: "carrot.fill"
    }
  }

  static func emoji(_ category: MealCategory) -> String {
    switch category {
    case .breakfast: "☕️"
    case .lunch: "🍲"
    case .dinner: "🥗"
    case .snack, .other: "🍎"
    }
  }

  private static func short(_ category: MealCategory) -> String {
    switch category {
    case .breakfast: tr("Früh")
    case .lunch: tr("Mittag")
    case .dinner: tr("Abend")
    case .snack, .other: "Snack"
    }
  }

  var body: some View {
    if let display, let nutrition = display.snapshot.nutrition {
      let snapshot = display.snapshot
      // Nur die gewählten Mahlzeiten (alle aus: alle zeigen, damit das Widget nicht leer ist).
      let all = nutrition.meals ?? MealSplit.order.map { WidgetSnapshot.MealPart(category: $0, kcal: 0, target: nil) }
      let chosen = all.filter { categories.contains($0.category) }
      let parts = chosen.isEmpty ? all : chosen
      switch family {
      case .accessoryRectangular: rectangular(parts, streak: snapshot.mealStreak)
      case .accessoryCircular: circular(nutrition)
      default:
        medium(
          parts, title: MealHeadline.text(snapshot, hour: Calendar.current.component(.hour, from: .now)),
          corner: HeaderCorner(headerRight, display: display))
      }
    } else {
      NoDataView()
    }
  }

  /// Je Mahlzeit ein Ring mit „+“ (oder Haken, sobald etwas eingetragen ist); Tippen öffnet das Erfassen dieser
  /// Mahlzeit. Snacks stehen abgesetzt rechts.
  private func medium(
    _ parts: [WidgetSnapshot.MealPart], title: String, corner: HeaderCorner
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      WidgetHeader(title: title, corner: corner)
      Spacer(minLength: 0)
      HStack(alignment: .top, spacing: 0) {
        ForEach(parts) { part in
          if part.category == .snack, parts.count > 1 {
            Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 70)
          }
          Link(destination: AppRoute.logMealURL(part.category)) {
            RingTile(
              emoji: Self.emoji(part.category), fraction: part.fraction, badge: part.kcal > 0 ? .check : .plus,
              title: part.category.label, value: "\(Style.kcal(part.kcal)) kcal", active: part.kcal > 0)
          }
          .accessibilityLabel(tr("{0} eintragen, bisher {1} kcal", part.category.label, Style.kcal(part.kcal)))
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  /// Sperrbildschirm im selben Aufbau wie auf dem Homescreen: Serie oben, je Mahlzeit ein Ring mit Symbol und „+“
  /// bzw. Haken. iOS zeichnet Sperrbildschirm-Widgets einfarbig, deshalb Symbole statt farbiger Emojis. Tippen
  /// öffnet das Erfassen.
  private func rectangular(_ parts: [WidgetSnapshot.MealPart], streak: WidgetSnapshot.Streak?) -> some View {
    VStack(spacing: 2) {
      if let streak, streak.days > 0 {
        LockHeader(
          title: streak.isRunning ? tr("Weiter so!") : streak.activeToday ? tr("Guter Start") : tr("Heute eintragen"),
          streak: streak)
      }
      HStack(alignment: .top, spacing: 0) {
        ForEach(parts) { part in
          LockTile(
            symbol: Self.symbol(part.category), fraction: part.fraction,
            badge: part.kcal > 0 ? "checkmark.circle.fill" : "plus.circle.fill", title: Self.short(part.category),
            value: Style.kcal(part.kcal), active: part.kcal > 0)
        }
      }
    }
    .widgetAccentable()
  }

  private func circular(_ nutrition: WidgetSnapshot.Nutrition) -> some View {
    LockCircle(
      symbol: "plus", fraction: nutrition.kcalFraction, value: Style.kcal(nutrition.kcalRemaining ?? nutrition.kcal))
  }
}

struct NutritionWidgetView: View {
  let display: WidgetSnapshot.Display?
  let choice: NutritionWidgetDisplay
  var slots: [WidgetTile] = [.calories, .protein, .addWater, .capture]
  var headerRight: WidgetTile = .mealStreak
  @Environment(\.widgetFamily) private var family

  var body: some View {
    Group {
      if let display, let nutrition = display.snapshot.nutrition {
        let snapshot = display.snapshot
        let corner = HeaderCorner(headerRight, display: display)
        switch family {
        case .accessoryCircular: circular(nutrition)
        case .accessoryRectangular: rectangular(display, title: headline(nutrition), streak: snapshot.mealStreak)
        case .accessoryInline: Text(headline(nutrition))
        case .systemMedium: medium(display, title: headline(nutrition), corner: corner)
        default: small(nutrition, corner: corner)
        }
      } else {
        NoDataView()
      }
    }
    // Mittelgroß führt jede Kachel selbst; sonst (ein Ziel) direkt ins Erfassen.
    .widgetURL(family == .systemMedium ? AppRoute.nutrition.url : AppRoute.logMeal.url)
  }

  private func headline(_ nutrition: WidgetSnapshot.Nutrition) -> String {
    switch choice {
    case .remaining:
      nutrition.kcalRemaining.map { $0 >= 0 ? tr("{0} kcal übrig", Style.kcal($0)) : tr("{0} kcal drüber", Style.kcal(-$0)) }
        ?? "\(Style.kcal(nutrition.kcal)) kcal"
    case .eaten:
      nutrition.kcalTarget.map { "\(Style.kcal(nutrition.kcal)) / \(Style.kcal($0)) kcal" }
        ?? "\(Style.kcal(nutrition.kcal)) kcal"
    case .protein:
      nutrition.proteinTarget.map { "Protein \(Style.grams(nutrition.protein)) / \(Style.grams($0))" }
        ?? "Protein \(Style.grams(nutrition.protein))"
    case .carbs: Self.macro(tr("KH"), nutrition.carbs, nutrition.carbsTarget)
    case .fat: Self.macro(tr("Fett"), nutrition.fat, nutrition.fatTarget)
    case .lastMeal:
      nutrition.lastMeal.map { "\($0.title) · \($0.at.formatted(date: .omitted, time: .shortened))" }
        ?? tr("Noch keine Mahlzeit")
    }
  }

  private func fraction(_ nutrition: WidgetSnapshot.Nutrition) -> Double? {
    switch choice {
    case .protein: nutrition.proteinFraction
    case .carbs: nutrition.carbsFraction
    case .fat: nutrition.fatFraction
    default: nutrition.kcalFraction
    }
  }

  /// „KH 180 g / 310 g“; ältere Stände kennen den Wert nicht.
  private static func macro(_ name: String, _ value: Double?, _ target: Double?) -> String {
    guard let value else { return "\(name) –" }
    return target.map { "\(name) \(Style.grams(value)) / \(Style.grams($0))" } ?? "\(name) \(Style.grams(value))"
  }

  /// Emoji, Titel, Symbol und kurzer Wert der gewählten Anzeige.
  private func parts(_ nutrition: WidgetSnapshot.Nutrition) -> (
    emoji: String, title: String, symbol: String, value: String
  ) {
    func short(_ grams: Double?) -> String { grams.map { "\(Int($0.rounded()))" } ?? "–" }
    switch choice {
    case .protein: return ("💪", "Protein", "bolt.fill", short(nutrition.protein))
    case .carbs: return ("🍞", tr("Kohlenhydrate"), "leaf.fill", short(nutrition.carbs))
    case .fat: return ("🥑", tr("Fett"), "drop.halffull", short(nutrition.fat))
    default: return ("🍽️", tr("Kalorien"), "fork.knife", Style.kcal(nutrition.kcalRemaining ?? nutrition.kcal))
    }
  }

  /// Ein großer Ring für den gewählten Wert.
  private func small(_ nutrition: WidgetSnapshot.Nutrition, corner: HeaderCorner) -> some View {
    VStack(spacing: 6) {
      WidgetHeader(title: tr("Ernährung"), corner: corner)
      Spacer(minLength: 0)
      if choice == .lastMeal, let meal = nutrition.lastMeal {
        RingTile(
          emoji: "🍽️", fraction: nutrition.kcalFraction, badge: .check, title: meal.title,
          value: "\(meal.at.formatted(date: .omitted, time: .shortened)) · \(Style.kcal(meal.kcal)) kcal", size: 64)
      } else {
        RingTile(
          emoji: parts(nutrition).emoji, fraction: fraction(nutrition), title: parts(nutrition).title,
          value: headline(nutrition),
          active: nutrition.kcal > 0, size: 64)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  /// Vier frei wählbare Anzeigen (Standard: Kalorien, Protein, Wasser-Knopf +250 ml, Erfassen).
  private func medium(_ display: WidgetSnapshot.Display, title: String, corner: HeaderCorner) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      WidgetHeader(title: title, corner: corner)
      Spacer(minLength: 0)
      HStack(alignment: .top, spacing: 0) {
        ForEach(Array(slots.filter { $0 != .hidden }.enumerated()), id: \.offset) { _, tile in
          TileCell(tile: tile, display: display, size: 46)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func circular(_ nutrition: WidgetSnapshot.Nutrition) -> some View {
    LockCircle(
      symbol: parts(nutrition).symbol, fraction: fraction(nutrition), value: parts(nutrition).value)
  }

  /// Die ersten drei gewählten Werte als Ringe (Knopf und Erfassen als Werte), darüber der Hauptwert und die Serie.
  private func rectangular(_ display: WidgetSnapshot.Display, title: String, streak: WidgetSnapshot.Streak?)
    -> some View
  {
    let tiles = slots.filter { $0 != .hidden && $0 != .capture }.map { $0 == .addWater ? WidgetTile.water : $0 }
    return VStack(spacing: 2) {
      LockHeader(title: title, streak: streak)
      HStack(alignment: .top, spacing: 0) {
        ForEach(Array(tiles.prefix(3).enumerated()), id: \.offset) { _, tile in
          let value = tile.value(in: display)
          LockTile(
            symbol: tile.symbol, fraction: value.fraction, title: tile.title, value: value.short,
            active: value.active, isBar: value.isBar)
        }
      }
    }
    .widgetAccentable()
  }
}

struct HealthWidgetView: View {
  let display: WidgetSnapshot.Display?
  let metric: HealthMetric
  var headerRight: WidgetTile = .streak
  @Environment(\.widgetFamily) private var family

  private static func ringFraction(_ health: WidgetSnapshot.Health?) -> Double {
    guard let gauge = health?.gauge else { return 1 }
    return gauge / 100
  }

  private func barFraction(_ display: WidgetSnapshot.Display) -> Double? {
    WidgetTile(rawValue: metric.rawValue)?.value(in: display).fraction
  }

  var body: some View {
    if let display {
      let isBar = WidgetEdition.showsBar(metric)
      let health = display.snapshot.health(metric)
      let value = display.healthIsOld ? nil : health?.value
      // Ring nach Wert (Body Battery) bzw. ganz gefüllt; ohne Wert leer.
      let ring: Double? = value == nil ? nil : isBar ? barFraction(display) : Self.ringFraction(health)
      switch family {
      case .accessoryCircular:
        LockCircle(symbol: metric.symbol, fraction: ring, value: value ?? "–", showsArc: !isBar)
      case .accessoryRectangular:
        LockRow(
          symbol: metric.symbol, fraction: ring, title: metric.title, value: value ?? "–",
          detail: value == nil ? tr("kein Wert") : (health.map { Style.label($0.status) } ?? tr("fehlt")),
          streak: display.snapshot.streak, isBar: isBar)
      case .accessoryInline:
        Text("\(metric.title) \(value ?? "–")")
      default:
        // Ring in der Farbe der Einordnung; gefüllt nach Wert (Body Battery) bzw. ganz.
        VStack(spacing: 6) {
          WidgetHeader(title: metric.title, corner: HeaderCorner(headerRight, display: display))
          Spacer(minLength: 0)
          if isBar {
            RingTile(
              fraction: ring, title: value == nil ? tr("kein Wert") : (health.map { Style.label($0.status) } ?? ""),
              value: value ?? "–", active: value != nil,
              tint: health.map { Style.color($0.status) } ?? Style.accent, size: 64, isBar: true)
          } else if let health, let value {
            RingTile(
              symbol: metric.symbol, fraction: health.gauge.map { $0 / 100 } ?? 1, title: value,
              value: Style.label(health.status), tint: Style.color(health.status), size: 64)
          } else {
            RingTile(
              symbol: metric.symbol, fraction: nil, title: "–",
              value: display.healthIsOld ? tr("noch kein Wert") : tr("kein Wert"), active: false, size: 64)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
    } else {
      NoDataView()
    }
  }
}

struct GymWidgetView: View {
  let display: WidgetSnapshot.Display?
  let focus: GymWidgetFocus
  var slots: [GymWidgetFocus] = [.next, .last, .week]
  var headerRight: WidgetTile = .streak
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if let snapshot = display?.snapshot, let gym = snapshot.gym {
      switch family {
      case .accessoryRectangular:
        LockRow(
          symbol: "dumbbell.fill", fraction: Self.weekFraction(gym), badge: "play.circle.fill",
          title: gym.running ? tr("Training läuft") : "Gym", value: gym.runningTitle ?? gym.next ?? tr("Kein Plan"),
          detail: gym.weekText, streak: snapshot.streak)
      case .systemMedium:
        VStack(alignment: .leading, spacing: 8) {
          WidgetHeader(
            title: gym.running ? tr("Training läuft") : "Gym", corner: HeaderCorner(headerRight, display: display!))
          Spacer(minLength: 0)
          // Drei frei wählbare Anzeigen; „Nächstes Training“ startet die Einheit, sonst der Gym-Bereich.
          HStack(alignment: .top, spacing: 0) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
              Link(destination: slot == .next ? AppRoute.startWorkout.url : AppRoute.gym.url) {
                tile(slot, gym, size: 46)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      default:
        VStack(spacing: 6) {
          WidgetHeader(title: "Gym", corner: HeaderCorner(headerRight, display: display!))
          Spacer(minLength: 0)
          tile(gym.running ? .next : focus, gym, size: 64)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
    } else if display != nil {
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "dumbbell")
        Text(tr("Kein Krafttraining im Profil")).font(.caption)
      }
    } else {
      NoDataView()
    }
  }

  /// Anteil der geplanten Krafteinheiten dieser Woche.
  private static func weekFraction(_ gym: WidgetSnapshot.Gym) -> Double? {
    guard let planned = gym.weekPlanned, planned > 0 else { return nil }
    return min(Double(gym.weekDone) / Double(planned), 1)
  }

  private func tile(_ focus: GymWidgetFocus, _ gym: WidgetSnapshot.Gym, size: CGFloat) -> some View {
    switch focus {
    case .next:
      return RingTile(
        symbol: "dumbbell.fill", fraction: gym.running ? 1 : nil, badge: .play,
        title: gym.runningTitle ?? gym.next ?? tr("Kein Plan"),
        value: gym.running ? tr("läuft") : (gym.nextDetail ?? tr("starten")), size: size)
    case .last:
      if let last = gym.last {
        return RingTile(
          symbol: "clock.arrow.circlepath", fraction: 1, badge: .check, title: last.title,
          value: tr("{0} · {1} Sätze", GermanFormat.dayAndMonth(last.day), last.sets), size: size)
      }
      return RingTile(
        symbol: "clock.arrow.circlepath", fraction: nil, title: tr("Letzte"), value: tr("noch keine"), active: false,
        size: size)
    case .week:
      var fraction: Double?
      if let planned = gym.weekPlanned, planned > 0 { fraction = min(Double(gym.weekDone) / Double(planned), 1) }
      return RingTile(
        symbol: "calendar", fraction: fraction, badge: fraction == 1 ? .check : .hidden, title: tr("Woche"),
        value: gym.weekText, size: size)
    }
  }
}

// MARK: - Plan-Widgets (Heute, Wettkampf, Wochenplan, Gym)

/// Widgets rund um den Plan; eigenes Bündel, damit das Haupt-Bündel unter der Grenze von `WidgetBundleBuilder` bleibt.
struct PlanWidgets: WidgetBundle {
  var body: some Widget {
    TodayHomeWidget()
    RaceHomeWidget()
    WeekPlanHomeWidget()
    GymHomeWidget()
  }
}

/// Texte des Countdowns und der Tage (gleich in Kachel, Widgets und unter Android).
enum RaceText {
  static var weekdays: [String] { [tr("Mo"), tr("Di"), tr("Mi"), tr("Do"), tr("Fr"), tr("Sa"), tr("So")] }

  /// „heute“, „morgen“, „42 Tage“
  static func countdown(_ days: Int) -> String {
    switch days {
    case 0: tr("heute")
    case 1: tr("morgen")
    default: tr("{0} Tage", days)
    }
  }

  /// „Sa, 11.09.2027“
  static func date(_ day: CalendarDay) -> String { "\(weekdays[day.weekdayIndex]), \(GermanFormat.date(day))" }
}

enum RaceChoice: String, AppEnum {
  case next, main

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wettkampf"
  static let caseDisplayRepresentations: [RaceChoice: DisplayRepresentation] = [
    .next: "Nächster Wettkampf",
    .main: "Hauptwettkampf",
  ]
}

struct RaceWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Wettkampf"
  static let description = IntentDescription("Tage bis zum nächsten Wettkampf oder zum Hauptwettkampf.")

  @Parameter(title: "Wettkampf", default: .next) var choice: RaceChoice
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  init() {}
}

struct WeekPlanWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Wochenplan"

  @Parameter(title: "Kopfzeile rechts", default: .week) var headerRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  init() {}
}

/// Countdown bis zum Wettkampf; mittelgroß mit den Wettkämpfen danach, auch für den Sperrbildschirm.
struct RaceHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.race, intent: RaceWidgetIntent.self,
      provider: ConfiguredHomeProvider<RaceWidgetIntent>()
    ) { entry in
      RaceWidgetView(display: entry.display, choice: entry.config.choice)
        .widgetURL(AppRoute.plan.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Wettkampf")
    .description("Tage bis zum nächsten Wettkampf – auch für den Sperrbildschirm.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

/// Heute und die nächsten Tage mit ihren Einheiten.
struct WeekPlanHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.weekPlan, intent: WeekPlanWidgetIntent.self,
      provider: ConfiguredHomeProvider<WeekPlanWidgetIntent>()
    ) { entry in
      WeekPlanWidgetView(display: entry.display, headerRight: entry.config.headerRight)
        .widgetURL(AppRoute.week.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Wochenplan")
    .description("Einheiten von heute und den nächsten Tagen, groß eine ganze Woche.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

struct RaceWidgetView: View {
  let display: WidgetSnapshot.Display?
  let choice: RaceChoice
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if let display {
      let races = display.snapshot.races ?? []
      // Ohne eigenen Hauptwettkampf zählt der nächste.
      let race = (choice == .main ? races.first { $0.main } : nil) ?? races.first
      if let race {
        content(race, others: races.filter { $0 != race }, today: display.day)
      } else {
        empty
      }
    } else {
      NoDataView()
    }
  }

  @ViewBuilder
  private func content(_ race: WidgetSnapshot.Race, others: [WidgetSnapshot.Race], today: CalendarDay) -> some View {
    let days = today.days(until: race.day)
    switch family {
    case .accessoryCircular:
      LockCircle(symbol: "flag.checkered", fraction: 1, value: days == 0 ? tr("heute") : "\(days)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(race.name): \(RaceText.countdown(days))")
    case .accessoryRectangular:
      LockRow(
        symbol: "flag.checkered", fraction: 1, title: race.name, value: RaceText.countdown(days),
        detail: RaceText.date(race.day), streak: nil)
    case .accessoryInline:
      Text("\(race.name) · \(RaceText.countdown(days))")
    case .systemMedium:
      HStack(alignment: .top, spacing: 14) {
        countdown(race, days: days)
        if !others.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            Text(tr("Weitere")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(others.prefix(3).enumerated()), id: \.offset) { _, other in
              VStack(alignment: .leading, spacing: 0) {
                Text(other.name).font(.caption.weight(.semibold)).lineLimit(1)
                Text(RaceText.countdown(today.days(until: other.day))).font(.caption).monospacedDigit()
                  .foregroundStyle(.secondary)
              }
              .accessibilityElement(children: .combine)
            }
          }
          .frame(maxWidth: .infinity, alignment: .topLeading)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    default:
      countdown(race, days: days)
    }
  }

  private func countdown(_ race: WidgetSnapshot.Race, days: Int) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Label(tr("Wettkampf"), systemImage: "flag.checkered").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .lineLimit(1)
      Spacer(minLength: 0)
      if days > 1 {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(days)").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
          Text(tr("Tage")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
      } else {
        Text(days == 0 ? tr("Heute") : tr("Morgen")).font(.system(size: 34, weight: .bold, design: .rounded)).lineLimit(1)
          .minimumScaleFactor(0.6)
      }
      Text(race.name).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
      Text(RaceText.date(race.day)).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(race.name), \(RaceText.countdown(days)), \(RaceText.date(race.day))")
  }

  @ViewBuilder private var empty: some View {
    switch family {
    case .accessoryCircular: LockCircle(symbol: "flag.checkered", value: "–")
    case .accessoryInline: Text(tr("Kein Wettkampf"))
    default:
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "flag.checkered")
        Text(tr("Kein Wettkampf eingetragen")).font(.caption.bold())
        if family != .accessoryRectangular {
          Text(tr("Unter Ich › Wettkämpfe anlegen.")).font(.caption2).foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

struct WeekPlanWidgetView: View {
  let display: WidgetSnapshot.Display?
  var headerRight: WidgetTile = .week
  @Environment(\.widgetFamily) private var family

  private struct Row: Identifiable {
    let day: CalendarDay
    let sessions: [WidgetSnapshot.Session]
    let race: WidgetSnapshot.Race?
    let isToday: Bool
    var id: CalendarDay { day }

    var text: String {
      let titles =
        sessions.count == 1 && !sessions[0].target.isEmpty
        ? "\(sessions[0].title) · \(sessions[0].target)" : sessions.map(\.title).joined(separator: ", ")
      return [race?.name, titles.isEmpty ? nil : titles].compactMap { $0 }.joined(separator: " · ")
    }
  }

  private func rows(_ display: WidgetSnapshot.Display) -> [Row] {
    let snapshot = display.snapshot
    let days = [(display.day, snapshot.today.sessions)] + (snapshot.upcoming ?? []).map { ($0.day, $0.sessions) }
    return days.prefix(family == .systemLarge ? 7 : 4).map { day, sessions in
      Row(
        day: day, sessions: sessions, race: snapshot.races?.first { $0.day == day }, isToday: day == display.day)
    }
  }

  var body: some View {
    if let display {
      VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 6) {
        WidgetHeader(title: tr("Wochenplan"), corner: HeaderCorner(headerRight, display: display))
        // Ohne kommende Tage (älterer Stand oder lange nicht geöffnet) keine leere Woche vortäuschen.
        if display.snapshot.upcoming?.isEmpty ?? true {
          Text(tr("AIronLudi öffnen, um den Plan der nächsten Tage zu laden")).font(.footnote)
            .foregroundStyle(.secondary)
          Spacer(minLength: 0)
        } else {
          ForEach(rows(display)) { row in
            line(row)
            if family == .systemLarge { Spacer(minLength: 0) }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      NoDataView()
    }
  }

  private func line(_ row: Row) -> some View {
    let done = !row.sessions.isEmpty && row.sessions.allSatisfy(\.done)
    let free = row.text.isEmpty
    return HStack(spacing: 8) {
      Text(row.isToday ? tr("Heute") : RaceText.weekdays[row.day.weekdayIndex])
        .font(.footnote.weight(row.isToday ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(row.isToday ? AnyShapeStyle(Style.accent) : AnyShapeStyle(.primary))
        .frame(width: 42, alignment: .leading)
      Image(
        systemName: row.race != nil
          ? "flag.checkered" : done ? "checkmark.circle.fill" : row.sessions.first?.symbol ?? "moon.zzz"
      )
      .font(.footnote).frame(width: 20)
      .foregroundStyle(free ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      Text(free ? tr("frei") : row.text).font(.footnote).lineLimit(1)
        .foregroundStyle(free ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "\(row.isToday ? tr("Heute") : RaceText.date(row.day)): \(free ? tr("frei") : row.text)\(done ? ", " + tr("erledigt") : "")")
  }
}

// MARK: - Ring-Widgets (Übersicht, Schlaf, Erholung, Belastung, Fitnessalter)

/// Alle Ring-Widgets; eigenes Bündel, damit das Haupt-Bündel unter der Grenze von `WidgetBundleBuilder` bleibt.
struct RingWidgets: WidgetBundle {
  var body: some Widget {
    VitalsHomeWidget()
    RingsOverviewWidget()
    SleepRingWidget()
    RecoveryRingWidget()
    StrainRingWidget()
    FitnessAgeWidget()
  }
}

struct VitalsWidgetIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Übersicht"
  static let description = IntentDescription("Erholung und Belastung; mittelgroß mit HRV und Kalorien.")

  @Parameter(title: "Zusatzwerte zeigen", default: true) var showsDetails: Bool
  @Parameter(title: "Zusatzwert links", default: .hrv) var leftDetail: WidgetTile
  @Parameter(title: "Zusatzwert rechts", default: .activeCalories) var rightDetail: WidgetTile

  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Ring außen", default: .recovery) var outerRing: WidgetTile
  @Parameter(title: "Ring innen", default: .strain) var innerRing: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}
}

/// Drei Ringe nebeneinander, jeder frei wählbar.
struct RingsOverviewIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Drei Ringe"

  @Parameter(title: "Ring 1", default: .sleep) var slot1: WidgetTile
  @Parameter(title: "Ring 2", default: .recovery) var slot2: WidgetTile
  @Parameter(title: "Ring 3", default: .strain) var slot3: WidgetTile

  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Titel zeigen", default: true) var showsTitle: Bool
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}

  var slots: [WidgetTile] { [slot1, slot2, slot3] }
}

/// Ein Ring – je Widget eigener Standard (Schlaf, Erholung, Belastung), Anzeige frei wählbar.
struct SleepRingIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Schlaf"
  @Parameter(title: "Anzeige", default: .sleep) var tile: WidgetTile
  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}
}

struct RecoveryRingIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Erholung"
  @Parameter(title: "Anzeige", default: .recovery) var tile: WidgetTile
  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}
}

struct FitnessAgeIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Fitnessalter"
  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}
}

struct StrainRingIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Belastung"
  @Parameter(title: "Anzeige", default: .strain) var tile: WidgetTile
  @Parameter(title: "Oben links", default: .streak) var topLeft: WidgetTile
  @Parameter(title: "Oben rechts", default: .bodyBattery) var topRight: WidgetTile
  @Parameter(title: "Darstellung", default: .automatic) var style: WidgetStyle
  var corners: (left: WidgetTile, right: WidgetTile) { (topLeft, topRight) }
  init() {}
}

/// Übersicht: außen Erholung, innen Belastung; mittelgroß mit HRV und Kalorien.
struct VitalsHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.vitals, intent: VitalsWidgetIntent.self,
      provider: ConfiguredHomeProvider<VitalsWidgetIntent>()
    ) { entry in
      VitalsWidgetView(
        display: entry.display, showsDetails: entry.config.showsDetails,
        details: (entry.config.leftDetail, entry.config.rightDetail), corners: entry.config.corners,
        rings: (entry.config.outerRing, entry.config.innerRing)
      )
      .widgetURL(AppRoute.today.url)
      .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Übersicht")
    .description("Erholung, Belastung und Body Battery – mittelgroß mit zwei frei wählbaren Zusatzwerten.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

/// Schlaf, Erholung und Belastung nebeneinander.
struct RingsOverviewWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.rings, intent: RingsOverviewIntent.self,
      provider: ConfiguredHomeProvider<RingsOverviewIntent>()
    ) { entry in
      RingsOverviewView(
        display: entry.display, slots: entry.config.slots, corners: entry.config.corners,
        showsTitle: entry.config.showsTitle)
        .widgetURL(AppRoute.today.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Drei Ringe")
    .description("Schlaf, Erholung, Belastung oder andere Werte – jeder Ring öffnet seine Seite.")
    .supportedFamilies([.systemMedium])
  }
}

struct SleepRingWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.sleepRing, intent: SleepRingIntent.self, provider: ConfiguredHomeProvider<SleepRingIntent>()
    ) { entry in
      SingleRingView(display: entry.display, tile: entry.config.tile, corners: entry.config.corners)
        .widgetURL(entry.config.tile.route.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Schlaf")
    .description("Schlaf der letzten Nacht und Body Battery.")
    .supportedFamilies([.systemSmall])
  }
}

struct RecoveryRingWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.recoveryRing, intent: RecoveryRingIntent.self, provider: ConfiguredHomeProvider<RecoveryRingIntent>()
    ) { entry in
      SingleRingView(display: entry.display, tile: entry.config.tile, corners: entry.config.corners)
        .widgetURL(entry.config.tile.route.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Erholung")
    .description("Erholung von heute und Body Battery.")
    .supportedFamilies([.systemSmall])
  }
}

struct StrainRingWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.strainRing, intent: StrainRingIntent.self, provider: ConfiguredHomeProvider<StrainRingIntent>()
    ) { entry in
      SingleRingView(display: entry.display, tile: entry.config.tile, corners: entry.config.corners)
        .widgetURL(entry.config.tile.route.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Belastung")
    .description("Belastung von heute (0–21) und Body Battery.")
    .supportedFamilies([.systemSmall])
  }
}

struct FitnessAgeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WidgetStore.Kind.fitnessAge, intent: FitnessAgeIntent.self, provider: ConfiguredHomeProvider<FitnessAgeIntent>()
    ) { entry in
      FitnessAgeView(display: entry.display, corners: entry.config.corners)
        .widgetURL(AppRoute.health.url)
        .widgetBackground(entry.config.style)
    }
    .configurationDisplayName("Fitnessalter")
    .description("Fitnessalter der Uhr im Vergleich zum Lebensalter.")
    .supportedFamilies([.systemSmall])
  }
}

/// Farben der Ring-Widgets; hell kräftiger (Kontrast auf hellem Grund), dunkel leuchtender.
enum RingStyle {
  static let strain = Color.adaptive(light: (0.0, 0.42, 0.85), dark: (0.23, 0.56, 0.95))
  static let sleep = Color.adaptive(light: (0.33, 0.45, 0.62), dark: (0.55, 0.67, 0.80))
  static let track = Color.primary.opacity(0.14)
  static let flame = Color(red: 1, green: 0.42, blue: 0.2)

  static func color(_ status: WidgetSnapshot.KpiStatus) -> Color {
    switch status {
    case .good: Color.adaptive(light: (0.13, 0.58, 0.2), dark: (0.36, 0.86, 0.29))
    case .moderate: Color.adaptive(light: (0.76, 0.5, 0.0), dark: (1, 0.8, 0.2))
    case .critical: Color.adaptive(light: (0.82, 0.18, 0.16), dark: (1, 0.33, 0.3))
    case .unknown: .gray
    }
  }

  static func batterySymbol(_ percent: Double) -> String {
    switch percent {
    case 88...: "battery.100percent"
    case 63..<88: "battery.75percent"
    case 38..<63: "battery.50percent"
    case 13..<38: "battery.25percent"
    default: "battery.0percent"
    }
  }
}

/// Ring mit runden Enden und Spur dahinter.
struct ProgressRing: View {
  let fraction: Double
  let color: Color
  var lineWidth: CGFloat = 8

  var body: some View {
    ZStack {
      Circle().stroke(RingStyle.track, lineWidth: lineWidth)
      Circle().trim(from: 0, to: min(max(fraction, 0), 1))
        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .widgetAccentable()
    }
    .padding(lineWidth / 2)
  }
}

/// Wert mit kleinerem Prozentzeichen: „87%“.
struct RingValueText: View {
  let text: String
  var size: CGFloat
  var color: Color = .primary

  var body: some View {
    let trimmed = text.hasSuffix(" %") ? String(text.dropLast(2)) : text
    HStack(alignment: .firstTextBaseline, spacing: 1) {
      Text(trimmed).font(.system(size: size, weight: .bold, design: .rounded))
      if text.hasSuffix(" %") {
        Text("%").font(.system(size: size * 0.5, weight: .bold, design: .rounded))
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.5)
    .foregroundStyle(color)
  }
}

/// Kopfzeile der Ring-Widgets: oben links und rechts je eine frei wählbare Anzeige (Standard: Serie und Body
/// Battery); klein Symbol über dem Wert, mittelgroß nebeneinander und einzeln antippbar.
struct RingHeader: View {
  let display: WidgetSnapshot.Display
  var stacked: Bool
  var title: String?
  var corners: (left: WidgetTile, right: WidgetTile) = (.streak, .bodyBattery)
  /// Mittelgroß: jede Ecke öffnet ihre Seite (kleine Widgets haben unter iOS nur ein Ziel).
  var links = false

  var body: some View {
    HStack(alignment: .top) {
      corner(corners.left, trailing: false)
      Spacer(minLength: 4)
      if let title {
        Text(title).font(.caption.weight(.medium)).tracking(2).foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: 4)
      }
      corner(corners.right, trailing: true)
    }
    .font(.caption.weight(.semibold))
  }

  /// Eine Ecke; ohne Wert (oder „Leer“) bleibt sie frei.
  @ViewBuilder private func corner(_ tile: WidgetTile, trailing: Bool) -> some View {
    let value = tile.value(in: display)
    if tile != .hidden, value.active {
      let content = pair(
        symbol: Image(systemName: symbol(tile, value)), symbolColor: color(tile, value), text: text(tile, value),
        alignment: trailing ? .trailing : .leading, symbolFirst: !trailing || stacked
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(tile.title) \(value.value)")
      if links {
        Link(destination: value.route.url) { content }
      } else {
        content
      }
    }
  }

  private func symbol(_ tile: WidgetTile, _ value: TileValue) -> String {
    tile == .bodyBattery ? RingStyle.batterySymbol((value.fraction ?? 0) * 100) : tile.symbol
  }

  /// Body Battery wie das Batteriesymbol der Statusleiste neutral, sonst in der Farbe der Anzeige.
  private func color(_ tile: WidgetTile, _ value: TileValue) -> Color {
    tile == .bodyBattery ? .primary : value.tint
  }

  private func text(_ tile: WidgetTile, _ value: TileValue) -> String {
    tile == .bodyBattery ? "\(value.short) %" : value.short
  }

  @ViewBuilder private func pair(
    symbol: Image, symbolColor: Color, text: String, alignment: HorizontalAlignment, symbolFirst: Bool
  ) -> some View {
    if stacked {
      VStack(alignment: alignment, spacing: 2) {
        symbol.foregroundStyle(symbolColor)
        Text(text).monospacedDigit()
      }
    } else if symbolFirst {
      HStack(spacing: 4) {
        symbol.foregroundStyle(symbolColor)
        Text(text).monospacedDigit()
      }
    } else {
      HStack(spacing: 4) {
        Text(text).monospacedDigit()
        symbol.foregroundStyle(symbolColor)
      }
    }
  }
}

/// Ohne Werte für heute: kurz erklären statt leerer Ringe.
private struct RingsMissingView: View {
  let display: WidgetSnapshot.Display?

  var body: some View {
    if display == nil {
      NoDataView()
    } else {
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "bolt.heart").font(.title3)
        Text(tr("AIronLudi öffnen")).font(.caption.bold())
        Text(tr("Die Werte von heute erscheinen nach dem nächsten Abruf.")).font(.caption2)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

/// Zeichen der App klein in der Ecke (eigenes Symbol, keine fremde Marke).
private struct RingBadge: View {
  var body: some View {
    Image(systemName: "bolt.heart.fill").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
      .accessibilityHidden(true)
  }
}

/// Zwei Ringe ineinander (Standard: außen Erholung, innen Belastung); in der Mitte das Zeichen der App.
struct VitalsRings: View {
  let outer: TileValue
  let inner: TileValue
  var size: CGFloat = 104

  var body: some View {
    let line = size * 0.075
    ZStack {
      ProgressRing(fraction: outer.fraction ?? 0, color: outer.tint, lineWidth: line)
      ProgressRing(fraction: inner.fraction ?? 0, color: inner.tint, lineWidth: line)
        .padding(line * 1.8)
      Image(systemName: "bolt.heart.fill")
        .font(.system(size: size * 0.2, weight: .semibold))
        .foregroundStyle(Color.primary.opacity(0.85))
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(outer.title) \(outer.value), \(inner.title) \(inner.value)")
  }
}

/// Übersicht klein (Ringe, unten die Werte beider Ringe) und mittelgroß (Werte links und rechts der Ringe). Ringe,
/// Zusatzwerte und Ecken sind frei wählbar (Standard: Erholung außen, Belastung innen).
struct VitalsWidgetView: View {
  let display: WidgetSnapshot.Display?
  var showsDetails = true
  var details: (left: WidgetTile, right: WidgetTile) = (.hrv, .activeCalories)
  var corners: (left: WidgetTile, right: WidgetTile) = (.streak, .bodyBattery)
  var rings: (outer: WidgetTile, inner: WidgetTile) = (.recovery, .strain)
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if let display, display.snapshot.vitals != nil {
      let outer = rings.outer.value(in: display)
      let inner = rings.inner.value(in: display)
      if WidgetEdition.isStore {
        BalanceOverview(
          display: display, left: outer, right: inner, details: showsDetails ? details : (.hidden, .hidden),
          corners: corners)
      } else if family == .systemSmall {
        ZStack {
          VitalsRings(outer: outer, inner: inner, size: 84)
          VStack {
            RingHeader(display: display, stacked: true, corners: corners)
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline) {
              RingValueText(text: outer.short, size: 20, color: outer.tint)
                .accessibilityLabel("\(outer.title) \(outer.value)")
              Spacer(minLength: 4)
              RingValueText(text: inner.short, size: 20, color: inner.tint)
                .accessibilityLabel("\(inner.title) \(inner.value)")
            }
          }
        }
      } else {
        // Mittelgroß: jeder Bereich öffnet seine Seite (Ringwerte, Zusatzwerte, Ecken).
        VStack(spacing: 0) {
          RingHeader(display: display, stacked: false, corners: corners, links: true)
          HStack(spacing: 12) {
            column(
              value: outer.short, title: outer.title, color: outer.tint, route: outer.route,
              detail: details.left.value(in: display), alignment: .trailing)
            Link(destination: AppRoute.today.url) { VitalsRings(outer: outer, inner: inner, size: 92) }
            column(
              value: inner.short, title: inner.title, color: inner.tint, route: inner.route,
              detail: details.right.value(in: display), alignment: .leading)
          }
          .frame(maxHeight: .infinity)
        }
      }
    } else {
      RingsMissingView(display: display)
    }
  }

  private func column(
    value: String, title: String, color: Color, route: AppRoute, detail: TileValue, alignment: HorizontalAlignment
  ) -> some View {
    VStack(alignment: alignment, spacing: 1) {
      Link(destination: route.url) {
        VStack(alignment: alignment, spacing: 1) {
          RingValueText(text: value, size: 26, color: color)
          Text(title.uppercased()).font(.caption.weight(.bold)).tracking(1.5).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .accessibilityLabel("\(title) \(value)")
      if showsDetails, !detail.title.isEmpty {
        Link(destination: detail.route.url) {
          VStack(alignment: alignment, spacing: 1) {
            Text(detail.title.uppercased()).font(.caption2.weight(.bold)).tracking(1.5).foregroundStyle(.secondary)
              .lineLimit(1).minimumScaleFactor(0.7)
            Text(detail.short).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
              .lineLimit(1).minimumScaleFactor(0.6)
          }
        }
        .padding(.top, 8)
        .accessibilityLabel("\(detail.title) \(detail.value)")
      }
    }
    .frame(maxWidth: .infinity, alignment: alignment == .trailing ? .trailing : .leading)
  }
}

/// Drei frei wählbare Werte nebeneinander mit dem Wert im Ring; jeder Ring öffnet seine Seite.
struct RingsOverviewView: View {
  let display: WidgetSnapshot.Display?
  var slots: [WidgetTile] = [.sleep, .recovery, .strain]
  var corners: (left: WidgetTile, right: WidgetTile) = (.streak, .bodyBattery)
  var showsTitle = true

  var body: some View {
    if let display, display.snapshot.vitals != nil {
      VStack(spacing: 6) {
        RingHeader(
          display: display, stacked: false, title: showsTitle ? "AIRONLUDI" : nil, corners: corners, links: true)
        if WidgetEdition.isStore {
          ValueRows(values: slots.filter { $0 != .hidden }.map { $0.value(in: display) })
        } else {
          rings(display)
        }
      }
    } else {
      RingsMissingView(display: display)
    }
  }

  private func rings(_ display: WidgetSnapshot.Display) -> some View {
    HStack(spacing: 0) {
      ForEach(Array(slots.filter { $0 != .hidden }.enumerated()), id: \.offset) { _, tile in
        let value = tile.value(in: display)
        Link(destination: value.route.url) {
          VStack(spacing: 6) {
            ZStack {
              ProgressRing(fraction: value.fraction ?? 0, color: value.tint, lineWidth: 6)
              RingValueText(text: value.short, size: 20).padding(.horizontal, 9)
            }
            .frame(width: 68, height: 68)
            Text(tile.title.uppercased()).font(.caption2.weight(.bold)).tracking(1.5).lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.title) \(value.value)")
      }
    }
    .frame(maxHeight: .infinity)
  }
}

/// Ein Wert groß im Ring (Mitte), oben Serie und Body Battery in den Ecken, unten Zeichen und Titel. Antippen
/// öffnet die Seite des Werts (kleine Widgets haben nur ein Ziel).
struct SingleRingView: View {
  let display: WidgetSnapshot.Display?
  let tile: WidgetTile
  var corners: (left: WidgetTile, right: WidgetTile) = (.streak, .bodyBattery)

  var body: some View {
    if let display, display.snapshot.vitals != nil {
      let value = tile.value(in: display)
      if WidgetEdition.isStore {
        SingleValueView(display: display, value: value, corners: corners)
      } else {
        rings(display, value)
      }
    } else {
      RingsMissingView(display: display)
    }
  }

  private func rings(_ display: WidgetSnapshot.Display, _ value: TileValue) -> some View {
    ZStack {
      ZStack {
        ProgressRing(fraction: value.fraction ?? 0, color: value.tint, lineWidth: 6)
        RingValueText(text: value.short, size: 28).padding(.horizontal, 12)
      }
      .frame(width: 84, height: 84)
      VStack {
        RingHeader(display: display, stacked: true, corners: corners)
        Spacer(minLength: 0)
        HStack(spacing: 8) {
          RingBadge()
          Text(tile.title.uppercased()).font(.caption.weight(.bold)).tracking(1.5).lineLimit(1)
            .minimumScaleFactor(0.7)
          Spacer(minLength: 0)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("\(tile.title) \(value.value)")
  }
}

struct ValueBar: View {
  let fraction: Double
  let color: Color
  var growsLeft = false
  var track = RingStyle.track

  var body: some View {
    let share = min(max(fraction, 0), 1)
    GeometryReader { proxy in
      ZStack(alignment: growsLeft ? .trailing : .leading) {
        Capsule().fill(track)
        if share > 0 {
          Capsule().fill(color).frame(width: max(proxy.size.width * share, proxy.size.height)).widgetAccentable()
        }
      }
    }
  }
}

struct BalanceBars: View {
  let left: TileValue
  let right: TileValue

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        ValueBar(fraction: left.fraction ?? 0, color: left.tint, growsLeft: true).frame(height: 12)
        Rectangle().fill(Color.primary).frame(width: 2, height: 20)
        ValueBar(fraction: right.fraction ?? 0, color: right.tint).frame(height: 12)
      }
      Image(systemName: "triangle.fill").font(.system(size: 6)).foregroundStyle(.secondary)
    }
    .accessibilityHidden(true)
  }
}

struct BalanceOverview: View {
  let display: WidgetSnapshot.Display
  let left: TileValue
  let right: TileValue
  let details: (left: WidgetTile, right: WidgetTile)
  let corners: (left: WidgetTile, right: WidgetTile)
  @Environment(\.widgetFamily) private var family

  var body: some View {
    let isSmall = family == .systemSmall
    VStack(spacing: 4) {
      RingHeader(display: display, stacked: false, corners: corners, links: !isSmall)
      Spacer(minLength: 0)
      HStack(alignment: .bottom, spacing: 8) {
        column(left, alignment: .leading, isLink: !isSmall)
        if !isSmall {
          detail(details.left)
          detail(details.right)
        }
        column(right, alignment: .trailing, isLink: !isSmall)
      }
      BalanceBars(left: left, right: right)
      Spacer(minLength: 0)
      sleepRow(isLink: !isSmall)
    }
  }

  @ViewBuilder private func column(_ value: TileValue, alignment: HorizontalAlignment, isLink: Bool) -> some View {
    let content = VStack(alignment: alignment, spacing: 0) {
      Text(value.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
      RingValueText(text: value.short, size: 24, color: value.tint)
    }
    .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(value.title) \(value.value)")
    if isLink {
      Link(destination: value.route.url) { content }
    } else {
      content
    }
  }

  @ViewBuilder private func detail(_ tile: WidgetTile) -> some View {
    if tile != .hidden {
      let value = tile.value(in: display)
      Link(destination: value.route.url) {
        VStack(spacing: 2) {
          Text(value.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
          Text(value.short).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(value.title) \(value.value)")
    }
  }

  @ViewBuilder private func sleepRow(isLink: Bool) -> some View {
    let value = WidgetTile.sleep.value(in: display)
    let content = HStack(spacing: 6) {
      Image(systemName: value.symbol).font(.caption).foregroundStyle(.secondary)
      Text(value.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
      ValueBar(fraction: value.fraction ?? 0, color: value.tint).frame(maxWidth: 72).frame(height: 6)
      Spacer(minLength: 0)
      RingValueText(text: value.short, size: 15, color: value.tint)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(value.title) \(value.value)")
    if isLink {
      Link(destination: value.route.url) { content }
    } else {
      content
    }
  }
}

struct ValueRows: View {
  let values: [TileValue]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(values.enumerated()), id: \.offset) { _, value in
        Link(destination: value.route.url) {
          HStack(spacing: 10) {
            Text(value.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
              .frame(width: 84, alignment: .leading)
            ValueBar(fraction: value.fraction ?? 0, color: value.tint).frame(height: 10)
            RingValueText(text: value.short, size: 19)
              .frame(width: 66, alignment: .trailing)
          }
          .frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value.title) \(value.value)")
      }
    }
    .frame(maxHeight: .infinity)
  }
}

struct SingleValueView: View {
  let display: WidgetSnapshot.Display
  let value: TileValue
  let corners: (left: WidgetTile, right: WidgetTile)

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      RingHeader(display: display, stacked: false, corners: corners)
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 4) {
        Text(value.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        RingValueText(text: value.short, size: 38)
        ValueBar(fraction: value.fraction ?? 0, color: value.tint).frame(height: 12)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(value.title) \(value.value)")
    }
  }
}

/// Fitnessalter der Uhr mit dem Abstand zum Lebensalter: Kreis mit grünem Leuchtrand in der Mitte, Text darin.
struct FitnessAgeView: View {
  let display: WidgetSnapshot.Display?
  var corners: (left: WidgetTile, right: WidgetTile) = (.streak, .bodyBattery)

  private static let green = Color.adaptive(light: (0.08, 0.55, 0.33), dark: (0.4, 0.85, 0.6))
  private static let size: CGFloat = 92

  var body: some View {
    if let display, let vitals = display.snapshot.vitals {
      ZStack {
        ZStack {
          Circle().fill(Color(uiColor: .systemBackground).opacity(0.9))
            .shadow(color: Self.green.opacity(0.6), radius: 7)
          Circle().stroke(Self.green.opacity(0.9), lineWidth: 1.5)
          VStack(spacing: 1) {
            Text(vitals.fitnessAge.map(GermanFormat.decimal) ?? "–")
              .font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
            Text(tr("FITNESSALTER")).font(.system(size: 8, weight: .bold)).tracking(1).foregroundStyle(.secondary)
            note(vitals)
              .font(.system(size: 10, weight: .semibold))
              .multilineTextAlignment(.center)
          }
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          // Text bleibt innerhalb des Kreises.
          .frame(width: Self.size * 0.74)
        }
        .frame(width: Self.size, height: Self.size)
        VStack {
          RingHeader(display: display, stacked: true, corners: corners)
          Spacer(minLength: 0)
          HStack {
            RingBadge()
            Spacer(minLength: 0)
          }
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(accessibility(vitals))
    } else {
      RingsMissingView(display: display)
    }
  }

  /// „5,4 Jahre jünger“ (grün) bzw. „1,2 Jahre älter“ (gelb); ohne Wert der Uhr ein Hinweis.
  @ViewBuilder private func note(_ vitals: WidgetSnapshot.Vitals) -> some View {
    if vitals.fitnessAge == nil {
      Text(tr("noch kein Wert")).foregroundStyle(.secondary)
    } else if let younger = vitals.yearsYounger, younger != 0 {
      Text(younger > 0 ? tr("{0} J. jünger", GermanFormat.decimal(younger)) : tr("{0} J. älter", GermanFormat.decimal(-younger)))
        .foregroundStyle(younger > 0 ? Self.green : RingStyle.color(.moderate))
    }
  }

  private func accessibility(_ vitals: WidgetSnapshot.Vitals) -> String {
    guard let age = vitals.fitnessAge else { return tr("Fitnessalter: noch kein Wert der Uhr") }
    var text = tr("Fitnessalter {0} Jahre", GermanFormat.decimal(age))
    if let younger = vitals.yearsYounger, younger != 0 {
      text += younger > 0
        ? tr(", {0} Jahre jünger", GermanFormat.decimal(younger)) : tr(", {0} Jahre älter", GermanFormat.decimal(-younger))
    }
    return text
  }
}

// MARK: - Sperrbildschirm-Widgets (Schlaf, Erholung, Belastung, Stress, Schritte, Zusammenfassungen)

/// Sperrbildschirm-Widgets mit den Werten der Ring-Widgets; eigenes Bündel wegen der Grenze von `WidgetBundleBuilder`.
struct LockWidgets: WidgetBundle {
  var body: some Widget {
    LockSleepWidget()
    LockRecoveryWidget()
    LockStrainWidget()
    LockStressWidget()
    LockStepsWidget()
    LockDailySummaryWidget()
    LockPerformanceWidget()
    LockShortcutWidget()
    ShortcutControls().body
  }
}

enum LockStyle {
  static let stress = Color(red: 1, green: 0.62, blue: 0.25)
  /// Schritte sind eine Menge ohne Bewertung: Violett statt Ampelgrün.
  static let steps = Color.adaptive(light: (0.56, 0.24, 0.72), dark: (0.76, 0.5, 0.95))
  static let kcal = Color(red: 1, green: 0.42, blue: 0.2)
  static let hrv = Color(red: 0.55, green: 0.67, blue: 0.95)
  static let heart = Color(red: 1, green: 0.33, blue: 0.4)
}

/// Farbe nur bei farbiger Darstellung (z. B. StandBy); auf dem Sperrbildschirm zeichnet iOS einfarbig.
private struct LockTint: ViewModifier {
  let color: Color
  @Environment(\.widgetRenderingMode) private var mode

  func body(content: Content) -> some View {
    content.tint(mode == .fullColor ? color : .primary)
  }
}

extension View {
  fileprivate func lockTint(_ color: Color) -> some View { modifier(LockTint(color: color)) }

  /// Sperrbildschirm-Widgets haben nur ein Ziel (iOS): das der gewählten bzw. ersten Anzeige.
  fileprivate func lockWidgetStyle(_ route: AppRoute) -> some View {
    self
      .widgetURL(route.url)
      .containerBackground(for: .widget) { AccessoryWidgetBackground() }
  }
}

/// Runde Sperrbildschirm-Widgets: je Widget ein eigener Standard, die Anzeige ist frei wählbar.
struct LockSleepIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Schlaf"
  @Parameter(title: "Anzeige", default: .sleep) var tile: WidgetTile
  init() {}
}

struct LockRecoveryIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Erholung"
  @Parameter(title: "Anzeige", default: .recovery) var tile: WidgetTile
  init() {}
}

struct LockStrainIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Belastung"
  @Parameter(title: "Anzeige", default: .strain) var tile: WidgetTile
  init() {}
}

struct LockStressIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Stress"
  @Parameter(title: "Anzeige", default: .stress) var tile: WidgetTile
  init() {}
}

struct LockStepsIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Schritte"
  @Parameter(title: "Anzeige", default: .steps) var tile: WidgetTile
  init() {}
}

struct LockSummaryIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Tageszusammenfassung"
  @Parameter(title: "Anzeige 1", default: .sleep) var slot1: WidgetTile
  @Parameter(title: "Anzeige 2", default: .recovery) var slot2: WidgetTile
  @Parameter(title: "Anzeige 3", default: .strain) var slot3: WidgetTile
  init() {}
  var slots: [WidgetTile] { [slot1, slot2, slot3] }
}

struct LockPerformanceIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Leistung"
  @Parameter(title: "Anzeige 1", default: .activeCalories) var slot1: WidgetTile
  @Parameter(title: "Anzeige 2", default: .hrv) var slot2: WidgetTile
  @Parameter(title: "Anzeige 3", default: .heartRate) var slot3: WidgetTile
  init() {}
  var slots: [WidgetTile] { [slot1, slot2, slot3] }
}

/// Kennung, Name und Beschreibung der runden Widgets (Kennungen wie bisher).
private enum LockKind {
  static func kind(_ name: String) -> String { "io.github.hkrb7p794w.coach.widget.lock.\(name)" }
}

struct LockSleepWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("sleep"), intent: LockSleepIntent.self, provider: ConfiguredHomeProvider<LockSleepIntent>()
    ) { entry in
      LockTileView(display: entry.display, tile: entry.config.tile).lockWidgetStyle(entry.config.tile.route)
    }
    .configurationDisplayName("Schlaf")
    .description("Schlaf der letzten Nacht – Anzeige frei wählbar.")
    .supportedFamilies([.accessoryCircular])
  }
}

struct LockRecoveryWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("recovery"), intent: LockRecoveryIntent.self,
      provider: ConfiguredHomeProvider<LockRecoveryIntent>()
    ) { entry in
      LockTileView(display: entry.display, tile: entry.config.tile).lockWidgetStyle(entry.config.tile.route)
    }
    .configurationDisplayName("Erholung")
    .description("Erholung von heute – Anzeige frei wählbar.")
    .supportedFamilies([.accessoryCircular])
  }
}

struct LockStrainWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("strain"), intent: LockStrainIntent.self, provider: ConfiguredHomeProvider<LockStrainIntent>()
    ) { entry in
      LockTileView(display: entry.display, tile: entry.config.tile).lockWidgetStyle(entry.config.tile.route)
    }
    .configurationDisplayName("Belastung")
    .description("Belastung von heute (0–21) – Anzeige frei wählbar.")
    .supportedFamilies([.accessoryCircular])
  }
}

struct LockStressWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("stress"), intent: LockStressIntent.self, provider: ConfiguredHomeProvider<LockStressIntent>()
    ) { entry in
      LockTileView(display: entry.display, tile: entry.config.tile).lockWidgetStyle(entry.config.tile.route)
    }
    .configurationDisplayName("Stress")
    .description("Stress-Durchschnitt von heute (0–100) – Anzeige frei wählbar.")
    .supportedFamilies([.accessoryCircular])
  }
}

struct LockStepsWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("steps"), intent: LockStepsIntent.self, provider: ConfiguredHomeProvider<LockStepsIntent>()
    ) { entry in
      LockTileView(display: entry.display, tile: entry.config.tile).lockWidgetStyle(entry.config.tile.route)
    }
    .configurationDisplayName("Schritte")
    .description("Schritte von heute mit Ziel 10.000 – Anzeige frei wählbar.")
    .supportedFamilies([.accessoryCircular])
  }
}

/// Ein Wert rund: Ring (Stress als offener Bogen), Symbol und Wert.
struct LockTileView: View {
  let display: WidgetSnapshot.Display?
  let tile: WidgetTile

  var body: some View {
    if let display {
      let value = tile.value(in: display)
      Group {
        if value.isBar {
          label(value.short, size: 17)
        } else if tile == .stress {
          Gauge(value: value.fraction ?? 0) {
            Image(systemName: tile.symbol)
          } currentValueLabel: {
            label(value.short)
          }
          .gaugeStyle(.accessoryCircular)
        } else {
          Gauge(value: value.fraction ?? 0) {
            Text(tile.title)
          } currentValueLabel: {
            label(value.short)
          }
          .gaugeStyle(.accessoryCircularCapacity)
        }
      }
      .lockTint(value.tint)
      .widgetAccentable()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(tile.title) \(value.value)")
    } else {
      VStack(spacing: 1) {
        Image(systemName: tile.symbol).font(.system(size: 12, weight: .semibold))
        Text("–").font(.system(size: 14, weight: .bold))
      }
      .accessibilityLabel(tr("{0}: AIronLudi öffnen", tile.title))
    }
  }

  private func label(_ text: String, size: CGFloat = 13) -> some View {
    VStack(spacing: 0) {
      Image(systemName: tile.symbol).font(.system(size: size - 2, weight: .semibold))
      Text(text).font(.system(size: size, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
    .padding(.horizontal, 4)
  }
}

/// Drei Werte nebeneinander mit Trennlinien (Zusammenfassung und Leistung).
private struct LockColumns: View {
  let display: WidgetSnapshot.Display?
  let slots: [WidgetTile]
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    if let display {
      HStack(spacing: 0) {
        ForEach(Array(slots.filter { $0 != .hidden }.enumerated()), id: \.offset) { index, tile in
          let value = tile.value(in: display)
          if index > 0 {
            Rectangle().fill(.primary.opacity(0.3)).frame(width: 0.5).padding(.vertical, 6)
          }
          VStack(spacing: 3) {
            Image(systemName: tile.symbol).font(.system(size: 15, weight: .semibold))
              .foregroundStyle(mode == .fullColor ? value.tint : .primary)
              .widgetAccentable()
            Text(value.short).font(.system(size: 14, weight: .bold)).monospacedDigit().lineLimit(1)
              .minimumScaleFactor(0.6)
            if value.isBar { LockBar(fraction: value.fraction).padding(.horizontal, 6) }
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(tile.title) \(value.value)")
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      Text(tr("AIronLudi öffnen")).font(.caption.bold())
    }
  }
}

/// Drei frei wählbare Werte (Standard: Schlaf, Erholung, Belastung).
struct LockDailySummaryWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("summary"), intent: LockSummaryIntent.self,
      provider: ConfiguredHomeProvider<LockSummaryIntent>()
    ) { entry in
      LockColumns(display: entry.display, slots: entry.config.slots).lockWidgetStyle(entry.config.slot1.route)
    }
    .configurationDisplayName("Tageszusammenfassung")
    .description("Drei Werte frei wählbar – Standard: Schlaf, Erholung, Belastung.")
    .supportedFamilies([.accessoryRectangular])
  }
}

/// Drei frei wählbare Werte (Standard: Aktivkalorien, HRV, Ø Puls).
struct LockPerformanceWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: LockKind.kind("performance"), intent: LockPerformanceIntent.self,
      provider: ConfiguredHomeProvider<LockPerformanceIntent>()
    ) { entry in
      LockColumns(display: entry.display, slots: entry.config.slots).lockWidgetStyle(entry.config.slot1.route)
    }
    .configurationDisplayName("Leistung")
    .description("Drei Werte frei wählbar – Standard: Aktivkalorien, HRV, Ø Puls.")
    .supportedFamilies([.accessoryRectangular])
  }
}

// MARK: - Vorschau in der Widget-Galerie

enum SampleSnapshot {
  static let value = WidgetSnapshot(
    createdAt: .now, day: CalendarDay(date: .now),
    today: .init(
      level: .normal, headline: tr("Normal trainieren"),
      sessions: [.init(title: "Push", target: tr("6 Übungen"), done: false, symbol: "dumbbell")],
      week: tr("2/4 Einheiten · 95 min"), weekFraction: 0.5),
    nutrition: .init(
      kcal: 1_450, kcalTarget: 2_400, protein: 95, proteinTarget: 150, waterMilliliters: 1_250, waterTarget: 2_500,
      lastMeal: .init(title: tr("Mittagessen"), at: .now, kcal: 680),
      meals: [
        .init(category: .breakfast, kcal: 520, target: 600), .init(category: .lunch, kcal: 680, target: 840),
        .init(category: .dinner, kcal: 0, target: 720), .init(category: .snack, kcal: 250, target: 240),
      ], carbs: 180, carbsTarget: 310, fat: 48, fatTarget: 75),
    gym: .init(
      next: "Push", nextDetail: tr("6 Übungen · ca. 55 min"), running: false, runningTitle: nil,
      last: .init(title: "Pull", day: CalendarDay(date: .now).adding(days: -2), sets: 18, volumeKg: 7_400),
      weekDone: 1, weekPlanned: 3),
    health: [
      .init(metric: .bodyBattery, value: "72", gauge: 72, status: .normal, note: tr("Im üblichen Bereich")),
      .init(metric: .sleep, value: "7,4 h", gauge: nil, status: .good, note: tr("Über deinem Bedarf")),
      .init(metric: .hrv, value: "58 ms", gauge: nil, status: .normal, note: tr("Im Bereich der Baseline")),
    ]
  ).withStreak()
}

extension WidgetSnapshot {
  /// Beispiel-Serie für die Vorschau in der Widget-Galerie.
  fileprivate func withStreak() -> WidgetSnapshot {
    var copy = self
    copy.streak = Streak(days: 34, activeToday: true)
    let plan: [(String, String, String)?] = [
      (tr("Lockerer Lauf"), "45 min", "figure.run"), ("Pull", tr("6 Übungen"), "dumbbell"), nil,
      (tr("Schwimmen"), "2.000 m", "figure.pool.swim"), (tr("Lange Radeinheit"), "150 min", "figure.outdoor.cycle"),
      (tr("Longrun"), "16 km", "figure.run"), nil,
    ]
    copy.upcoming = plan.enumerated().map { index, item in
      PlannedDay(
        day: day.adding(days: index + 1),
        sessions: item.map { [Session(title: $0.0, target: $0.1, done: false, symbol: $0.2)] } ?? [])
    }
    copy.races = [
      Race(name: tr("Halbmarathon"), day: day.adding(days: 42), detail: tr("Halbmarathon"), main: false),
      Race(name: "Triathlon", day: day.adding(days: 133), detail: tr("Triathlon Mitteldistanz"), main: true),
    ]
    copy.mealStreak = Streak(days: 34, activeToday: true)
    copy.vitals = Vitals(
      recovery: "87 %", recoveryFraction: 0.87, recoveryStatus: .good, strain: "15,6", strainFraction: 15.6 / 21,
      strainStatus: .moderate, sleep: "82", sleepFraction: 0.82, sleepStatus: .good, hrv: 52,
      activeKilocalories: 2_300, fitnessAge: 25.6, age: 31, steps: 5_283, stress: 31, averageHeartRate: 74)
    return copy
  }
}
