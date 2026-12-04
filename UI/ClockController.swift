import SwiftUI
import Combine

@MainActor
final class ClockController: ObservableObject {
    /// This device's own alarms and timers. Nothing here is read from the other device.
    @Published var snapshot = ClockSnapshot(alarms: [], timers: [])
    @Published var busy = false
    @Published var error: String?
    @Published var lastSync: Date?
    @Published var tab = "timers"
    @Published var suggestedDuration: Int?
    /// Watch only: the screens pushed on the one navigation stack.
    @Published var path: [String] = []

    init() {
        let link = ChymeConnectivity.shared
        #if os(watchOS)
        tab = "home"
        let engine = WatchEngine.shared
        engine.onChange = { [weak self] in self?.accept($0) }
        link.onLinked = { _ = await engine.perform($0) }
        engine.start()
        #else
        let engine = AlarmEngine.shared
        engine.onChange = { [weak self] in self?.accept($0) }
        link.onLinked = { _ = await engine.perform($0) }
        engine.start()
        #endif
        snapshot = engine.snapshot
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--qa-screen"), arguments.indices.contains(index + 1),
           ["timers", "alarms", "stopwatch", "settings"].contains(arguments[index + 1]) {
            tab = arguments[index + 1]
        }
        // Test hooks (debug builds only): open the custom timer page with a duration,
        // or start a timer with a given stop-ringing time, with no taps.
        func number(_ flag: String) -> Double? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
        }
        if let seconds = number("--qa-seconds") { tab = "timers"; suggestedDuration = Int(seconds) }
        // Several timers at once (seconds, comma separated), and optionally a running stopwatch,
        // to exercise the Dynamic Island with more than one thing running.
        if let index = arguments.firstIndex(of: "--qa-timers"), arguments.indices.contains(index + 1) {
            let list = arguments[index + 1].split(separator: ",").compactMap { Double($0) }
            #if os(iOS)
            if arguments.contains("--qa-stopwatch") {
                var watch = StopwatchState(); watch.start(at: .now.addingTimeInterval(-75))
                if let data = try? JSONEncoder().encode(watch) { UserDefaults.standard.set(data, forKey: "stopwatch.v2") }
            }
            #endif
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                for (n, seconds) in list.enumerated() {
                    await self?.send(ClockCommand(action: "startTimer",
                        timer: ChymeTimer(label: "QA \(n + 1)", duration: seconds, autoDismiss: .threeSeconds)))
                }
                #if os(iOS)
                AlarmEngine.shared.stopwatchChanged()
                #endif
            }
        }
        if let duration = number("--qa-timer") {
            let cutoff = Int(number("--qa-cutoff") ?? 3)
            let buzz = number("--qa-vibration").map { AutoDismiss(seconds: Int($0)) }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                await self?.send(ClockCommand(action: "startTimer",
                    timer: ChymeTimer(label: "QA", duration: duration, autoDismiss: AutoDismiss(seconds: cutoff), vibrationDismiss: buzz)))
            }
        }
        #endif
    }
    private func accept(_ value: ClockSnapshot) {
        snapshot = value; lastSync = value.date
    }
    private var pending = 0
    private var last: Task<Bool, Never>?
    /// Every tap is carried out, in order. (It used to drop a tap that arrived
    /// while an earlier change was still being saved, which made buttons feel dead.)
    @discardableResult func send(_ command: ClockCommand) async -> Bool {
        let previous = last
        pending += 1; busy = true
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await previous?.value
            guard let self else { return false }
            return await self.run(command)
        }
        last = task
        let result = await task.value
        pending -= 1; busy = pending > 0
        return result
    }
    private func run(_ command: ClockCommand) async -> Bool {
        #if os(watchOS)
        let reply = await WatchEngine.shared.perform(command)
        #else
        let reply = await AlarmEngine.shared.perform(command)
        #endif
        if let snapshot = reply.snapshot { accept(snapshot) }
        if let message = reply.error { error = message; return false }
        return true
    }
    func refresh(quiet: Bool = false) async {
        _ = await send(ClockCommand(action: "sync"))
    }
    func open(_ url: URL) {
        guard url.scheme == "chymee" else { return }
        let destination = url.host ?? "timers"
        if ["timers", "alarms", "stopwatch", "settings"].contains(destination) { tab = destination }
        if destination == "timers", let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let raw = components.queryItems?.first(where: { $0.name == "seconds" })?.value,
           let seconds = Int(raw), (1...86399).contains(seconds) { suggestedDuration = seconds }
    }
}
