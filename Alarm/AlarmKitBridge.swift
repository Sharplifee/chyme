import Foundation
import SwiftUI
import AppIntents
#if canImport(AlarmKit)
import AlarmKit

/// Posted when a Lock Screen / Dynamic Island button acts on an alert, so the
/// app can mirror the action to the watch for items that live on both devices.
enum ChymeIntentSignal {
    static let name = Notification.Name("chymee.intent")
    static func post(_ action: String, _ alarmID: String) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: ["action": action, "id": alarmID])
    }
}

/// Buttons on Chymee's own "everything running" Live Activity. The system runs
/// a LiveActivityIntent inside the app, where `handler` is set; in the widget it
/// is nil and the intent does nothing.
enum ChymeRunHooks {
    @MainActor static var handler: (@MainActor @Sendable (String, UUID) async -> Void)?
    @MainActor static func run(_ action: String, _ id: UUID) async { await handler?(action, id) }
}

struct ChymeRunIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Timer Control"
    @Parameter(title: "Action") var action: String
    @Parameter(title: "Item ID") var itemID: String
    init() {}
    init(action: String, itemID: UUID) { self.action = action; self.itemID = itemID.uuidString }
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: itemID) { await ChymeRunHooks.run(action, id) }
        return .result()
    }
}

struct ChymeMetadata: AlarmMetadata {
    var id: UUID?
    init(id: UUID? = nil) { self.id = id }
}

/// Stop button on the alerting UI.
struct ChymeStopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop"
    @Parameter(title: "alarmID") var alarmID: String

    init() {}
    init(alarmID: UUID) { self.alarmID = alarmID.uuidString }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try AlarmManager.shared.stop(id: id)
            ChymeIntentSignal.post("stop", alarmID)
        }
        return .result()
    }
}

/// Snooze button on the alerting UI.
struct ChymeSnoozeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    @Parameter(title: "alarmID") var alarmID: String

    init() {}
    init(alarmID: UUID) { self.alarmID = alarmID.uuidString }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try AlarmManager.shared.countdown(id: id)
        }
        return .result()
    }
}

struct ChymePauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause Timer"
    @Parameter(title: "Alarm ID") var alarmID: String
    init() {}
    init(alarmID: UUID) { self.alarmID = alarmID.uuidString }
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.pause(id: id); ChymeIntentSignal.post("pause", alarmID) }
        return .result()
    }
}

struct ChymeResumeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Resume Timer"
    @Parameter(title: "Alarm ID") var alarmID: String
    init() {}
    init(alarmID: UUID) { self.alarmID = alarmID.uuidString }
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.resume(id: id); ChymeIntentSignal.post("resume", alarmID) }
        return .result()
    }
}

struct ChymeCancelIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Cancel Timer"
    @Parameter(title: "Alarm ID") var alarmID: String
    init() {}
    init(alarmID: UUID) { self.alarmID = alarmID.uuidString }
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.cancel(id: id); ChymeIntentSignal.post("cancel", alarmID) }
        return .result()
    }
}

enum AlarmKitBridge {

    private static func attributes(id: UUID, title: String, snooze: Bool = true) -> AlarmAttributes<ChymeMetadata> {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: title),
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle"),
            secondaryButton: snooze ? AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz") : nil,
            secondaryButtonBehavior: .countdown
        )
        let countdown = AlarmPresentation.Countdown(
            title: LocalizedStringResource(stringLiteral: title),
            pauseButton: AlarmButton(text: "Pause", textColor: .white, systemImageName: "pause.circle")
        )
        let paused = AlarmPresentation.Paused(
            title: "Paused",
            resumeButton: AlarmButton(text: "Resume", textColor: .white, systemImageName: "play.circle")
        )
        return AlarmAttributes(
            presentation: AlarmPresentation(alert: alert, countdown: countdown, paused: paused),
            metadata: ChymeMetadata(id: id),
            tintColor: Color.white
        )
    }

    /// Timer: rings `duration` from now. Scheduled as a one-shot alarm at a fixed
    /// moment, with no system countdown: a system countdown gets its own Live
    /// Activity per timer, and the Dynamic Island can then show only one of them.
    /// Chymee draws every running timer and the stopwatch in its own single Live
    /// Activity instead, and pauses by cancelling and re-scheduling.
    static func scheduleCountdown(id: UUID,
                                  duration: TimeInterval,
                                  label: String,
                                  sound: String,
                                  cutoffSeconds: Int = 0) async throws {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: label),
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle"),
            secondaryButton: nil,
            secondaryButtonBehavior: nil
        )
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                         metadata: ChymeMetadata(id: id), tintColor: Color.white)
        let config = AlarmManager.AlarmConfiguration(
            countdownDuration: nil,
            schedule: .fixed(Date.now.addingTimeInterval(max(1, duration))),
            attributes: attributes,
            stopIntent: ChymeStopIntent(alarmID: id),
            secondaryIntent: nil,
            sound: ChymeSound.resolved(sound) == "System" ? .default : .named(ChymeSound.resolved(sound).lowercased() + ".wav")
        )
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
    }

    /// Alarm: fixed wall-clock time, optionally repeating weekly.
    static func scheduleFixed(id: UUID,
                              hour: Int,
                              minute: Int,
                              weekdays: Set<Int>,
                              label: String,
                              sound: String,
                              allowSnooze: Bool,
                              cutoffSeconds: Int = 0) async throws {
        let recurrence: Alarm.Schedule.Relative.Recurrence = weekdays.isEmpty
            ? .never
            : .weekly(weekdays.compactMap(Locale.Weekday.from(index:)))

        let schedule = Alarm.Schedule.relative(
            Alarm.Schedule.Relative(
                time: Alarm.Schedule.Relative.Time(hour: hour, minute: minute),
                repeats: recurrence
            )
        )

        let config = AlarmManager.AlarmConfiguration(
            countdownDuration: allowSnooze
                ? Alarm.CountdownDuration(preAlert: nil,
                                          postAlert: cutoffSeconds > 0 ? TimeInterval(max(1, cutoffSeconds)) : 9 * 60)
                : nil,
            schedule: schedule,
            attributes: attributes(id: id, title: label, snooze: allowSnooze),
            stopIntent: ChymeStopIntent(alarmID: id),
            secondaryIntent: allowSnooze ? ChymeSnoozeIntent(alarmID: id) : nil,
            sound: ChymeSound.resolved(sound) == "System" ? .default : .named(ChymeSound.resolved(sound).lowercased() + ".wav")
        )
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
    }

    // MARK: - Silent stoppers

    /// A silent countdown alarm whose only job is to wake this process so the
    /// engine can stop a ringing alert. Never makes a sound.
    static func scheduleSilent(id: UUID, after duration: TimeInterval) async throws {
        let config = AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: duration, postAlert: nil),
            schedule: nil,
            attributes: attributes(id: id, title: "Chyme"),
            stopIntent: ChymeStopIntent(alarmID: id),
            secondaryIntent: nil,
            sound: .named(SilentStopper.soundFile)
        )
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
    }

    /// Wall-clock silent stopper, matching a repeating alarm's weekdays.
    static func scheduleSilentFixed(id: UUID,
                                    hour: Int,
                                    minute: Int,
                                    weekdays: Set<Int>) async throws {
        let recurrence: Alarm.Schedule.Relative.Recurrence = weekdays.isEmpty
            ? .never
            : .weekly(weekdays.compactMap(Locale.Weekday.from(index:)))
        let schedule = Alarm.Schedule.relative(
            Alarm.Schedule.Relative(
                time: Alarm.Schedule.Relative.Time(hour: hour, minute: minute),
                repeats: recurrence
            )
        )
        let config = AlarmManager.AlarmConfiguration(
            countdownDuration: nil,
            schedule: schedule,
            attributes: attributes(id: id, title: "Chyme"),
            stopIntent: ChymeStopIntent(alarmID: id),
            secondaryIntent: nil,
            sound: .named(SilentStopper.soundFile)
        )
        _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
    }
}


extension Locale.Weekday {
    /// Calendar weekday index (1 = Sunday) -> Locale.Weekday
    static func from(index: Int) -> Locale.Weekday? {
        switch index {
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        case 6: return .friday
        case 7: return .saturday
        default: return nil
        }
    }
}

#endif
