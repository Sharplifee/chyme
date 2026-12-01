import Foundation

/// Records every time the watch app's screen stops responding. A background
/// thread asks the main thread to answer twice a second; an answer that takes
/// longer than two seconds is written to the event log with how long it took.
final class HangWatch: @unchecked Sendable {
    static let shared = HangWatch()
    private let queue = DispatchQueue(label: "hang-watch", qos: .userInitiated)
    private var started = false

    func start() {
        queue.async {
            guard !self.started else { return }
            self.started = true
            self.probe()
        }
    }

    private func probe() {
        let asked = Date()
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { answered.signal() }
        if answered.wait(timeout: .now() + 2) == .timedOut {
            answered.wait()
            let seconds = Date().timeIntervalSince(asked)
            // Long gaps are the app being suspended in the background, not a hang.
            if seconds < 120 { EventLog.action("watch.hang", ["seconds": (seconds * 10).rounded() / 10]) }
        }
        queue.asyncAfter(deadline: .now() + 0.5) { self.probe() }
    }
}
