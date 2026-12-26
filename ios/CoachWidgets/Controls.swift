import AppIntents
import SwiftUI
import WidgetKit

// Knöpfe für den Sperrbildschirm (unten links und rechts statt Taschenlampe und Kamera), das Kontrollzentrum und die
// Aktionstaste (iOS 18), dazu das runde Sperrbildschirm-Widget „Kurzbefehl“ unter der Uhr.

/// Eigenes Bündel wegen der Grenze von `WidgetBundleBuilder`.
struct ShortcutControls: WidgetBundle {
  var body: some Widget {
    LogMealControl()
    PhotoMealControl()
    ScanFoodControl()
    WaterControl()
    StartWorkoutControl()
    RecordControl()
    IndoorControl()
    SectionControl()
  }
}

private enum ControlKind {
  static func kind(_ name: String) -> String { "io.github.hkrb7p794w.coach.control.\(name)" }
}

/// Knopf, der einen Bereich der App öffnet.
@MainActor private func sectionButton(_ section: AppSection) -> some ControlWidgetTemplate {
  ControlWidgetButton(action: OpenAppSectionIntent(section)) {
    Label(section.title, systemImage: section.symbol)
  }
}

struct LogMealControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("logMeal")) { sectionButton(.logMeal) }
      .displayName("Mahlzeit erfassen")
      .description("Öffnet direkt das Erfassen mit Suche und Vorschlägen.")
  }
}

struct PhotoMealControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("photoMeal")) { sectionButton(.photoMeal) }
      .displayName("Mahlzeit fotografieren")
      .description("Öffnet direkt die Kamera, die KI schätzt die Nährwerte.")
  }
}

struct ScanFoodControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("scanFood")) { sectionButton(.scanFood) }
      .displayName("Barcode scannen")
      .description("Öffnet direkt den Scanner für Lebensmittel.")
  }
}

/// Trägt ohne Öffnen der App ein (wie der Knopf im Ernährungs-Widget).
struct WaterControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("water")) {
      ControlWidgetButton(action: AddWaterIntent()) {
        Label(tr("250 ml Wasser"), systemImage: "drop.fill")
      } actionLabel: { isActive in
        if isActive { Text(tr("Eingetragen")) }
      }
    }
    .displayName("250 ml Wasser")
    .description("Trägt ein Glas Wasser ein, ohne die App zu öffnen.")
  }
}

struct StartWorkoutControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("startWorkout")) { sectionButton(.startWorkout) }
      .displayName("Training starten")
      .description("Startet die nächste Gym-Einheit oder setzt die laufende fort.")
  }
}

struct RecordControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("record")) { sectionButton(.record) }
      .displayName("Aufzeichnen")
      .description("Öffnet die Aufzeichnung für Laufen, Gehen und Radfahren.")
  }
}

struct IndoorControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: ControlKind.kind("indoor")) { sectionButton(.indoor) }
      .displayName("AIronQuads")
      .description("Öffnet das Fahren auf dem Smart-Trainer.")
  }
}

struct SectionControlIntent: ControlConfigurationIntent {
  static let title: LocalizedStringResource = "Bereich öffnen"
  static let isDiscoverable = false
  @Parameter(title: "Bereich", default: .health) var section: AppSection
  init() {}
}

/// Frei wählbar: alle Bereiche, auch Morgenbericht, Schlaf, Woche, Trainingsplan und KI-Analyse.
struct SectionControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: ControlKind.kind("section"), intent: SectionControlIntent.self) { config in
      sectionButton(config.section)
    }
    .displayName("Bereich öffnen")
    .description("Öffnet einen Bereich deiner Wahl.")
  }
}

// MARK: - Rundes Widget unter der Uhr

struct LockShortcutIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Kurzbefehl"
  @Parameter(title: "Öffnet", default: .logMeal) var section: AppSection
  init() {}
}

struct LockShortcutEntry: TimelineEntry {
  let date: Date
  let section: AppSection
}

struct LockShortcutProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> LockShortcutEntry { LockShortcutEntry(date: .now, section: .logMeal) }

  func snapshot(for configuration: LockShortcutIntent, in context: Context) async -> LockShortcutEntry {
    LockShortcutEntry(date: .now, section: configuration.section)
  }

  func timeline(for configuration: LockShortcutIntent, in context: Context) async -> Timeline<LockShortcutEntry> {
    Timeline(entries: [LockShortcutEntry(date: .now, section: configuration.section)], policy: .never)
  }
}

struct LockShortcutWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: "io.github.hkrb7p794w.coach.widget.lock.shortcut", intent: LockShortcutIntent.self,
      provider: LockShortcutProvider()
    ) { entry in
      Image(systemName: entry.section.symbol)
        .font(.system(size: 24, weight: .semibold))
        .widgetAccentable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(entry.section.title)
        .widgetURL(entry.section.url)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }
    .configurationDisplayName("Kurzbefehl")
    .description("Öffnet einen Bereich deiner Wahl – Standard: Mahlzeit erfassen.")
    .supportedFamilies([.accessoryCircular])
  }
}
