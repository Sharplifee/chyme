import SwiftUI

struct DurationPicker: View {
    @Binding var seconds: Int
    var maximumHours: Int = 23
    private func part(_ divisor: Int, modulus: Int) -> Binding<Int> {
        Binding(get: { seconds / divisor % modulus }, set: { seconds += ($0 - seconds / divisor % modulus) * divisor })
    }
    var body: some View {
        #if os(watchOS)
        CrownDurationPicker(seconds: $seconds, maximumHours: maximumHours)
        #else
        HStack(spacing: 0) {
            column("Hours", short: "hr", value: part(3600, modulus: maximumHours + 1), range: 0..<(maximumHours + 1))
            column("Minutes", short: "min", value: part(60, modulus: 60), range: 0..<60)
            column("Seconds", short: "sec", value: part(1, modulus: 60), range: 0..<60)
        }
        .frame(height: 170)
        #endif
    }
    private func column(_ title: String, short: String, value: Binding<Int>, range: Range<Int>) -> some View {
        VStack(spacing: 0) {
            Picker(title, selection: value) { ForEach(range, id: \.self) { Text("\($0)").tag($0) } }
                .pickerStyle(.wheel).labelsHidden()
                .accessibilityLabel(title)
            Text(short).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct ClockAction: View {
    let title: String
    let symbol: String
    var color: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(color == .white ? Color.black : Color.white)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent).tint(color)
    }
}

struct RepeatPicker: View {
    @Binding var days: Set<Int>
    var body: some View {
        List {
            Button("Every day") { days = Set(1...7) }
            Button("Weekdays") { days = Set(2...6) }
            Button("Never") { days = [] }
            Section {
                ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                    Button {
                        if days.contains(day) { days.remove(day) } else { days.insert(day) }
                    } label: {
                        HStack {
                            Text(Calendar.current.weekdaySymbols[day - 1]).foregroundStyle(.primary)
                            Spacer()
                            if days.contains(day) { Image(systemName: "checkmark").foregroundStyle(.white) }
                        }
                    }.accessibilityValue(days.contains(day) ? "Selected" : "Not selected")
                }
            }
        }.navigationTitle("Repeat")
    }
}

enum StopKind { case sound, vibration }

/// Picks when an alert's sound, or its vibration, stops by itself.
struct AutoDismissPickerView: View {
    var kind: StopKind = .sound
    @Binding var selection: AutoDismiss
    /// Vibration only: on = stop together with the sound.
    var sameAsSound: Binding<Bool>? = nil
    var soundStop: AutoDismiss? = nil
    @State private var customSeconds = 300

    private var title: String { kind == .sound ? "Stop Sound After" : "Stop Vibration After" }
    private var note: String {
        #if os(watchOS)
        kind == .sound
            ? "The watch ends the alert tone itself at this time. Until Stopped lasts up to 30 minutes, the longest watchOS allows."
            : "The watch stops vibrating at this time. Apple Watch plays a soft built-in tap with every vibration unless the watch is in Silent Mode; that is Apple's rule, not a setting here."
        #else
        kind == .sound
            ? "Chymee stays awake in the background to end the alert at this time. If you force-quit Chymee or restart the iPhone before it rings, the alert continues until you stop it."
            : "iPhone plays an alarm's sound and vibration together and gives apps no way to stop just one. So when the shorter of the two ends, Chymee ends the system alert and keeps the longer one going itself, with a notification you can tap to stop it."
        #endif
    }
    private var enabled: Binding<Bool> {
        Binding(get: { selection.isEnabled }, set: { value in
            selection = AutoDismiss(seconds: value ? max(1, customSeconds) : 0)
        })
    }
    private var following: Bool { sameAsSound?.wrappedValue == true }

    var body: some View {
        Form {
            if let sameAsSound {
                Section {
                    Toggle("Same as Sound", isOn: sameAsSound).tint(Theme.on)
                        .accessibilityIdentifier("vibration-same")
                } footer: {
                    if following, let soundStop { Text("Vibration stops with the sound: " + soundStop.label.lowercased() + ".") }
                }
            }
            if !following {
                Section {
                    Toggle(kind == .sound ? "Stop Sound Automatically" : "Stop Vibration Automatically", isOn: enabled).tint(Theme.on)
                    if selection.isEnabled {
                        DurationPicker(seconds: $customSeconds, maximumHours: 99)
                        Text("Stop after " + AutoDismiss(seconds: max(1, customSeconds)).label)
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    #if os(watchOS)
                    Text("Tap hours, minutes, or seconds, then turn the Digital Crown. Minimum duration is 1 second.")
                    #else
                    Text("Choose hours, minutes, and seconds. Minimum duration is 1 second.")
                    #endif
                }
            }
            Section {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(title)
        .onAppear { customSeconds = min(359999, max(1, selection.isEnabled ? selection.seconds : 300)) }
        .onChange(of: customSeconds) { _, value in
            if selection.isEnabled { selection = AutoDismiss(seconds: max(1, value)) }
        }
    }
}

/// The two rows every alarm, timer, stopwatch alert and timer button has:
/// when the sound stops, and when the vibration stops.
struct StopTimeRows: View {
    @Binding var sound: AutoDismiss
    /// nil = vibration stops with the sound.
    @Binding var vibration: AutoDismiss?

    private var sameAsSound: Binding<Bool> {
        Binding(get: { vibration == nil }, set: { same in vibration = same ? nil : sound })
    }
    private var vibrationValue: Binding<AutoDismiss> {
        Binding(get: { vibration ?? sound }, set: { vibration = $0 })
    }
    var body: some View {
        NavigationLink { AutoDismissPickerView(kind: .sound, selection: $sound) } label: {
            LabeledContent("Stop Sound After", value: sound.label)
        }.accessibilityIdentifier("stop-sound-row")
        NavigationLink {
            AutoDismissPickerView(kind: .vibration, selection: vibrationValue, sameAsSound: sameAsSound, soundStop: sound)
        } label: {
            LabeledContent("Stop Vibration After", value: vibration.map(\.label) ?? "Same as Sound")
        }.accessibilityIdentifier("stop-vibration-row")
    }
}
