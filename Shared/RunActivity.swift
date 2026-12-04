import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit

/// One Live Activity for everything running on this iPhone: every timer and the
/// stopwatch share it, so the Dynamic Island shows them together (up to four)
/// instead of the system picking one item and hiding the rest.
public struct ChymeRunAttributes: ActivityAttributes {
    public struct Item: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable { case timer, stopwatch }
        public var id: UUID
        public var kind: Kind
        public var label: String
        /// Running timer: when it reaches zero. Running stopwatch: when it read 0:00.
        public var anchor: Date?
        /// Paused: what the face shows (time left for a timer, time so far for the stopwatch).
        public var frozen: TimeInterval?
        public init(id: UUID, kind: Kind, label: String, anchor: Date?, frozen: TimeInterval?) {
            self.id = id; self.kind = kind; self.label = label; self.anchor = anchor; self.frozen = frozen
        }
        public var isPaused: Bool { anchor == nil }
        /// Seconds the face reads at `date`.
        public func reading(at date: Date) -> TimeInterval {
            if let frozen { return max(0, frozen) }
            guard let anchor else { return 0 }
            return max(0, kind == .timer ? anchor.timeIntervalSince(date) : date.timeIntervalSince(anchor))
        }
    }
    public struct ContentState: Codable, Hashable, Sendable {
        /// At most four, in the order they fill the island: top left, bottom left, top right, bottom right.
        public var items: [Item]
        /// Items running beyond the four shown.
        public var more: Int
        /// When the text widths were last chosen (a width depends on how many digits the time has).
        public var measuredAt: Date
        /// One item only: symbol on the left of the camera, time on the right (instead of both on the left).
        public var split: Bool?
        public init(items: [Item], more: Int, measuredAt: Date, split: Bool? = nil) {
            self.items = items; self.more = more; self.measuredAt = measuredAt; self.split = split
        }
    }
    public init() {}
}

/// Width of a time string in the island, so a countdown sits snug against the
/// camera instead of leaving the empty gap the system's timer text reserves.
public enum RunWidth {
    /// Characters the time will show at its widest until the next re-measure.
    public static func characters(for seconds: TimeInterval) -> Int {
        let s = Int(seconds.rounded(.up))
        if s >= 36000 { return 8 }      // 10:00:00
        if s >= 3600 { return 7 }       // 1:00:00
        if s >= 600 { return 5 }        // 10:00
        return 4                         // 9:59
    }
    /// The next moment a running item changes how many characters it needs.
    public static func nextChange(for item: ChymeRunAttributes.Item, after date: Date) -> Date? {
        guard let anchor = item.anchor else { return nil }
        let marks: [TimeInterval] = [600, 3600, 36000]
        if item.kind == .timer {
            return marks.map { anchor.addingTimeInterval(-$0) }.filter { $0 > date }.min()
        }
        return marks.map { anchor.addingTimeInterval($0) }.filter { $0 > date }.min()
    }
}
#endif
