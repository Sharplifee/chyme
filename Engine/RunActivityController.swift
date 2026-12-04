import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit

/// Keeps the one "everything running" Live Activity in step with this iPhone's
/// timers and stopwatch: starts it when the first thing starts, updates it on
/// every change, ends it the moment nothing is running.
@MainActor
final class RunActivityController {
    static let shared = RunActivityController()
    private var lastState: ChymeRunAttributes.ContentState?
    private var remeasure: Task<Void, Never>?
    private var starting = false

    private init() {}

    /// The stopwatch as the app saved it.
    private func stopwatch() -> StopwatchState? {
        guard let data = UserDefaults.standard.data(forKey: "stopwatch.v2") else { return nil }
        return try? JSONDecoder().decode(StopwatchState.self, from: data)
    }

    private func items(timers: [ChymeTimer], now: Date) -> [ChymeRunAttributes.Item] {
        let watch = stopwatch()
        var out: [ChymeRunAttributes.Item] = []
        // Timers, soonest to finish first; paused ones after the running ones.
        // The stopwatch's own alert is a hidden timer: the stopwatch row stands for it.
        let visible = timers.filter { $0.id != watch?.alertID }
        let running = visible.filter { ($0.endsAt ?? .distantPast) > now }.sorted { $0.endsAt! < $1.endsAt! }
        let paused = visible.filter { $0.isPaused }
        for t in running {
            out.append(.init(id: t.id, kind: .timer, label: t.label.isEmpty ? "Timer" : t.label, anchor: t.endsAt, frozen: nil))
        }
        for t in paused {
            out.append(.init(id: t.id, kind: .timer, label: t.label.isEmpty ? "Timer" : t.label, anchor: nil, frozen: t.pausedRemaining))
        }
        if let watch, watch.running || watch.value(at: now) > 0 {
            let anchor = watch.startedAt.map { $0.addingTimeInterval(-watch.elapsed) }
            let item = ChymeRunAttributes.Item(id: UUID(uuidString: "00000000-0000-0000-0000-00000000057A")!, kind: .stopwatch,
                                               label: "Stopwatch", anchor: anchor, frozen: watch.running ? nil : watch.value(at: now))
            // A paused stopwatch only counts when it is the thing you were last doing; a running one always shows.
            if watch.running || !out.isEmpty || watch.value(at: now) > 0 { out.append(item) }
        }
        return out
    }

    /// Bring the Live Activity in line with `timers` and the saved stopwatch.
    func sync(timers: [ChymeTimer]) {
        let now = Date()
        let all = items(timers: timers, now: now)
        let shown = Array(all.prefix(4))
        let activities = Activity<ChymeRunAttributes>.activities
        if shown.isEmpty {
            remeasure?.cancel(); remeasure = nil
            lastState = nil
            guard !activities.isEmpty else { return }
            let count = activities.count
            Task.detached {
                for activity in Activity<ChymeRunAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
                EventLog.action("ios.island.end", ["count": count])
            }
            return
        }
        var state = ChymeRunAttributes.ContentState(items: shown, more: max(0, all.count - 4), measuredAt: now)
        // One item: symbol left of the camera, time right of it. Measured in the simulator, this
        // is the narrowest island (about 255 px vs 313 px with both on the left, where the
        // system still reserves an empty right side). --qa-left-only shows the other layout.
        state.split = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--qa-left-only") { state.split = false }
        #endif
        scheduleRemeasure(shown, timers: timers, now: now)
        // Nothing the island draws changed: leave it alone.
        if let lastState, lastState.items == state.items, lastState.more == state.more, !activities.isEmpty { return }
        lastState = state
        let content = ActivityContent(state: state, staleDate: nil)
        if !activities.isEmpty {
            // Looked up inside the task: an Activity can't be handed across tasks.
            Task.detached {
                let live = Activity<ChymeRunAttributes>.activities
                for extra in live.dropFirst() { await extra.end(nil, dismissalPolicy: .immediate) }
                await live.first?.update(content)
            }
            EventLog.action("ios.island.update", ["items": shown.count, "more": state.more,
                                                  "kinds": shown.map(\.kind.rawValue).joined(separator: ",")])
            return
        }
        guard !starting else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            EventLog.action("ios.island.disabled", [:]); return
        }
        starting = true
        defer { starting = false }
        do {
            _ = try Activity.request(attributes: ChymeRunAttributes(), content: content, pushType: nil)
            EventLog.action("ios.island.start", ["items": shown.count, "kinds": shown.map(\.kind.rawValue).joined(separator: ",")])
        } catch {
            // Most often: the app was in the background when the first item started.
            // The next time Chymee is opened the island starts.
            lastState = nil
            EventLog.action("ios.island.failed", ["error": String(describing: error)])
        }
    }

    /// Re-measure the text widths when a time gains or loses a digit (10:00, 1:00:00),
    /// and drop timers from the island the moment they reach zero.
    private func scheduleRemeasure(_ items: [ChymeRunAttributes.Item], timers: [ChymeTimer], now: Date) {
        remeasure?.cancel()
        let ends = items.filter { $0.kind == .timer }.compactMap(\.anchor).filter { $0 > now }
        let marks = items.compactMap { RunWidth.nextChange(for: $0, after: now) } + ends
        guard let next = marks.min() else { remeasure = nil; return }
        remeasure = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.5, next.timeIntervalSinceNow + 0.3)))
            guard !Task.isCancelled else { return }
            self?.lastState = nil
            self?.sync(timers: AlarmEngine.shared.timers)
        }
    }
}
#endif
