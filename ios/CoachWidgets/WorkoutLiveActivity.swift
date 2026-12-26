import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct CoachWidgetsBundle: WidgetBundle {
  var body: some Widget {
    WorkoutLiveActivity()
    RideLiveActivity()
    MealsLiveActivity()
    PlanWidgets().body
    RingWidgets().body
    LockWidgets().body
    NutritionHomeWidget()
    MealsHomeWidget()
    HealthHomeWidget()
  }
}

/// Pause und nächster Satz auf dem Sperrbildschirm und in der Dynamic Island, mit „Satz erledigt“ zum Antippen –
/// ohne Entsperren mit verschwitzten Händen.
struct WorkoutLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
      LockScreenView(state: context.state, title: context.attributes.title)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .environment(\.colorScheme, .dark)
        .activityBackgroundTint(Color(white: 0.11).opacity(0.92))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.state.exercise).font(.headline).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.trailing) {
          if Layout(context.state).showsTimer {
            SetClock(state: context.state).font(.title3.bold())
          } else {
            Text(context.state.reps ?? "").font(.title3.bold()).monospacedDigit()
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 8) {
            Text(context.state.detail).font(.subheadline).foregroundStyle(.secondary)
            ActionButtons(state: context.state)
          }
        }
      } compactLeading: {
        // Mit Pulssender der Puls statt der Hantel (Verbesserung 21).
        if let heartRate = context.state.heartRate {
          PulseLabel(heartRate: heartRate, zone: context.state.heartRateZone, showsZone: false)
        } else {
          Image(systemName: "dumbbell.fill")
        }
      } compactTrailing: {
        if Layout(context.state).showsTimer {
          SetClock(state: context.state).frame(maxWidth: 48)
        } else {
          Text(context.state.reps ?? "").monospacedDigit().lineLimit(1).frame(maxWidth: 56)
        }
      } minimal: {
        Image(systemName: "dumbbell.fill")
      }
    }
  }
}

/// Ansicht aus den Einstellungen (`WorkoutActivityLayout` in Dart). Ohne Angabe (ältere Version): beides.
private struct Layout {
  let showsTimer: Bool
  let showsExercise: Bool

  init(_ state: WorkoutActivityAttributes.ContentState) {
    showsTimer = state.layout != "exercise"
    showsExercise = state.layout != "timer"
  }
}

/// Farben der Karte: Satz läuft (grün), Pause (weiß/grau), Belastung wie in den Widgets.
private enum CardStyle {
  static let active = Color(red: 0.3, green: 0.85, blue: 0.6)
  static let rest = Color.white.opacity(0.75)
  static let track = Color.white.opacity(0.14)
}

/// Eine Live-Aktivität ist höchstens 160 Punkte hoch. Aufbau wie bei Trainings-Apps üblich: oben Übung, „Danach“
/// und der Zustand (Satz/Pause/Fertig), in der Mitte Satz, Wiederholungen und Gewicht groß mit der Uhr im Ring
/// (Pause zählt herunter, ein laufender Satz hoch), unten die Knöpfe. Je nach Ansicht nur die Pause oder nur Übung
/// und Satz.
private struct LockScreenView: View {
  let state: WorkoutActivityAttributes.ContentState
  let title: String

  private var resting: Bool { state.restEndsAt.map { $0 > .now } ?? false }
  private var layout: Layout { Layout(state) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Header(state: state, resting: resting)
      if layout.showsExercise {
        HStack(alignment: .center, spacing: 10) {
          if !state.allDone {
            MetricsRow(state: state, resting: resting)
          } else {
            Text(state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
          }
          Spacer(minLength: 4)
          if layout.showsTimer {
            ClockRing(state: state, resting: resting, size: 56)
          }
        }
      } else {
        TimerOnlyView(state: state, resting: resting)
      }
      Controls(state: state, resting: resting, showsSteppers: layout.showsExercise)
    }
  }
}

/// Kopf: Zeichen der App, Übung, „Danach“ und der Zustand als Plakette.
private struct Header: View {
  let state: WorkoutActivityAttributes.ContentState
  let resting: Bool

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "dumbbell.fill")
        .font(.caption.weight(.bold))
        .frame(width: 24, height: 24)
        .background(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1))
        .accessibilityHidden(true)
      Text(state.exercise).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
      if let next = state.next, !state.allDone {
        Text(next.replacingOccurrences(of: tr("Danach: {0}", ""), with: "→ "))
          .font(.caption2.weight(.semibold)).foregroundStyle(CardStyle.active).lineLimit(1)
          .accessibilityLabel(next)
      }
      Spacer(minLength: 4)
      if let heartRate = state.heartRate {
        PulseLabel(heartRate: heartRate, zone: state.heartRateZone, showsZone: true)
      }
      Text(state.allDone ? tr("FERTIG") : resting ? tr("PAUSE") : tr("SATZ"))
        .font(.caption2.weight(.heavy))
        .tracking(1)
        .foregroundStyle(resting ? Color.white : CardStyle.active)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
          (resting ? Color.white.opacity(0.18) : CardStyle.active.opacity(0.2)), in: RoundedRectangle(cornerRadius: 4))
    }
  }
}

/// Puls vom Pulssender: Herz, Schläge pro Minute und (im Kopf der Karte) die Zone klein daneben. Die App schickt den
/// Wert gedrosselt (höchstens alle 5 s, nur bei Änderung um 2 bpm oder neuer Zone).
private struct PulseLabel: View {
  let heartRate: Int
  let zone: Int?
  let showsZone: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 3) {
      Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.red)
      Text("\(heartRate)").font(.subheadline.weight(.bold)).monospacedDigit()
      if showsZone, let zone, zone > 0 {
        Text("Z\(zone)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
    .fixedSize()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibility)
  }

  private var accessibility: String {
    let zoneText = zone.map { $0 == 0 ? tr(", unter Zone 1") : tr(", Zone {0}", $0) } ?? ""
    return tr("Puls {0} Schläge pro Minute{1}", heartRate, zoneText)
  }
}

/// Satz, Wiederholungen und Gewicht groß mit kleiner Beschriftung.
private struct MetricsRow: View {
  let state: WorkoutActivityAttributes.ContentState
  let resting: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 18) {
      if let number = state.setNumber, let count = state.setCount {
        metric(caption: tr("Satz"), accessibility: tr("Satz {0} von {1}", number, count)) {
          HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(number)").foregroundStyle(resting ? Color.white : CardStyle.active)
            Text("/\(count)").foregroundStyle(.secondary)
          }
        }
      }
      if let reps = state.reps {
        let parts = split(reps)
        metric(caption: parts.unit.isEmpty ? tr("Wdh.") : parts.unit, accessibility: reps) { Text(parts.value) }
      }
      if let weight = state.weight {
        let parts = split(weight)
        metric(caption: parts.unit.isEmpty ? "kg" : parts.unit, accessibility: tr("Gewicht {0}", weight)) {
          Text(parts.value)
        }
      }
    }
  }

  /// „80 kg“ → („80“, „kg“); „10 Wdh.“ → („10“, „Wdh.“).
  private func split(_ text: String) -> (value: String, unit: String) {
    guard let space = text.firstIndex(of: " ") else { return (text, "") }
    return (String(text[..<space]), String(text[text.index(after: space)...]))
  }

  private func metric<Content: View>(caption: String, accessibility: String, @ViewBuilder _ content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 1) {
      content().font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.6)
      Text(caption.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibility)
  }
}

/// Uhr im Ring: Pause zählt herunter (weißer Ring), ein laufender Satz zählt hoch (grüner Ring).
private struct ClockRing: View {
  let state: WorkoutActivityAttributes.ContentState
  let resting: Bool
  var size: CGFloat

  var body: some View {
    ZStack {
      Circle().stroke(CardStyle.track, lineWidth: 4)
      Circle().stroke(resting ? CardStyle.rest : CardStyle.active, lineWidth: 4)
      SetClock(state: state)
        .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
        .foregroundStyle(resting ? Color.white : CardStyle.active)
        .padding(.horizontal, 6)
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(resting ? tr("Pause") : tr("Satz läuft"))
  }
}

/// Pause: Restzeit; sonst die Zeit seit Beginn des Satzes; ohne Angaben „Los“.
private struct SetClock: View {
  let state: WorkoutActivityAttributes.ContentState

  var body: some View {
    if let end = state.restEndsAt, end > .now {
      Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().multilineTextAlignment(.center)
        .lineLimit(1).minimumScaleFactor(0.6)
    } else if let start = state.setStartedAt ?? state.restEndsAt, !state.allDone {
      Text(start, style: .timer).monospacedDigit().multilineTextAlignment(.center).lineLimit(1)
        .minimumScaleFactor(0.6)
    } else {
      Text(state.allDone ? "✓" : tr("Los")).bold()
    }
  }
}

/// Nur die Pause: große Uhr im Ring, daneben, was gleich kommt.
private struct TimerOnlyView: View {
  let state: WorkoutActivityAttributes.ContentState
  let resting: Bool

  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(state.allDone ? tr("Fertig") : resting ? tr("Gleich") : tr("Jetzt"))
          .font(.caption2.weight(.bold))
          .textCase(.uppercase)
          .foregroundStyle(.secondary)
        Text(state.detail).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
      }
      Spacer(minLength: 4)
      ClockRing(state: state, resting: resting, size: 70)
    }
  }
}

/// Unten: Gewicht und Wiederholungen ändern (ohne Entsperren), daneben „Satz erledigt“ bzw. „Pause aus“.
private struct Controls: View {
  let state: WorkoutActivityAttributes.ContentState
  let resting: Bool
  let showsSteppers: Bool

  /// „180 lb“ → „lb“; das Gewicht kommt fertig in den gewählten Einheiten.
  private var weightUnit: String {
    (state.weight ?? "").split(separator: " ").contains("lb") ? "lb" : "kg"
  }

  var body: some View {
    HStack(spacing: 8) {
      if showsSteppers, !state.allDone, state.weight != nil || state.reps != nil {
        if state.weight != nil {
          CompactStepper(
            caption: weightUnit, down: WeightDownIntent(), up: WeightUpIntent(), label: tr("Gewicht"),
            step: state.weightStep ?? tr("einen Schritt"))
        }
        if state.reps != nil {
          CompactStepper(
            caption: (state.repsStep ?? "").hasSuffix("s") ? "s" : tr("Wdh."), down: RepsDownIntent(),
            up: RepsUpIntent(), label: tr("Wiederholungen"), step: state.repsStep ?? "1")
        }
      }
      Spacer(minLength: 0)
      if resting {
        Button(intent: SkipRestIntent()) {
          Image(systemName: "forward.end.fill").frame(width: 36, height: 30)
        }
        .buttonStyle(.bordered)
        .tint(.white)
        .accessibilityLabel(tr("Pause überspringen"))
      }
      if !state.allDone {
        Button(intent: CompleteSetIntent()) {
          Label(tr("Satz"), systemImage: "checkmark").frame(minHeight: 30)
        }
        .buttonStyle(.borderedProminent)
        .tint(CardStyle.active)
        .foregroundStyle(.black)
        .accessibilityLabel(tr("Satz erledigt"))
      }
    }
    .font(.subheadline.weight(.semibold))
  }
}

/// − Einheit + in einer gemeinsamen Fläche.
private struct CompactStepper<Down: LiveActivityIntent, Up: LiveActivityIntent>: View {
  let caption: String
  let down: Down
  let up: Up
  let label: String
  let step: String

  var body: some View {
    HStack(spacing: 0) {
      Button(intent: down) { symbol("minus") }
        .accessibilityLabel(tr("{0} um {1} verringern", label, step))
      Text(caption).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(minWidth: 26)
        .accessibilityHidden(true)
      Button(intent: up) { symbol("plus") }
        .accessibilityLabel(tr("{0} um {1} erhöhen", label, step))
    }
    .buttonStyle(.plain)
    .background(Color.white.opacity(0.12), in: Capsule())
  }

  private func symbol(_ name: String) -> some View {
    Image(systemName: name).font(.footnote.weight(.bold)).frame(width: 32, height: 30).contentShape(Rectangle())
  }
}

private struct ActionButtons: View {
  let state: WorkoutActivityAttributes.ContentState

  var body: some View {
    HStack(spacing: 10) {
      if !state.allDone {
        // Die eine Hauptaktion: gefüllt und über die ganze Breite.
        Button(intent: CompleteSetIntent()) {
          Label(tr("Satz erledigt"), systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 24)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
      }
      if let end = state.restEndsAt, end > .now {
        Button(intent: SkipRestIntent()) {
          Label(tr("Pause aus"), systemImage: "forward.end.fill")
            .frame(maxWidth: state.allDone ? .infinity : nil, minHeight: 24)
        }
        .buttonStyle(.bordered)
        .tint(.white)
        .accessibilityLabel(tr("Pause überspringen"))
      }
    }
    .font(.subheadline.weight(.semibold))
  }
}

// MARK: Fahrt in AIronQuads

/// Laufende Fahrt auf dem Sperrbildschirm und in der Dynamic Island – für Fahrten, bei denen das Telefon gesperrt
/// ist oder eine andere App läuft: Abschnitt und Ziel, Restzeit des Abschnitts, Watt, Trittfrequenz und Puls; Pause
/// bzw. weiter und fällige Verpflegung abhaken ohne Entsperren.
struct RideLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RideActivityAttributes.self) { context in
      RideLockScreenView(state: context.state, title: context.attributes.title)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .environment(\.colorScheme, .dark)
        .activityBackgroundTint(Color(white: 0.11).opacity(0.92))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.state.headline).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        DynamicIslandExpandedRegion(.trailing) {
          RideClock(state: context.state).font(.title3.bold())
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack(alignment: .center, spacing: 8) {
            RideMetrics(state: context.state)
            Spacer(minLength: 0)
            RideControls(state: context.state)
          }
        }
      } compactLeading: {
        if context.state.badge != nil {
          Text(context.state.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        } else if let watts = context.state.watts {
          Text("\(watts) W").monospacedDigit().lineLimit(1)
        } else {
          Image(systemName: "bicycle")
        }
      } compactTrailing: {
        RideClock(state: context.state).frame(maxWidth: 52)
      } minimal: {
        Image(systemName: context.state.symbol ?? "bicycle")
      }
    }
  }
}

/// Aufbau wie die Karte der Gym-Einheit: oben Titel, Puls und Zustand, in der Mitte Abschnitt mit Uhr, darunter der
/// Fortschritt der Fahrt, unten Watt, Trittfrequenz und die Knöpfe. Höchstens 160 Punkte hoch.
private struct RideLockScreenView: View {
  let state: RideActivityAttributes.ContentState
  let title: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Image(systemName: state.symbol ?? "bicycle")
          .font(.caption.weight(.bold))
          .frame(width: 24, height: 24)
          .background(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1))
          .accessibilityHidden(true)
        Text(title).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: 4)
        if let heartRate = state.heartRate {
          PulseLabel(heartRate: heartRate, zone: state.heartRateZone, showsZone: true)
        }
        Text(state.paused ? "PAUSE" : (state.badge ?? tr("Fahrt")).uppercased())
          .font(.caption2.weight(.heavy))
          .tracking(1)
          .foregroundStyle(state.paused ? Color.white : CardStyle.active)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            (state.paused ? Color.white.opacity(0.18) : CardStyle.active.opacity(0.2)),
            in: RoundedRectangle(cornerRadius: 4))
      }
      HStack(alignment: .center, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(state.headline).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
          Text(state.next ?? state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 4)
        RideClock(state: state)
          .font(.system(size: 24, weight: .bold, design: .rounded))
          .foregroundStyle(state.paused ? Color.white : CardStyle.active)
      }
      if let progress = state.progress {
        ProgressView(value: min(max(progress, 0), 1))
          .tint(CardStyle.active)
          .accessibilityLabel(tr("Fortschritt {0} Prozent", Int((min(max(progress, 0), 1) * 100).rounded())))
      }
      HStack(alignment: .center, spacing: 8) {
        RideMetrics(state: state)
        Spacer(minLength: 0)
        RideControls(state: state)
      }
    }
  }
}

/// Restzeit des Abschnitts (zählt herunter); ohne Abschnitt die Fahrzeit (zählt hoch); in der Pause „Pause“.
private struct RideClock: View {
  let state: RideActivityAttributes.ContentState

  var body: some View {
    if state.paused, state.badge != nil {
      // Unterwegs zählt auch in der Pause die Zeit; dass sie steht, sagt das Schild.
      Text(RideClock.format(state.elapsed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityLabel(tr("Pause, {0}", RideClock.format(state.elapsed)))
    } else if state.paused {
      Text("Pause").bold().lineLimit(1).minimumScaleFactor(0.6)
    } else if let end = state.segmentEndsAt, end > .now {
      Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().multilineTextAlignment(.center)
        .lineLimit(1).minimumScaleFactor(0.6)
    } else if let start = state.startedAt {
      Text(start, style: .timer).monospacedDigit().multilineTextAlignment(.center).lineLimit(1)
        .minimumScaleFactor(0.6)
    } else {
      Text(RideClock.format(state.elapsed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
  }

  /// „1:05:09“ bzw. „5:09“.
  static func format(_ seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = seconds / 60 % 60
    let rest = seconds % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
  }
}

/// Watt mit Ziel und Trittfrequenz, unterwegs Pace bzw. Tempo – groß mit kleiner Beschriftung.
private struct RideMetrics: View {
  let state: RideActivityAttributes.ContentState

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 16) {
      if let metrics = state.metrics, !metrics.isEmpty {
        ForEach(metrics, id: \.caption) { item in
          metric(value: item.value, caption: item.caption, accessibility: "\(item.spoken) \(item.value)")
        }
      } else {
        ride
      }
    }
  }

  @ViewBuilder private var ride: some View {
    metric(
      value: state.watts.map { "\($0)" } ?? "–",
      caption: state.target.map { tr("W · Ziel {0}", $0) } ?? tr("Watt"),
      accessibility: wattsLabel)
    if let cadence = state.cadence {
      metric(value: "\(cadence)", caption: tr("U/min"), accessibility: tr("Trittfrequenz {0}", cadence))
    }
  }

  private var wattsLabel: String {
    let now = state.watts.map { tr("{0} Watt", $0) } ?? tr("Keine Leistung")
    return state.target.map { tr("{0}, Ziel {1} Watt", now, $0) } ?? now
  }

  private func metric(value: String, caption: String, accessibility: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.6)
      Text(caption.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        .lineLimit(1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibility)
  }
}

/// Fällige Verpflegung abhaken (nur wenn etwas fällig ist) und Pause bzw. weiterfahren.
private struct RideControls: View {
  let state: RideActivityAttributes.ContentState

  var body: some View {
    HStack(spacing: 8) {
      if let fuel = state.fuel {
        Button(intent: RideFuelIntent()) {
          Label(tr("Erledigt"), systemImage: "fork.knife").frame(minHeight: 30)
        }
        .buttonStyle(.bordered)
        .tint(.white)
        .accessibilityLabel(tr("Verpflegung abhaken: {0}", fuel))
      }
      Button(intent: RidePauseIntent()) {
        Image(systemName: state.paused ? "play.fill" : "pause.fill").frame(width: 36, height: 30)
      }
      .buttonStyle(.borderedProminent)
      .tint(state.paused ? CardStyle.active : Color.white.opacity(0.25))
      .foregroundStyle(state.paused ? Color.black : Color.white)
      .accessibilityLabel(state.paused ? tr("Weiter") : "Pause")
    }
    .font(.subheadline.weight(.semibold))
  }
}
