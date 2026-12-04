import SwiftUI

struct TimersView: View {
    var body: some View {
        #if os(watchOS)
        WatchTimersView()
        #else
        TimerFormView()
        #endif
    }
}

/// The full timer form: Crown/wheel duration, label, sound, stop-after, linking.
/// The whole Timers tab on iPhone; the Custom page on the watch.
struct TimerFormView: View {
    var showActive = true
    var dismissOnStart = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var clock: ClockController
    @State private var seconds = Int(ChymeStore().defaultComplicationDuration)
    @State private var label = ""
    @State private var autoDismiss = ChymeStore().defaultAutoDismiss
    @State private var vibrationDismiss = ChymeStore().defaultVibrationDismiss
    @State private var sound = ChymeSound.default.name
    @State private var linked = false
    #if !os(watchOS)
    @StateObject private var presets = PresetStore.shared
    #endif
    var body: some View {
        List {
            #if !os(watchOS)
            if showActive {
                Section {
                    PresetGrid(store: presets,
                               columns: [GridItem(.adaptive(minimum: 78, maximum: 110), spacing: 10)],
                               onStart: { preset in
                                   EventLog.action("tap.preset", ["seconds": preset.seconds])
                                   Task { await clock.send(ClockCommand(action: "startTimer", timer: preset.timer())) }
                               })
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } header: {
                    Text("All Timers")
                } footer: {
                    NavigationLink("Edit Timers") { PresetsEditorView() }
                        .font(.footnote)
                }
            }
            #endif
            if showActive && !clock.snapshot.timers.isEmpty {
                Section("Active Timers") {
                    ForEach(clock.snapshot.timers) { timer in TimerCard(timer: timer) }
                }
            }
            Section {
                DurationPicker(seconds: $seconds)
                TextField("Label", text: $label)
                NavigationLink { SoundPickerView(selection: $sound) } label: { LabeledContent("Sound", value: sound).fullRowTap() }
                StopTimeRows(sound: $autoDismiss, vibration: $vibrationDismiss)
                Toggle("Also on \(DeviceText.other)", isOn: $linked).tint(Theme.on)
                ClockAction(title: "Start Timer", symbol: "play.fill", color: .green) {
                    let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
                    // Runs on this device by itself. "Also on …" starts a linked copy on the other one.
                    let timer = ChymeTimer(label: name.isEmpty ? "Timer" : name, duration: Double(seconds), autoDismiss: autoDismiss, soundName: sound, vibrationDismiss: vibrationDismiss, linked: linked ? true : nil)
                    Task {
                        if await clock.send(ClockCommand(action: "startTimer", timer: timer)), dismissOnStart { dismiss() }
                    }
                }.disabled(seconds == 0).listRowBackground(Color.clear)
            } header: {
                Text("New Timer")
            } footer: {
                Text(linked ? "Starts on both devices. Pausing or cancelling on one does the same on the other."
                            : "Runs on \(DeviceText.here) only. The \(DeviceText.other) is not involved.")
            }
            Section("Quick Set") {
                #if os(watchOS)
                ForEach([60, 180, 300, 600, 900, 1800, 3600], id: \.self) { value in
                    Button(CrownDurations.label(for: Double(value))) { seconds = value }
                }
                #else
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 12) {
                    ForEach([60, 180, 300, 600, 900, 1800, 3600], id: \.self) { value in
                        Button(CrownDurations.label(for: Double(value))) { seconds = value }
                            .buttonStyle(.bordered).frame(minHeight: 44)
                    }
                }.padding(.vertical, 8)
                #endif
            }
        }
        .navigationTitle(showActive ? "Timers" : "Custom")
        .onChange(of: clock.suggestedDuration) { _, value in
            if let value { seconds = value; clock.suggestedDuration = nil }
        }
        .onAppear { if let value = clock.suggestedDuration { seconds = value; clock.suggestedDuration = nil } }
    }
}

struct TimerCard: View {
    @EnvironmentObject private var clock: ClockController
    let timer: ChymeTimer
    @State private var editing = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = timer.remaining(at: context.date)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(timer.label).font(.headline)
                    if timer.isLinked { Image(systemName: "link").font(.caption).foregroundStyle(.secondary).accessibilityLabel("On both devices") }
                    Spacer()
                    if timer.isPaused { Text("Paused").font(.caption.weight(.semibold)).foregroundStyle(.yellow) }
                }
                Text(timer.endsAt == nil && !timer.isPaused ? "Refresh Timer" : ClockText.duration(remaining))
                    .font(.system(.largeTitle, design: .rounded, weight: .light))
                    .monospacedDigit().foregroundStyle(remaining == 0 && timer.endsAt != nil ? Theme.stop : (timer.isPaused ? Theme.neutral : Theme.accent))
                    .contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1)
                    .accessibilityIdentifier("timer-remaining")
                if remaining == 0 && timer.endsAt != nil { Text("Time’s up").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.stop) }
                Text(timer.autoDismiss.isEnabled || timer.vibration.isEnabled
                     ? AutoDismiss.summary(sound: timer.autoDismiss, vibration: timer.vibration) : "Rings until stopped")
                    .font(.caption2).foregroundStyle(.secondary)
                HStack {
                    if remaining > 0 {
                        Button(timer.isPaused ? "Resume" : "Pause", systemImage: timer.isPaused ? "play.fill" : "pause.fill") {
                            Task { await clock.send(ClockCommand(action: timer.isPaused ? "resumeTimer" : "pauseTimer", id: timer.id)) }
                        }.buttonStyle(.bordered).tint(timer.isPaused ? Theme.on : Theme.accent)
                    }
                    Spacer()
                    if remaining > 0 {
                        Button("Edit", systemImage: "slider.horizontal.3") { editing = true }
                            .buttonStyle(.bordered).tint(Theme.neutral)
                            .accessibilityIdentifier("timer-edit")
                    }
                    Button(remaining == 0 ? "Stop" : "Cancel", systemImage: "xmark") {
                        Task { await clock.send(ClockCommand(action: "cancelTimer", id: timer.id)) }
                    }.buttonStyle(.bordered).tint(remaining == 0 ? Theme.stop : Theme.neutral)
                }
                #if os(watchOS)
                .labelStyle(.iconOnly)
                #endif
            }.padding(.vertical, 8)
        }
        .sheet(isPresented: $editing) {
            NavigationStack { TimerEditView(timer: timer) }.environmentObject(clock)
        }
    }
}

/// Change a running timer's name, sound and stop times. It keeps counting.
struct TimerEditView: View {
    @EnvironmentObject private var clock: ClockController
    @Environment(\.dismiss) private var dismiss
    @State var timer: ChymeTimer
    var body: some View {
        Form {
            Section {
                TextField("Label", text: $timer.label)
                NavigationLink { SoundPickerView(selection: $timer.soundName) } label: {
                    LabeledContent("Sound", value: ChymeSound.resolved(timer.soundName)).fullRowTap()
                }
                StopTimeRows(sound: $timer.autoDismiss, vibration: $timer.vibrationDismiss)
            } footer: {
                Text("The timer keeps counting while you change these.")
            }
        }
        .navigationTitle("Edit Timer")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    timer.label = timer.label.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { if await clock.send(ClockCommand(action: "updateTimer", timer: timer)) { dismiss() } }
                }.accessibilityIdentifier("timer-edit-save")
            }
        }
    }
}
