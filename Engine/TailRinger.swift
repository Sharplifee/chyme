import AVFoundation
import AudioToolbox
import Combine
import UIKit
import UserNotifications

/// What an alert should do once it starts ringing: when its sound stops and
/// when its vibration stops.
struct AlertPlan: Sendable {
    var label: String
    var sound: AutoDismiss
    var vibration: AutoDismiss
    var soundName: String
    /// When the system alert itself ends: the earlier of the two.
    var first: AutoDismiss { AutoDismiss.earlier(sound, vibration) }
}

/// iPhone plays an AlarmKit alert's sound and vibration together, and Apple
/// gives apps no way to stop only one of them. So when the two stop times
/// differ, the system alert is ended at the earlier time, and this keeps the
/// longer one going on its own until its time: the vibration (the phone's
/// vibration motor, pulsed) or the alert sound (played by Chymee). A
/// notification and an in-app banner each offer Stop.
@MainActor
final class TailRinger: ObservableObject {
    static let shared = TailRinger()

    enum Kind: String { case vibration, sound }
    struct Tail: Equatable {
        var id: UUID
        var label: String
        var kind: Kind
        var soundFile: String
        var started: Date
        var until: Date
    }

    @Published private(set) var tails: [UUID: Tail] = [:]
    var isActive: Bool { !tails.isEmpty }

    private var loop: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var playing: String?
    private var lastBuzz = Date.distantPast
    private var runtime: UIBackgroundTaskIdentifier = .invalid

    nonisolated static let category = "CHYMEE_TAIL"
    nonisolated static let stopAction = "CHYMEE_TAIL_STOP"

    /// Called once at launch: the notification's Stop button, and who handles it.
    static func registerNotifications() {
        let stop = UNNotificationAction(identifier: stopAction, title: "Stop", options: [])
        let category = UNNotificationCategory(identifier: category, actions: [stop], intentIdentifiers: [], options: [])
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([category])
        center.delegate = TailNotificationDelegate.shared
    }

    /// Asked when someone sets different sound and vibration times, so the
    /// notification with Stop can be shown when the longer one carries on.
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { @Sendable granted, _ in
            Task { @MainActor in EventLog.action("ios.tail.permission", ["granted": granted]) }
        }
    }

    /// The system alert was just ended at the earlier of the two times.
    func begin(id: UUID, plan: AlertPlan, alertStart: Date) {
        guard plan.sound != plan.vibration else { return }
        let soundEndsFirst = AutoDismiss.earlier(plan.sound, plan.vibration) == plan.sound
        let kind: Kind = soundEndsFirst ? .vibration : .sound
        let longer = AutoDismiss.later(plan.sound, plan.vibration)
        // "Until stopped" carries on for up to 30 minutes, the same bound the watch has.
        let until = alertStart.addingTimeInterval(longer.isEnabled ? TimeInterval(longer.seconds) : 1800)
        let now = Date()
        guard until.timeIntervalSince(now) > 0.3 else { return }
        tails[id] = Tail(id: id, label: plan.label, kind: kind, soundFile: ChymeSound.fileName(plan.soundName),
                         started: now, until: until)
        KeepAlive.shared.update(needed: true)
        holdRuntime()
        post(tails[id]!)
        EventLog.action("ios.tail.start", ["id": id.uuidString, "kind": kind.rawValue,
                                           "seconds": Int(until.timeIntervalSince(now).rounded()),
                                           "app_state": UIApplication.shared.applicationState.rawValue])
        run()
    }

    func stop(_ id: UUID) {
        guard let tail = tails.removeValue(forKey: id) else { return }
        finish(tail, reason: "stopped")
    }

    func stopAll() {
        for id in Array(tails.keys) { stop(id) }
    }

    private func run() {
        guard loop == nil else { return }
        loop = Task { @MainActor in
            let ringer = TailRinger.shared
            while !ringer.tails.isEmpty && !Task.isCancelled {
                ringer.tick()
                try? await Task.sleep(for: .milliseconds(200))
            }
            ringer.loop = nil
            ringer.quiet()
        }
    }

    private func tick() {
        let now = Date()
        for (id, tail) in tails where tail.until <= now {
            tails[id] = nil
            finish(tail, reason: "auto-stop")
        }
        // Vibration: one pulse of the phone's motor about every 1.2 seconds.
        if tails.values.contains(where: { $0.kind == .vibration }), now.timeIntervalSince(lastBuzz) >= 1.2 {
            lastBuzz = now
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
        // Sound: the alert tone on a loop.
        if let tail = tails.values.filter({ $0.kind == .sound }).min(by: { $0.started < $1.started }) {
            playTone(tail.soundFile)
        } else {
            stopTone()
        }
    }

    private func finish(_ tail: Tail, reason: String) {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: ["tail-" + tail.id.uuidString])
        center.removePendingNotificationRequests(withIdentifiers: ["tail-" + tail.id.uuidString])
        EventLog.action("ios.tail.stop", ["id": tail.id.uuidString, "kind": tail.kind.rawValue, "reason": reason,
                                          "ran_ms": Int(Date().timeIntervalSince(tail.started) * 1000),
                                          "late_ms": Int(max(0, Date().timeIntervalSince(tail.until)) * 1000)])
        if tails.isEmpty { quiet() }
    }

    /// Nothing left: silence, release the background time, and let the keep-alive follow the schedule again.
    private func quiet() {
        stopTone()
        if runtime != .invalid { UIApplication.shared.endBackgroundTask(runtime); runtime = .invalid }
        AlarmEngine.shared.refreshKeepAlive()
    }

    private func holdRuntime() {
        guard runtime == .invalid else { return }
        runtime = UIApplication.shared.beginBackgroundTask(withName: "Finish alert") { @Sendable in
            Task { @MainActor in
                let ringer = TailRinger.shared
                if ringer.runtime != .invalid { UIApplication.shared.endBackgroundTask(ringer.runtime); ringer.runtime = .invalid }
            }
        }
    }

    private func playTone(_ file: String) {
        if playing == file, player?.isPlaying == true { return }
        stopTone()
        guard let url = Bundle.main.url(forResource: file, withExtension: "wav") else {
            EventLog.action("ios.tail.tone_missing", ["file": file]); return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            if !KeepAlive.shared.running {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
            }
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = 1
            player.play()
            self.player = player
            playing = file
        } catch {
            EventLog.action("ios.tail.tone_failed", ["file": file, "error": "\(error)"])
        }
    }

    private func stopTone() {
        player?.stop()
        player = nil
        playing = nil
    }

    private func post(_ tail: Tail) {
        let content = UNMutableNotificationContent()
        content.title = tail.label
        let time = tail.until.formatted(date: .omitted, time: .standard)
        content.body = tail.kind == .vibration ? "Vibrating until \(time). Tap Stop to end it now."
                                               : "Sounding until \(time). Tap Stop to end it now."
        content.categoryIdentifier = Self.category
        content.sound = nil   // the notification itself makes no sound or vibration of its own
        let request = UNNotificationRequest(identifier: "tail-" + tail.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { @Sendable error in
            if let error { Task { @MainActor in EventLog.action("ios.tail.notify_failed", ["error": "\(error)"]) } }
        }
    }
}

/// Handles Stop on the notification, including while Chymee is in the background.
final class TailNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = TailNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let identifier = response.notification.request.identifier
        let action = response.actionIdentifier
        if identifier.hasPrefix("tail-"), let id = UUID(uuidString: String(identifier.dropFirst(5))),
           action == TailRinger.stopAction || action == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in TailRinger.shared.stop(id) }
        }
        completionHandler()
    }

    /// With Chymee open, the in-app banner shows instead.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }
}
