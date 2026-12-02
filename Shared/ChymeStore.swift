import Foundation

/// Per-target persistence for alarms, timers and defaults.
public struct ChymeStore {
    // No App Group: each target keeps its own defaults. The complication opens the
    // Crown picker rather than reading shared state, so nothing needs to cross.

    private var defaults: UserDefaults {
        .standard
    }

    public init() {}

    public func loadAlarms() -> [ChymeAlarm] { decode("alarms") }
    public func loadTimers() -> [ChymeTimer] { decode("timers") }

    public func save(alarms: [ChymeAlarm]) { encode(alarms, "alarms") }
    public func save(timers: [ChymeTimer]) { encode(timers, "timers") }

    /// Duration the watch complication starts by default on a single tap.
    public var defaultComplicationDuration: TimeInterval {
        get {
            let v = defaults.double(forKey: "defaultComplicationDuration")
            return v > 0 ? v : 300
        }
        nonmutating set { defaults.set(newValue, forKey: "defaultComplicationDuration") }
    }

    public var defaultAutoDismiss: AutoDismiss {
        get {
            let v = defaults.object(forKey: "defaultAutoDismiss") as? Int
            return AutoDismiss(seconds: v ?? 300)
        }
        nonmutating set { defaults.set(newValue.seconds, forKey: "defaultAutoDismiss") }
    }

    /// nil = vibration stops at the same time as the sound.
    public var defaultVibrationDismiss: AutoDismiss? {
        get { (defaults.object(forKey: "defaultVibrationDismiss") as? Int).map(AutoDismiss.init(seconds:)) }
        nonmutating set {
            if let value = newValue { defaults.set(value.seconds, forKey: "defaultVibrationDismiss") }
            else { defaults.removeObject(forKey: "defaultVibrationDismiss") }
        }
    }

    private func decode<T: Decodable>(_ key: String) -> [T] {
        guard let d = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: d)) ?? []
    }

    private func encode<T: Encodable>(_ v: [T], _ key: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        defaults.set(d, forKey: key)
    }
}
