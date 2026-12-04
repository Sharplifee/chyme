import SwiftUI

struct StopwatchView: View {
    @EnvironmentObject private var clock: ClockController
    @Environment(\.scenePhase) private var scenePhase
    @State private var state: StopwatchState = {
        guard let data = UserDefaults.standard.data(forKey: "stopwatch.v2"),
              let value = try? JSONDecoder().decode(StopwatchState.self, from: data) else { return StopwatchState() }
        return value
    }()
    @State private var preset = 0
    @State private var alertEdits = 0
    @State private var showPreset = false
    @AppStorage("stopwatch.alertEnabled") private var alertEnabled = false
    @AppStorage("stopwatch.alertSeconds") private var alertSeconds = 600
    @AppStorage("stopwatch.alertDismiss") private var alertDismissSeconds = 300
    private var alertDismiss: AutoDismiss { AutoDismiss(seconds: alertDismissSeconds) }
    private var dismissBinding: Binding<AutoDismiss> { Binding(get: { alertDismiss }, set: { alertDismissSeconds = $0.seconds }) }
    @AppStorage("stopwatch.alertSound") private var alertSound = "System"
    /// -1 = vibration stops with the sound.
    @AppStorage("stopwatch.alertVibration") private var alertVibrationSeconds = -1
    private var vibrationBinding: Binding<AutoDismiss?> {
        Binding(get: { alertVibrationSeconds < 0 ? nil : AutoDismiss(seconds: alertVibrationSeconds) },
                set: { alertVibrationSeconds = $0?.seconds ?? -1 })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                TimelineView(.animation(minimumInterval: 0.05, paused: !state.running || scenePhase != .active)) { context in
                    Text(ClockText.duration(state.value(at: context.date), hundredths: true))
                        #if os(watchOS)
                        .font(.system(.title2, design: .rounded, weight: .light))
                        #else
                        .font(.system(size: 64, weight: .ultraLight, design: .rounded))
                        #endif
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("Elapsed time").accessibilityValue(ClockText.duration(state.value(at: context.date)))
                }.padding(.top, 24)
                HStack(spacing: 16) {
                    ClockAction(title: state.running ? "Lap" : "Reset", symbol: state.running ? "flag.fill" : "arrow.counterclockwise", color: .gray) {
                        Task {
                            if state.running { state.lap() }
                            else {
                                if let id = state.alertID, !(await clock.send(ClockCommand(action: "cancelTimer", id: id))) { return }
                                state.reset()
                            }
                            save()
                        }
                    }
                    ClockAction(title: state.running ? "Stop" : "Start", symbol: state.running ? "pause.fill" : "play.fill", color: state.running ? .red : .green) {
                        Task { await toggle() }
                    }
                }
                if !state.running && state.alertID != nil {
                    Text("Stopwatch paused. Its alert is still scheduled. Tap Reset to clear it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if state.preset > 0 { Text("Starting from \(ClockText.duration(state.preset))").font(.footnote).foregroundStyle(.secondary) }
                if !state.running && state.splits.isEmpty {
                    Button("Set Starting Time", systemImage: "dial.medium") { preset = Int(state.preset); showPreset = true }
                        .buttonStyle(.bordered)
                }
                #if os(watchOS)
                NavigationLink("Stopwatch Alert") {
                    Form { alertSettings }.navigationTitle("Stopwatch Alert")
                }.buttonStyle(.bordered)
                #else
                DisclosureGroup("Stopwatch Alert") { alertSettings.padding(.top, 12) }
                    .padding().background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 16))
                #endif
                VStack(spacing: 0) {
                    ForEach(Array(state.lapDurations.enumerated().reversed()), id: \.offset) { index, duration in
                        HStack {
                            Text("Lap \(index + 1)")
                            Spacer()
                            Text(ClockText.duration(duration, hundredths: true)).monospacedDigit()
                        }.font(.body).padding(.vertical, 12)
                        Divider()
                    }
                }
            }.padding().frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle("Stopwatch")
        // Alert settings stay editable while the stopwatch runs: a change re-arms the alert.
        .onChange(of: alertEnabled) { _, _ in alertChanged() }
        .onChange(of: alertSeconds) { _, _ in alertChanged() }
        .onChange(of: alertDismissSeconds) { _, _ in alertChanged() }
        .onChange(of: alertSound) { _, _ in alertChanged() }
        .onChange(of: alertVibrationSeconds) { _, _ in alertChanged() }
        .sheet(isPresented: $showPreset) {
            NavigationStack {
                Form {
                    DurationPicker(seconds: $preset)
                    Button("Set Starting Time") {
                        state.preset = Double(preset); state.reset(); save(); showPreset = false
                    }.disabled(state.alertID != nil)
                }.navigationTitle("Starting Time")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showPreset = false } } }
            }
        }
    }
    private var alertSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Alert at a Time", isOn: $alertEnabled).tint(Theme.on)
            if alertEnabled {
                DurationPicker(seconds: $alertSeconds)
                if state.running && Double(alertSeconds) <= state.value() {
                    Text("That time has already passed on this run. Pick a later time, or it will apply the next time you start.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                NavigationLink { SoundPickerView(selection: $alertSound) } label: { LabeledContent("Sound", value: alertSound).fullRowTap() }
                StopTimeRows(sound: dismissBinding, vibration: vibrationBinding)
            }
        }
    }
    /// Wait until the wheel stops moving, then replace the scheduled alert.
    private func alertChanged() {
        alertEdits += 1
        let edit = alertEdits
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard edit == alertEdits, state.running else { return }
            await rearmAlert()
        }
    }
    private func rearmAlert() async {
        if let id = state.alertID {
            guard await clock.send(ClockCommand(action: "cancelTimer", id: id)) else { return }
            state.alertID = nil
        }
        if alertEnabled {
            let remaining = Double(alertSeconds) - state.value()
            if remaining >= 1 {
                let timer = ChymeTimer(label: "Stopwatch", duration: remaining, autoDismiss: alertDismiss, soundName: alertSound,
                                       vibrationDismiss: vibrationBinding.wrappedValue)
                if await clock.send(ClockCommand(action: "startTimer", timer: timer)) { state.alertID = timer.id }
            }
        }
        EventLog.action("tap.stopwatch_alert_edit", ["enabled": alertEnabled, "at": alertSeconds, "armed": state.alertID != nil])
        save()
    }
    private func save() {
        if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: "stopwatch.v2") }
        #if os(watchOS)
        WatchEngine.shared.refreshComplications()   // the watch face shows the running stopwatch
        #else
        AlarmEngine.shared.stopwatchChanged()       // the Dynamic Island shows the running stopwatch
        #endif
    }
    private func toggle() async {
        if state.running {
            state.pause()
            save()
            if let id = state.alertID {
                guard await clock.send(ClockCommand(action: "cancelTimer", id: id)) else { return }
                state.alertID = nil
            }
        } else {
            if let id = state.alertID {
                guard await clock.send(ClockCommand(action: "cancelTimer", id: id)) else { return }
                state.alertID = nil
            }
            if alertEnabled {
                let remaining = Double(alertSeconds) - state.value()
                guard remaining > 0 else { clock.error = "Choose an alert time later than the stopwatch’s current time."; return }
                let timer = ChymeTimer(label: "Stopwatch", duration: remaining, autoDismiss: alertDismiss, soundName: alertSound,
                                       vibrationDismiss: vibrationBinding.wrappedValue)
                guard await clock.send(ClockCommand(action: "startTimer", timer: timer)) else { return }
                state.alertID = timer.id
            }
            state.start()
        }
        save()
    }
}
