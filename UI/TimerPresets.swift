import SwiftUI
import Combine
#if os(watchOS)
import WatchKit
#endif

/// One round button on the watch's All Timers grid: tap it and that timer starts.
struct TimerPreset: Codable, Identifiable {
    var id = UUID()
    var seconds: Int
    /// nil = use this device's default sound stop time.
    var cutoff: AutoDismiss?
    /// nil = use this device's default vibration stop time; -1 = stop with the sound.
    var vibrationSeconds: Int?

    var sound: AutoDismiss { cutoff ?? ChymeStore().defaultAutoDismiss }
    /// nil = vibration stops with the sound.
    var vibration: AutoDismiss? {
        guard let value = vibrationSeconds else { return ChymeStore().defaultVibrationDismiss }
        return value < 0 ? nil : AutoDismiss(seconds: value)
    }

    /// Big text and small caption for the button: "5" / "MIN", "2" / "HR", "45" / "SEC".
    var face: (value: String, unit: String) {
        if seconds < 60 { return ("\(seconds)", "SEC") }
        if seconds % 3600 == 0 { return ("\(seconds / 3600)", "HR") }
        if seconds < 3600 && seconds % 60 == 0 { return ("\(seconds / 60)", "MIN") }
        if seconds < 3600 { return (String(format: "%d:%02d", seconds / 60, seconds % 60), "MIN") }
        return (String(format: "%d:%02d", seconds / 3600, seconds % 3600 / 60), "HR")
    }
    var spoken: String { ClockText.duration(Double(seconds)) }
}

@MainActor
final class PresetStore: ObservableObject {
    static let shared = PresetStore()
    static let standard = [60, 180, 300, 600, 900, 1800, 3600, 7200]
    private static let key = "timerPresets.v1"

    @Published var presets: [TimerPreset] { didSet { save() } }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode([TimerPreset].self, from: data) {
            presets = stored
        } else {
            presets = Self.standard.map { TimerPreset(seconds: $0) }
        }
    }
    func reset() { presets = Self.standard.map { TimerPreset(seconds: $0) } }
    private func save() {
        if let data = try? JSONEncoder().encode(presets) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// The All Timers grid, on both devices. Tap a button to start that timer.
/// Press and hold any button to rearrange: tap a timer, then tap where it
/// should go; the minus badge removes one; Sort puts them shortest first.
struct PresetGrid: View {
    @ObservedObject var store: PresetStore
    let columns: [GridItem]
    let onStart: (TimerPreset) -> Void
    var onCustom: (() -> Void)? = nil
    @State private var arranging = false
    @State private var picked: UUID?
    @State private var bump = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if arranging {
                Text(picked == nil ? "Tap a timer to move it." : "Now tap where it should go.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Sort", systemImage: "arrow.up.arrow.down") {
                        withAnimation { store.presets.sort { $0.seconds < $1.seconds } }
                        picked = nil; bump += 1
                        EventLog.action("tap.presets_sort")
                    }
                    .buttonStyle(.bordered).accessibilityIdentifier("arrange-sort")
                    Button("Done") { withAnimation { arranging = false; picked = nil } }
                        .buttonStyle(.borderedProminent).tint(Theme.on).foregroundStyle(.black)
                        .accessibilityIdentifier("arrange-done")
                }
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(store.presets) { preset in
                    PresetButton(value: preset.face.value, unit: preset.face.unit,
                                 mode: arranging ? (picked == preset.id ? .picked : .arranging) : .normal,
                                 tap: { tapped(preset) },
                                 hold: { hold(preset) },
                                 remove: arranging ? { remove(preset) } : nil)
                        .accessibilityLabel(arranging ? "\(preset.spoken) timer" : "Start \(preset.spoken) timer")
                        .accessibilityIdentifier("preset-\(preset.seconds)")
                }
                if let onCustom, !arranging {
                    PresetButton(value: "+", unit: "CUSTOM", mode: .normal, tap: onCustom, hold: nil, remove: nil)
                        .accessibilityLabel("Custom timer")
                        .accessibilityIdentifier("preset-custom")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: bump)
    }

    private func tapped(_ preset: TimerPreset) {
        guard arranging else { onStart(preset); return }
        if picked == nil { picked = preset.id; bump += 1; return }
        if picked == preset.id { picked = nil; return }
        guard let from = store.presets.firstIndex(where: { $0.id == picked }),
              let to = store.presets.firstIndex(where: { $0.id == preset.id }) else { picked = nil; return }
        withAnimation(.snappy) {
            let moving = store.presets.remove(at: from)
            store.presets.insert(moving, at: to)
        }
        EventLog.action("tap.preset_move", ["seconds": store.presets[to].seconds, "from": from, "to": to])
        picked = nil; bump += 1
    }

    private func hold(_ preset: TimerPreset) {
        withAnimation { arranging = true; picked = preset.id }
        bump += 1
        EventLog.action("tap.presets_arrange")
    }

    private func remove(_ preset: TimerPreset) {
        withAnimation { store.presets.removeAll { $0.id == preset.id } }
        if picked == preset.id { picked = nil }
        bump += 1
    }
}

#if os(watchOS)
/// The watch Timers screen: running timers on top, then the grid of round
/// one-tap presets, like the built-in Timers app, plus Custom and Edit.
struct WatchTimersView: View {
    @EnvironmentObject private var clock: ClockController
    @StateObject private var store = PresetStore.shared
    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Color.clear.frame(height: 0).id("top")
                    ForEach(clock.snapshot.timers) { timer in
                        TimerCard(timer: timer)
                            .padding(.horizontal, 10)
                            .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 16))
                    }
                    Text("All Timers").font(.headline).padding(.top, 2)
                    PresetGrid(store: store, columns: columns, onStart: { preset in
                        start(preset)
                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                    }, onCustom: { clock.path.append("custom") })
                    NavigationLink(value: "presets") {
                        Label("Edit Timers", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                    }.padding(.top, 4)
                }.padding(.horizontal, 4)
            }
        }
        .navigationTitle("Timers")
    }

    private func start(_ preset: TimerPreset) {
        WKInterfaceDevice.current().play(.start)
        EventLog.action("tap.preset", ["seconds": preset.seconds])
        Task { await clock.send(ClockCommand(action: "startTimer", timer: preset.timer())) }
    }
}
#endif

extension TimerPreset {
    func timer() -> ChymeTimer {
        ChymeTimer(label: "Timer", duration: Double(max(1, seconds)), autoDismiss: sound,
                   soundName: ChymeSound.default.name, vibrationDismiss: vibration)
    }
}

/// One round timer button. Press-and-hold starts rearranging.
struct PresetButton: View {
    enum Mode { case normal, arranging, picked }
    let value: String
    let unit: String
    var mode: Mode = .normal
    let tap: () -> Void
    var hold: (() -> Void)?
    var remove: (() -> Void)?
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ring: Color { mode == .picked ? Theme.on : (mode == .arranging ? Theme.neutral : Color.white) }

    var body: some View {
        ZStack {
            Circle().fill(Theme.surface)
            Circle().strokeBorder(ring, style: StrokeStyle(lineWidth: mode == .picked ? 4 : 3,
                                                            dash: mode == .arranging ? [6, 4] : []))
                .padding(3)
            VStack(spacing: -3) {
                Text(value).font(.system(size: 32, weight: .medium, design: .rounded))
                    .minimumScaleFactor(0.5).lineLimit(1)
                Text(unit).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.72))
            }.padding(.horizontal, 12)
        }
        .aspectRatio(1, contentMode: .fit)
        .scaleEffect(mode == .picked ? 1.06 : (pressed ? 0.93 : 1))
        .rotationEffect(.degrees(mode == .arranging && !reduceMotion ? 1.5 : 0))
        .animation(mode == .arranging && !reduceMotion
                   ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .easeOut(duration: 0.12), value: mode)
        .overlay(alignment: .topLeading) {
            if let remove {
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill").font(.system(size: 22))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, Theme.stop)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(value) \(unit.lowercased()) timer")
                .accessibilityIdentifier("remove-\(value)-\(unit)")
            }
        }
        // The whole square around the circle is the target, and one gesture decides
        // tap vs hold: a separate tap and long-press recognizer fought each other and
        // swallowed many taps.
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: 0.5, maximumDistance: 30)
                .onEnded { _ in pressed = false; hold?() }
                .exclusively(before: TapGesture().onEnded { pressed = false; tap() })
        )

        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, tap)
        .accessibilityAction(named: "Rearrange") { hold?() }
    }
}

/// Add, remove, reorder and change the round buttons.
struct PresetsEditorView: View {
    @StateObject private var store = PresetStore.shared
    var body: some View {
        List {
            Section {
                ForEach($store.presets) { $preset in
                    NavigationLink { PresetEditView(preset: $preset) } label: {
                        VStack(alignment: .leading) {
                            Text(preset.spoken).font(.headline).monospacedDigit()
                            Text(AutoDismiss.summary(sound: preset.sound, vibration: preset.vibration ?? preset.sound))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { store.presets.remove(atOffsets: $0) }
                .onMove { store.presets.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("Swipe left to remove. Each button starts its timer with one tap and stops ringing by itself at the time shown.")
            }
            Section {
                Button("Add Timer", systemImage: "plus") {
                    store.presets.append(TimerPreset(seconds: Int(ChymeStore().defaultComplicationDuration)))
                }
                Button("Restore Standard Set", systemImage: "arrow.counterclockwise") { store.reset() }
            }
        }
        .navigationTitle("Edit Timers")
    }
}

struct PresetEditView: View {
    @Binding var preset: TimerPreset
    var body: some View {
        let sound = Binding<AutoDismiss>(get: { preset.sound }, set: { preset.cutoff = $0 })
        let vibration = Binding<AutoDismiss?>(get: { preset.vibration }, set: { preset.vibrationSeconds = $0?.seconds ?? -1 })
        List {
            DurationPicker(seconds: Binding(get: { preset.seconds }, set: { preset.seconds = max(1, $0) }))
            StopTimeRows(sound: sound, vibration: vibration)
        }
        .navigationTitle(preset.spoken)
    }
}
