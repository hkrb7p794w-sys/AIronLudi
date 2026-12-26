import ActivityKit
import AppIntents
import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit
import app_links
import workmanager_apple

#if canImport(AlarmKit)
  import AlarmKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications: Antippen, Aktionen und Anzeige im Vordergrund laufen über diesen Delegate.
    UNUserNotificationCenter.current().delegate = self
    // Knöpfe am Sperrbildschirm und im Kontrollzentrum: wie ein Link `coach://open/…` an Dart (app_links hält ihn beim
    // Start fest, bis Dart zuhört).
    AppSectionHandoff.connect { AppLinks.shared.handleLink(url: $0) }
    // Hintergrundabruf (workmanager → BGAppRefreshTask, Kennung wie in der Swift-App): eigene Flutter-Engine mit allen
    // Plugins und der Widget-Brücke, frühestens alle 2 Stunden.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      if let registrar = registry.registrar(forPlugin: "WidgetBridge") {
        WidgetBridge.register(messenger: registrar.messenger())
      }
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "io.github.hkrb7p794w.coach.refresh", earliestBeginInSeconds: NSNumber(value: 2 * 3600))
    // Wartende Fotos nachtragen (BGProcessingTask mit Netz): Dart plant ihn, sobald ein Foto automatisch eingetragen
    // werden soll (`BackgroundRefresh.scheduleMeals`).
    WorkmanagerPlugin.registerBGProcessingTask(withIdentifier: "io.github.hkrb7p794w.coach.meals")
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "WidgetBridge") {
      WidgetBridge.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AlarmBridge") {
      let messenger = registrar.messenger()
      MainActor.assumeIsolated { AlarmBridge.register(messenger: messenger) }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ActivityBridge") {
      let messenger = registrar.messenger()
      MainActor.assumeIsolated { ActivityBridge.register(messenger: messenger) }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FileBridge") {
      FileBridge.shared.register(messenger: registrar.messenger())
      registrar.addSceneDelegate(FileBridge.shared)
    }
  }
}

/// Kanal `aironludi/files`: Dateien, die die App über „Öffnen in“ bzw. „Teilen › AIronLudi“ bekommt (GPX-Strecken,
/// ZIP mit GPX; Dokumenttypen in Info.plist). iOS kopiert sie nach `Documents/Inbox`; von dort kommen sie in einen
/// eigenen Ordner unter `tmp/incoming`, Dart holt sie mit `take` ab und erfährt über `arrived` von neuen. Was beim Start
/// an diesem Delegate vorbeigeht (ein anderes Plugin übernimmt den Start), liegt noch in der Inbox und kommt beim
/// nächsten `take` mit.
final class FileBridge: NSObject, FlutterSceneLifeCycleDelegate {
  static let shared = FileBridge()

  private var channel: FlutterMethodChannel?
  private var pending: [[String: String]] = []

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "aironludi/files", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "take":
        self.collectInbox()
        result(self.pending)
        self.pending = []
      case "pickBackupFolder":
        MainActor.assumeIsolated { BackupFolder.shared.pick(result) }
      case "writeBackup":
        BackupFolder.write(call.arguments as? [String: String] ?? [:], result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  // Start der App über eine Datei.
  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    if let contexts = connectionOptions?.urlContexts { receive(contexts) }
    // Nicht als erledigt melden: Links und Schnellaktionen beim Start brauchen die anderen Plugins weiterhin.
    return false
  }

  // Datei, während die App läuft.
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    receive(URLContexts)
  }

  @discardableResult
  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let files = contexts.map { $0.url }.filter { $0.isFileURL }.compactMap { Self.copyIn($0) }
    guard !files.isEmpty else { return false }
    pending.append(contentsOf: files)
    channel?.invokeMethod("arrived", arguments: nil)
    return true
  }

  private static var inbox: URL? {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
      .appendingPathComponent("Inbox", isDirectory: true)
  }

  private func collectInbox() {
    guard let inbox = Self.inbox,
      let urls = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)
    else { return }
    pending.append(contentsOf: urls.compactMap { Self.copyIn($0) })
  }

  /// Kopie in einen eigenen Temp-Ordner (der Name bleibt); die Kopie von iOS in der Inbox wird danach entfernt.
  private static func copyIn(_ url: URL) -> [String: String]? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let manager = FileManager.default
    let name = url.lastPathComponent
    let folder = manager.temporaryDirectory
      .appendingPathComponent("incoming", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let target = folder.appendingPathComponent(name)
    do {
      try manager.createDirectory(at: folder, withIntermediateDirectories: true)
      try manager.copyItem(at: url, to: target)
    } catch {
      return nil
    }
    if let inbox = inbox,
      url.resolvingSymlinksInPath().path.hasPrefix(inbox.resolvingSymlinksInPath().path + "/")
    {
      try? manager.removeItem(at: url)
    }
    return ["path": target.path, "name": name]
  }
}

/// Sprache der App für Texte, die nicht aus Dart kommen (Siri ohne Antwort, Wecker). Kommt mit dem Neuladen der Widgets.
nonisolated enum NativeLanguage {
  private static let key = "native.language"

  static var stored: String? {
    get { UserDefaults.standard.string(forKey: key) }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
}

/// Kanal `aironludi/widgets`: gemeinsamer Speicher mit den Widgets (App Group). Die Gruppe ermittelt Dart aus dem
/// Provisioning-Profil (`AppGroupProfile`), hier nur Profil lesen, Ordner auflösen, Warteschlange koordiniert ändern
/// und Widgets neu laden (wie `WidgetStore` und `WidgetPublisher` der Swift-App).
enum WidgetBridge {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "aironludi/widgets", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "profile":
        let url = Bundle.main.bundleURL.appendingPathComponent("embedded.mobileprovision")
        if let data = try? Data(contentsOf: url) {
          result(FlutterStandardTypedData(bytes: data))
        } else {
          result(nil)
        }
      case "containerPath":
        guard let group = arguments["group"] as? String else { return result(nil) }
        result(FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.path)
      case "removeQueueEntries":
        guard let path = arguments["path"] as? String, let ids = arguments["ids"] as? [String] else {
          return result(FlutterError(code: "arguments", message: "path und ids fehlen", details: nil))
        }
        removeQueueEntries(at: URL(fileURLWithPath: path), ids: Set(ids))
        result(nil)
      case "reload":
        if let language = arguments["language"] as? String { NativeLanguage.stored = language }
        WidgetCenter.shared.reloadAllTimelines()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Lesen, ändern, schreiben unter Dateikoordination: Das Widget kann gleichzeitig Wasser eintragen.
  private static func removeQueueEntries(at url: URL, ids: Set<String>) {
    var coordinationError: NSError?
    NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
      guard let data = try? Data(contentsOf: url),
        var queue = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        let entries = queue["entries"] as? [[String: Any]]
      else { return }
      queue["entries"] = entries.filter { entry in !ids.contains(entry["id"] as? String ?? "") }
      if let changed = try? JSONSerialization.data(withJSONObject: queue) {
        try? changed.write(to: url, options: .atomic)
      }
    }
  }
}

// MARK: - Kurzbefehl „Daten aktualisieren“

/// Holt neue Werte und versorgt die Widgets, ohne die App zu öffnen. Gedacht für eine Automation der Kurzbefehle-App
/// (z. B. täglich kurz nach dem Aufstehen, „Sofort ausführen“): Den Hintergrundabruf startet iOS nach eigenem Ermessen,
/// eine Automation dagegen zur gewählten Zeit. Läuft im Prozess der App; iOS startet sie dafür im Hintergrund.
struct RefreshDataIntent: AppIntent {
  static let title: LocalizedStringResource = "Daten aktualisieren"
  static let description = IntentDescription(
    "Holt neue Werte von Garmin, WHOOP und Health und aktualisiert die Widgets, ohne AIronLudi zu öffnen.")
  static let openAppWhenRun = false

  init() {}

  func perform() async throws -> some IntentResult {
    _ = await ShortcutRefresh.run()
    return .result()
  }
}

// MARK: - Siri: „Was steht heute an“ und „Mahlzeit eintragen“

/// Liest Plan, Tagesampel und Kalorien von heute vor, ohne die App zu öffnen (`VoiceShortcuts` in Dart).
struct TodayPlanIntent: AppIntent {
  static let title: LocalizedStringResource = "Was steht heute an"
  static let description = IntentDescription("Liest die Einheiten, die Tagesampel und die Kalorien von heute vor.")
  static let openAppWhenRun = false

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "today", text: "")
    return .result(dialog: "\(answer)")
  }
}

/// Trägt eine gesagte Mahlzeit ein: Die KI schätzt Mengen und Nährwerte wie beim Erfassen per Text. App-Kurzbefehle
/// erlauben keinen freien Text in der Phrase; Siri fragt deshalb nach („Was hast du gegessen?“).
struct LogMealIntent: AppIntent {
  static let title: LocalizedStringResource = "Mahlzeit eintragen"
  static let description = IntentDescription(
    "Trägt ein, was du gegessen hast. Die KI schätzt Mengen und Nährwerte, die Uhrzeit ist jetzt.")
  static let openAppWhenRun = false

  @Parameter(title: "Mahlzeit", requestValueDialog: IntentDialog("Was hast du gegessen?"))
  var meal: String

  static var parameterSummary: some ParameterSummary { Summary("\(\.$meal) eintragen") }

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "meal", text: meal)
    return .result(dialog: "\(answer)")
  }
}

/// Erholung, Schlaf, Werte der Nacht und Tagesampel vorlesen.
struct RecoveryIntent: AppIntent {
  static let title: LocalizedStringResource = "Wie bin ich erholt"
  static let description = IntentDescription("Liest Erholung, Schlaf, HRV, Ruhepuls und die Tagesampel vor.")
  static let openAppWhenRun = false

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "recovery", text: "")
    return .result(dialog: "\(answer)")
  }
}

/// Kalorien gegessen und übrig, Eiweiß und Wasser von heute vorlesen.
struct NutritionStatusIntent: AppIntent {
  static let title: LocalizedStringResource = "Was kann ich noch essen"
  static let description = IntentDescription("Liest Kalorien, Eiweiß und Wasser von heute vor, mit dem Rest zum Ziel.")
  static let openAppWhenRun = false

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "nutrition", text: "")
    return .result(dialog: "\(answer)")
  }
}

/// Fortschritt der Woche, Krafteinheiten und Serie vorlesen.
struct WeekIntent: AppIntent {
  static let title: LocalizedStringResource = "Wie läuft meine Woche"
  static let description = IntentDescription("Liest Einheiten und Minuten der Woche, Krafteinheiten und die Serie vor.")
  static let openAppWhenRun = false

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "week", text: "")
    return .result(dialog: "\(answer)")
  }
}

/// Wassermengen zum Sagen („Ein Glas Wasser …“); App-Kurzbefehle erlauben in der Phrase nur feste Auswahlwerte.
enum WaterAmount: String, AppEnum {
  case glass, smallBottle, bottle, liter

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Menge"
  static let caseDisplayRepresentations: [WaterAmount: DisplayRepresentation] = [
    .glass: DisplayRepresentation(title: "Ein Glas", subtitle: "250 ml", synonyms: ["Glas", "ein Glas"]),
    .smallBottle: DisplayRepresentation(
      title: "Eine kleine Flasche", subtitle: "330 ml", synonyms: ["kleine Flasche", "eine kleine Flasche"]),
    .bottle: DisplayRepresentation(title: "Eine Flasche", subtitle: "500 ml", synonyms: ["Flasche", "eine Flasche"]),
    .liter: DisplayRepresentation(title: "Ein Liter", subtitle: "1000 ml", synonyms: ["Liter", "einen Liter"]),
  ]

  var milliliters: Int {
    switch self {
    case .glass: 250
    case .smallBottle: 330
    case .bottle: 500
    case .liter: 1000
    }
  }
}

/// Wasser eintragen, ohne die App zu öffnen.
struct LogWaterIntent: AppIntent {
  static let title: LocalizedStringResource = "Wasser eintragen"
  static let description = IntentDescription("Trägt Wasser im Ernährungstagebuch ein und sagt, wie viel du heute getrunken hast.")
  static let openAppWhenRun = false

  @Parameter(title: "Menge", requestValueDialog: IntentDialog("Wie viel Wasser? Ein Glas, eine Flasche oder ein Liter?"))
  var amount: WaterAmount

  static var parameterSummary: some ParameterSummary { Summary("\(\.$amount) Wasser eintragen") }

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "water", text: String(amount.milliliters))
    return .result(dialog: "\(answer)")
  }
}

/// Gewicht eintragen (eine Wägung je Tag, die neue ersetzt die alte).
struct LogWeightIntent: AppIntent {
  static let title: LocalizedStringResource = "Gewicht eintragen"
  static let description = IntentDescription("Trägt dein Gewicht von heute ein und vergleicht es mit der letzten Wägung.")
  static let openAppWhenRun = false

  @Parameter(title: "Gewicht in kg", requestValueDialog: IntentDialog("Wie viel wiegst du?"))
  var kilograms: Double

  static var parameterSummary: some ParameterSummary { Summary("\(\.$kilograms) kg eintragen") }

  init() {}

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let answer = await SiriRequest.run(kind: "weight", text: String(kilograms))
    return .result(dialog: "\(answer)")
  }
}

/// Öffnet einen Bereich der App über denselben Link wie die Widgets und Schnellaktionen.
struct OpenSectionIntent: AppIntent {
  static let title: LocalizedStringResource = "Bereich öffnen"
  static let description = IntentDescription("Öffnet AIronLudi direkt beim gewählten Bereich.")

  @Parameter(title: "Bereich")
  var section: AppSection

  static var parameterSummary: some ParameterSummary { Summary("\(\.$section) öffnen") }

  init() {}

  func perform() async throws -> some IntentResult & OpensIntent {
    return .result(opensIntent: OpenURLIntent(section.url))
  }
}

/// Stellt die Kurzbefehle ohne Einrichtung in der Kurzbefehle-App und für Siri bereit (höchstens 10).
struct AIronLudiShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: TodayPlanIntent(),
      phrases: [
        "Was steht heute an in \(.applicationName)",
        "Was steht heute in \(.applicationName) auf dem Plan",
        "\(.applicationName) Plan für heute",
      ],
      shortTitle: "Was steht heute an",
      systemImageName: "calendar")
    AppShortcut(
      intent: RecoveryIntent(),
      phrases: [
        "Wie bin ich erholt laut \(.applicationName)",
        "Wie ist meine Erholung in \(.applicationName)",
        "\(.applicationName) Erholung",
      ],
      shortTitle: "Wie bin ich erholt",
      systemImageName: "heart")
    AppShortcut(
      intent: NutritionStatusIntent(),
      phrases: [
        "Was kann ich heute noch essen laut \(.applicationName)",
        "Wie viele Kalorien habe ich noch in \(.applicationName)",
        "\(.applicationName) Kalorien",
      ],
      shortTitle: "Was kann ich noch essen",
      systemImageName: "chart.pie")
    AppShortcut(
      intent: WeekIntent(),
      phrases: ["Wie läuft meine Woche in \(.applicationName)", "\(.applicationName) Wochenstand"],
      shortTitle: "Wie läuft meine Woche",
      systemImageName: "calendar.badge.checkmark")
    AppShortcut(
      intent: LogMealIntent(),
      phrases: [
        "Mahlzeit in \(.applicationName) eintragen",
        "Essen in \(.applicationName) eintragen",
        "In \(.applicationName) eintragen, was ich gegessen habe",
      ],
      shortTitle: "Mahlzeit eintragen",
      systemImageName: "fork.knife")
    AppShortcut(
      intent: LogWaterIntent(),
      phrases: [
        "\(\.$amount) Wasser in \(.applicationName) eintragen",
        "Wasser in \(.applicationName) eintragen",
        "Ich habe getrunken in \(.applicationName)",
      ],
      shortTitle: "Wasser eintragen",
      systemImageName: "drop")
    AppShortcut(
      intent: LogWeightIntent(),
      phrases: ["Gewicht in \(.applicationName) eintragen", "Ich habe mich gewogen in \(.applicationName)"],
      shortTitle: "Gewicht eintragen",
      systemImageName: "scalemass")
    AppShortcut(
      intent: OpenSectionIntent(),
      phrases: [
        "\(\.$section) in \(.applicationName) öffnen",
        "\(.applicationName) \(\.$section)",
        "Öffne \(\.$section) in \(.applicationName)",
      ],
      shortTitle: "Bereich öffnen",
      systemImageName: "square.grid.2x2")
    AppShortcut(
      intent: RefreshDataIntent(),
      phrases: ["\(.applicationName) aktualisieren", "Daten in \(.applicationName) aktualisieren"],
      shortTitle: "Daten aktualisieren",
      systemImageName: "arrow.clockwise")
  }
}

/// Siri-Anfrage in einer eigenen Flutter-Engine ohne Oberfläche (wie `ShortcutRefresh`): Dart (`siriShortcut` in
/// `voice_shortcuts.dart`) holt die Anfrage über `aironludi/siri` (`input`), antwortet mit dem gesprochenen Satz
/// (`answer`), versorgt danach die Widgets und meldet `finished`; dann endet die Engine. Eine Anfrage zurzeit.
@MainActor
enum SiriRequest {
  /// So lange wartet Siri höchstens auf die Antwort; die Auswertung einer Mahlzeit braucht die KI.
  static let waitLimit: TimeInterval = 25
  /// Ein Lauf, der so lange nicht fertig wurde, hing (App angehalten) und wird durch einen neuen ersetzt.
  static let staleAfter: TimeInterval = 120

  private static var engine: FlutterEngine?
  private static var channel: FlutterMethodChannel?
  private static var startedAt = Date.distantPast
  private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  private static var waiting: CheckedContinuation<String, Never>?
  /// Gehört die Zeitgrenze noch zur laufenden Anfrage? (Eine frühere darf keine spätere beantworten.)
  private static var waitingID: UUID?

  static func run(kind: String, text: String) async -> String {
    if engine != nil, Date().timeIntervalSince(startedAt) > staleAfter { stop() }
    if engine != nil { return tr("Einen Moment, ich bin noch bei der letzten Anfrage.") }
    guard start(kind: kind, text: text) else { return tr("AIronLudi konnte gerade nicht starten. Öffne die App.") }
    let id = UUID()
    return await withCheckedContinuation { continuation in
      waiting = continuation
      waitingID = id
      DispatchQueue.main.asyncAfter(deadline: .now() + waitLimit) {
        MainActor.assumeIsolated {
          guard waitingID == id else { return }
          answer(
            kind == "meal"
              ? tr("Das dauert gerade länger. Ich trage es nach, sobald die Auswertung fertig ist.")
              : tr("Das dauert gerade zu lange. Öffne AIronLudi."))
        }
      }
    }
  }

  private static func start(kind: String, text: String) -> Bool {
    let engine = FlutterEngine(name: "aironludi.siri", project: nil, allowHeadlessExecution: true)
    guard
      engine.run(
        withEntrypoint: "siriShortcut",
        libraryURI: "package:aironludi/services/background/voice_shortcuts.dart")
    else { return false }
    GeneratedPluginRegistrant.register(with: engine)
    if let registrar = engine.registrar(forPlugin: "WidgetBridge") {
      WidgetBridge.register(messenger: registrar.messenger())
    }
    let channel = FlutterMethodChannel(name: "aironludi/siri", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "input":
        result(["kind": kind, "text": text])
      case "answer":
        result(nil)
        let spoken = call.arguments as? String ?? ""
        DispatchQueue.main.async { MainActor.assumeIsolated { answer(spoken) } }
      case "finished":
        result(nil)
        // Erst nach der Antwort an Dart: Die Engine endet in `stop`.
        DispatchQueue.main.async { MainActor.assumeIsolated { stop() } }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "AIronLudi: Siri") {
      MainActor.assumeIsolated {
        answer(tr("Das hat zu lange gedauert. Öffne AIronLudi."))
        endBackgroundTask()
      }
    }
    self.engine = engine
    self.channel = channel
    startedAt = Date()
    return true
  }

  private static func answer(_ spoken: String) {
    waiting?.resume(returning: spoken)
    waiting = nil
    waitingID = nil
  }

  private static func stop() {
    answer(tr("Das hat leider nicht geklappt. Öffne AIronLudi und versuche es dort."))
    channel?.setMethodCallHandler(nil)
    channel = nil
    engine?.destroyContext()
    engine = nil
    endBackgroundTask()
  }

  private static func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }
}

/// Abruf des Kurzbefehls in einer eigenen Flutter-Engine ohne Oberfläche (wie der Hintergrundabruf von workmanager):
/// Dart (`shortcutRefresh` in `background_refresh.dart`) ruft ab, versorgt die Widgets und meldet sich über den Kanal
/// `aironludi/refresh`. Kommt ein zweiter Aufruf, während einer läuft, wartet er auf denselben Lauf.
@MainActor
enum ShortcutRefresh {
  /// So lange wartet der Kurzbefehl höchstens (iOS bricht zu lange Aktionen ab). Danach rechnet die Engine weiter,
  /// solange iOS der App Zeit im Hintergrund lässt.
  static let waitLimit: TimeInterval = 15
  /// Ein Lauf, der so lange nicht fertig wurde, hing (App angehalten) und wird durch einen neuen ersetzt.
  static let staleAfter: TimeInterval = 120

  private static var engine: FlutterEngine?
  private static var channel: FlutterMethodChannel?
  private static var startedAt = Date.distantPast
  private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  private static var waiting: [UUID: CheckedContinuation<Bool, Never>] = [:]

  /// `true`, wenn der Lauf innerhalb von [waitLimit] fertig wurde.
  static func run() async -> Bool {
    // Offene App: Sie ruft im Vordergrund selbst ab und versorgt die Widgets beim Verlassen; eine zweite Engine
    // würde nur parallel dieselben Daten schreiben.
    if UIApplication.shared.applicationState == .active { return true }
    if engine != nil, Date().timeIntervalSince(startedAt) > staleAfter { stop() }
    if engine == nil, !start() { return false }
    let id = UUID()
    return await withCheckedContinuation { continuation in
      waiting[id] = continuation
      DispatchQueue.main.asyncAfter(deadline: .now() + waitLimit) {
        MainActor.assumeIsolated { waiting.removeValue(forKey: id)?.resume(returning: false) }
      }
    }
  }

  private static func start() -> Bool {
    let engine = FlutterEngine(name: "aironludi.shortcut", project: nil, allowHeadlessExecution: true)
    guard
      engine.run(
        withEntrypoint: "shortcutRefresh",
        libraryURI: "package:aironludi/services/background/background_refresh.dart")
    else { return false }
    GeneratedPluginRegistrant.register(with: engine)
    if let registrar = engine.registrar(forPlugin: "WidgetBridge") {
      WidgetBridge.register(messenger: registrar.messenger())
    }
    let channel = FlutterMethodChannel(name: "aironludi/refresh", binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      result(nil)
      guard call.method == "finished" else { return }
      let done = call.arguments as? Bool ?? false
      // Erst nach der Antwort an Dart: Die Engine endet in `finish`.
      DispatchQueue.main.async { MainActor.assumeIsolated { finish(done) } }
    }
    // Zeit im Hintergrund über das Ende der Aktion hinaus; läuft sie ab, bleibt die Engine angehalten stehen.
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "AIronLudi: Daten aktualisieren") {
      MainActor.assumeIsolated {
        resumeWaiting(false)
        endBackgroundTask()
      }
    }
    self.engine = engine
    self.channel = channel
    startedAt = Date()
    return true
  }

  private static func finish(_ done: Bool) {
    resumeWaiting(done)
    stop()
  }

  private static func resumeWaiting(_ done: Bool) {
    let continuations = waiting.values
    waiting.removeAll()
    for continuation in continuations { continuation.resume(returning: done) }
  }

  private static func stop() {
    channel?.setMethodCallHandler(nil)
    channel = nil
    engine?.destroyContext()
    engine = nil
    endBackgroundTask()
  }

  private static func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }
}

/// Kanal `aironludi/activities`: Live-Aktivitäten der laufenden Einheit und „Mahlzeiten heute“ (Port von
/// `WorkoutActivityController` und `MealsActivityController`). Die Inhalte rechnet Dart; die Knöpfe der Live-Aktivität
/// (`WorkoutActions`, laufen im Prozess der App) gehen als `workoutAction` an Dart zurück.
@MainActor
enum ActivityBridge {
  private static var channel: FlutterMethodChannel?

  /// iOS beendet Live-Aktivitäten nach etwa acht Stunden. Beim Öffnen der App beginnt die Zeit deshalb neu, sobald
  /// die laufende Aktivität älter ist als das hier.
  static let restartAfter: TimeInterval = 2 * 3600

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "aironludi/activities", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      MainActor.assumeIsolated {
        switch call.method {
        case "updateWorkout":
          updateWorkout(arguments)
          result(nil)
        case "updateMeals":
          updateMeals(arguments)
          result(nil)
        case "updateRide":
          updateRide(arguments)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    WorkoutActions.handler = { action in
      let arguments: [String: Any] =
        switch action {
        case .completeSet: ["action": "completeSet"]
        case .skipRest: ["action": "skipRest"]
        case .weight(let steps): ["action": "weight", "steps": steps]
        case .reps(let delta): ["action": "reps", "steps": delta]
        case .ridePause: ["action": "ridePause"]
        case .rideFuel: ["action": "rideFuel"]
        }
      self.channel?.invokeMethod("workoutAction", arguments: arguments)
    }
  }

  // MARK: Laufende Einheit

  private static func workoutState(_ values: [String: Any]) -> WorkoutActivityAttributes.ContentState? {
    guard let exercise = values["exercise"] as? String, let detail = values["detail"] as? String else { return nil }
    return WorkoutActivityAttributes.ContentState(
      exercise: exercise, detail: detail,
      restEndsAt: (values["restEndsAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
      doneSets: values["doneSets"] as? Int ?? 0, allDone: values["allDone"] as? Bool ?? false,
      weight: values["weight"] as? String, reps: values["reps"] as? String,
      weightStep: values["weightStep"] as? String, repsStep: values["repsStep"] as? String,
      next: values["next"] as? String, layout: values["layout"] as? String,
      setNumber: values["setNumber"] as? Int, setCount: values["setCount"] as? Int,
      setStartedAt: (values["setStartedAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
      heartRate: values["heartRate"] as? Int, heartRateZone: values["heartRateZone"] as? Int)
  }

  /// Aktivitäten, deren Ende schon angestoßen ist. `end` läuft asynchron; bis dahin stehen sie noch in `activities`
  /// und dürfen weder aktualisiert noch als „läuft schon“ gezählt werden – sonst erscheinen zwei Karten.
  private static var ending: Set<String> = []

  private static func live<A: ActivityAttributes>(_ type: A.Type) -> [Activity<A>] {
    Activity<A>.activities.filter {
      ($0.activityState == .active || $0.activityState == .stale) && !ending.contains($0.id)
    }
  }

  private static func end<A: ActivityAttributes>(_ activities: [Activity<A>]) {
    for activity in activities {
      ending.insert(activity.id)
      Task {
        await activity.end(nil, dismissalPolicy: .immediate)
        ending.remove(activity.id)
      }
    }
  }

  /// Nach jeder Änderung der Einheit; ohne Stand (keine Einheit, ausgeschaltet) endet die Aktivität. Läuft die Einheit,
  /// hat sie Vorrang: „Mahlzeiten heute“ endet (Dart startet sie nach der Einheit neu).
  private static func updateWorkout(_ arguments: [String: Any]) {
    let running = live(WorkoutActivityAttributes.self)
    guard let state = (arguments["state"] as? [String: Any]).flatMap(workoutState) else {
      end(running)
      return
    }
    end(live(MealsActivityAttributes.self))
    let content = ActivityContent(state: state, staleDate: nil)
    if let activity = running.first {
      // Doppelte (z. B. aus einem abgebrochenen Start) aufräumen, eine bleibt.
      end(Array(running.dropFirst()))
      Task { await activity.update(content) }
    } else if ActivityAuthorizationInfo().areActivitiesEnabled {
      let title = arguments["title"] as? String ?? ""
      _ = try? Activity.request(attributes: WorkoutActivityAttributes(title: title), content: content)
    }
  }

  // MARK: Fahrt in AIronQuads

  private static func rideState(_ values: [String: Any]) -> RideActivityAttributes.ContentState? {
    guard let headline = values["headline"] as? String else { return nil }
    return RideActivityAttributes.ContentState(
      headline: headline, detail: values["detail"] as? String ?? "", next: values["next"] as? String,
      watts: values["watts"] as? Int, target: values["target"] as? Int, cadence: values["cadence"] as? Int,
      heartRate: values["heartRate"] as? Int, heartRateZone: values["heartRateZone"] as? Int,
      startedAt: (values["startedAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
      elapsed: values["elapsed"] as? Int ?? 0,
      segmentEndsAt: (values["segmentEndsAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
      progress: values["progress"] as? Double, paused: values["paused"] as? Bool ?? false,
      fuel: values["fuel"] as? String, symbol: values["symbol"] as? String, badge: values["badge"] as? String,
      metrics: (values["metrics"] as? [[String: Any]])?.compactMap { metric in
        guard let value = metric["value"] as? String, let caption = metric["caption"] as? String else { return nil }
        return RideActivityAttributes.Metric(
          value: value, caption: caption, spoken: metric["spoken"] as? String ?? caption)
      })
  }

  /// Nach jeder Änderung der Fahrt (gedrosselt in Dart); ohne Stand (keine Fahrt, ausgeschaltet) endet die Aktivität.
  /// Wie die Einheit hat die Fahrt Vorrang vor „Mahlzeiten heute“.
  private static func updateRide(_ arguments: [String: Any]) {
    let running = live(RideActivityAttributes.self)
    guard let state = (arguments["state"] as? [String: Any]).flatMap(rideState) else {
      end(running)
      return
    }
    end(live(MealsActivityAttributes.self))
    let content = ActivityContent(state: state, staleDate: nil)
    if let activity = running.first {
      end(Array(running.dropFirst()))
      Task { await activity.update(content) }
    } else if ActivityAuthorizationInfo().areActivitiesEnabled {
      let title = arguments["title"] as? String ?? ""
      _ = try? Activity.request(attributes: RideActivityAttributes(title: title), content: content)
    }
  }

  // MARK: Mahlzeiten heute

  private static func mealsState(_ values: [String: Any]) -> MealsActivityAttributes.ContentState? {
    guard let meals = values["meals"] as? [[String: Any]] else { return nil }
    return MealsActivityAttributes.ContentState(
      meals: meals.compactMap { meal in
        guard let id = meal["id"] as? String, let title = meal["title"] as? String else { return nil }
        return .init(id: id, title: title, kcal: meal["kcal"] as? Int ?? 0, fraction: meal["fraction"] as? Double)
      },
      streakDays: values["streakDays"] as? Int ?? 0, streakActive: values["streakActive"] as? Bool ?? false,
      kcalRemaining: values["kcalRemaining"] as? Int, headline: values["headline"] as? String,
      nextMealID: values["nextMealID"] as? String, nextMealTitle: values["nextMealTitle"] as? String,
      nextMealAt: (values["nextMealAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
      dayEndsAt: (values["dayEndsAt"] as? Double).map(Date.init(timeIntervalSince1970:)))
  }

  /// Nach jedem neuen Widget-Stand. Starten darf iOS nur, solange die App sichtbar ist; im Hintergrund wird eine
  /// laufende Aktivität nur aktualisiert. Immer höchstens eine Karte: die neueste bleibt, ältere enden.
  private static func updateMeals(_ arguments: [String: Any]) {
    let now = (arguments["now"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .now
    let running = live(MealsActivityAttributes.self).sorted { $0.attributes.startedAt > $1.attributes.startedAt }
    // Vorrang der laufenden Einheit bzw. Fahrt, auch wenn Dart es (älterer Stand) anders sieht.
    let workoutRunning =
      !live(WorkoutActivityAttributes.self).isEmpty || !live(RideActivityAttributes.self).isEmpty
    guard !workoutRunning, let state = (arguments["state"] as? [String: Any]).flatMap(mealsState) else {
      end(running)
      return
    }
    // Ab Mitternacht gilt der Stand als veraltet; die Anzeige zeigt dann einen leeren Tag. Zur nächsten Essenszeit
    // ebenfalls, damit iOS die Karte mit „Zeit fürs …“ neu zeichnet.
    let midnight = state.dayEndsAt ?? Calendar.current.startOfDay(for: now).addingTimeInterval(24 * 3600)
    let staleDate = state.nextMealAt.map { $0 > now ? min($0, midnight) : midnight } ?? midnight
    let content = ActivityContent(state: state, staleDate: staleDate)
    let canStart =
      UIApplication.shared.applicationState != .background && ActivityAuthorizationInfo().areActivitiesEnabled
    if let activity = running.first {
      end(Array(running.dropFirst()))
      guard canStart, now.timeIntervalSince(activity.attributes.startedAt) > restartAfter else {
        Task { await activity.update(content) }
        return
      }
      end([activity])
    }
    guard canStart else { return }
    _ = try? Activity.request(attributes: MealsActivityAttributes(startedAt: now), content: content)
  }
}

/// Kanal `aironludi/alarm`: Wecker zur Aufstehzeit über AlarmKit (iOS 26), Port von `WakeAlarmService`. Ein echter
/// System-Wecker, der auch lautlos und im Fokus klingelt. Unter iOS 18–25 meldet der Kanal `unsupported`; die App zeigt
/// dann den Hinweis auf die Uhr-App. Welcher Wecker der App gehört, merkt sich Dart (`coach.wakeAlarm`).
@MainActor
enum AlarmBridge {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "aironludi/alarm", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      MainActor.assumeIsolated {
        switch call.method {
        case "state": result(state())
        case "alarms": result(alarms())
        case "schedule":
          Task { @MainActor in result(await schedule(arguments)) }
        case "cancel":
          cancel(arguments["id"] as? String)
          result(nil)
        default: result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private static func state() -> String {
    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        switch AlarmManager.shared.authorizationState {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
      }
    #endif
    return "unsupported"
  }

  /// Noch gestellte Wecker (vom System gelöschte oder abgelaufene einmalige fehlen).
  private static func alarms() -> [String] {
    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        return ((try? AlarmManager.shared.alarms) ?? []).map(\.id.uuidString)
      }
    #endif
    return []
  }

  /// Fragt beim ersten Mal nach der Erlaubnis; `false` ohne Erlaubnis oder unter iOS 18–25.
  private static func schedule(_ arguments: [String: Any]) async -> Bool {
    #if canImport(AlarmKit)
      if #available(iOS 26.0, *) {
        guard let raw = arguments["id"] as? String, let id = UUID(uuidString: raw),
          let hour = arguments["hour"] as? Int, let minute = arguments["minute"] as? Int
        else { return false }
        do {
          if AlarmManager.shared.authorizationState != .authorized {
            guard try await AlarmManager.shared.requestAuthorization() == .authorized else { return false }
          }
          let weekdays = (arguments["weekdays"] as? [Int] ?? []).compactMap(IronLudiAlarm.localeWeekday)
          try await IronLudiAlarm.schedule(id: id, hour: hour, minute: minute, weekdays: weekdays)
          return true
        } catch {
          return false
        }
      }
    #endif
    return false
  }

  private static func cancel(_ raw: String?) {
    #if canImport(AlarmKit)
      if #available(iOS 26.0, *), let raw, let id = UUID(uuidString: raw) {
        try? AlarmManager.shared.cancel(id: id)
      }
    #endif
  }
}

#if canImport(AlarmKit)
  /// Keine eigenen Daten am Wecker nötig.
  @available(iOS 26.0, *)
  nonisolated struct IronLudiAlarmMetadata: AlarmMetadata {}

  @available(iOS 26.0, *)
  enum IronLudiAlarm {
    static func schedule(id: UUID, hour: Int, minute: Int, weekdays: [Locale.Weekday]) async throws {
      let schedule = Alarm.Schedule.relative(
        .init(time: .init(hour: hour, minute: minute), repeats: weekdays.isEmpty ? .never : .weekly(weekdays)))
      let stop = AlarmButton(
        text: LocalizedStringResource(stringLiteral: tr("Aus")), textColor: .white, systemImageName: "sun.max.fill")
      let alert = AlarmPresentation.Alert(
        title: LocalizedStringResource(stringLiteral: tr("Guten Morgen – Zeit aufzustehen")), stopButton: stop)
      let attributes = AlarmAttributes<IronLudiAlarmMetadata>(
        presentation: AlarmPresentation(alert: alert), metadata: IronLudiAlarmMetadata(), tintColor: .indigo)
      let configuration = AlarmManager.AlarmConfiguration<IronLudiAlarmMetadata>(
        countdownDuration: nil, schedule: schedule, attributes: attributes, stopIntent: nil, secondaryIntent: nil)
      _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
    }

    /// `Calendar`-Wochentag (1 = Sonntag) in `Locale.Weekday`.
    static func localeWeekday(_ weekday: Int) -> Locale.Weekday? {
      switch weekday {
      case 1: .sunday
      case 2: .monday
      case 3: .tuesday
      case 4: .wednesday
      case 5: .thursday
      case 6: .friday
      case 7: .saturday
      default: nil
      }
    }
  }
#endif

/// Ordner für die automatische Sicherung. Der Zugriff auf einen fremden Ordner gilt nur über ein Lesezeichen
/// (security-scoped bookmark), das die App speichert und vor jedem Schreiben auflöst.
@MainActor
final class BackupFolder: NSObject, UIDocumentPickerDelegate {
  static let shared = BackupFolder()

  private var result: FlutterResult?

  func pick(_ result: @escaping FlutterResult) {
    guard self.result == nil,
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
      var top = scene.keyWindow?.rootViewController
    else { return result(FlutterError(code: "busy", message: tr("Die Auswahl ist gerade nicht möglich."), details: nil)) }
    while let presented = top.presentedViewController { top = presented }
    self.result = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    top.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    result?(nil)
    result = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { result = nil }
    guard let url = urls.first else {
      result?(nil)
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      let bookmark = try url.bookmarkData()
      result?(["name": url.lastPathComponent, "bookmark": bookmark.base64EncodedString()])
    } catch {
      result?(FlutterError(code: "bookmark", message: error.localizedDescription, details: nil))
    }
  }

  /// Erst vollständig neben die alte Datei kopieren, dann tauschen; die bisherige bleibt als „…-vorher.json“.
  nonisolated static func write(_ arguments: [String: String], _ result: @escaping FlutterResult) {
    do {
      guard let bookmark = arguments["bookmark"].flatMap({ Data(base64Encoded: $0) }), let source = arguments["source"],
        let name = arguments["name"], let previousName = arguments["previousName"]
      else { return result(FlutterError(code: "arguments", message: "Angaben fehlen.", details: nil)) }
      var stale = false
      let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
      let scoped = folder.startAccessingSecurityScopedResource()
      defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
      let manager = FileManager.default
      let target = folder.appendingPathComponent(name)
      let previous = folder.appendingPathComponent(previousName)
      let temporary = folder.appendingPathComponent(name + ".tmp")
      try? manager.removeItem(at: temporary)
      try manager.copyItem(at: URL(fileURLWithPath: source), to: temporary)
      if manager.fileExists(atPath: target.path) {
        try? manager.removeItem(at: previous)
        try manager.moveItem(at: target, to: previous)
      }
      try manager.moveItem(at: temporary, to: target)
      let renewed = stale ? (try? folder.bookmarkData()) : nil
      result(renewed?.base64EncodedString())
    } catch {
      result(FlutterError(code: "write", message: error.localizedDescription, details: nil))
    }
  }
}
