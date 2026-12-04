import WidgetKit
import SwiftUI
import ActivityKit
#if canImport(AlarmKit)

/// The Dynamic Island for everything running on this iPhone.
///
/// Compact (one Live Activity on screen) fills like this, and only uses the
/// trailing side once the leading side is full:
///   1 item  → leading only, one line
///   2 items → leading, two stacked lines
///   3 items → leading two lines, trailing top line
///   4 items → both sides, two lines each
struct ChymeRunLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChymeRunAttributes.self) { context in
            RunLockScreen(state: context.state)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    RunList(state: state, big: false)
                }
            } compactLeading: {
                if state.items.count == 1, state.split == true, let only = state.items.first {
                    Image(systemName: only.kind == .timer ? "timer" : "stopwatch")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(only.isPaused ? Color.gray : Color.white)
                } else {
                RunCompactSide(items: Array(state.items.prefix(2)), measuredAt: state.measuredAt,
                               stacked: state.items.count >= 2, side: .leading)
                }
            } compactTrailing: {
                if state.items.count == 1, state.split == true, let only = state.items.first {
                    RunTime(item: only, measuredAt: state.measuredAt, size: 15)
                        .foregroundStyle(only.isPaused ? Color.gray : Color.white)
                } else if state.items.count > 2 {
                    RunCompactSide(items: Array(state.items.dropFirst(2).prefix(2)), measuredAt: state.measuredAt,
                                   stacked: true, side: .trailing)
                } else {
                    EmptyView()
                }
            } minimal: {
                if let first = state.items.first {
                    RunTime(item: first, measuredAt: state.measuredAt, size: 11)
                        .foregroundStyle(first.isPaused ? Color.gray : Color.white)
                }
            }
            .keylineTint(.white)
            .widgetURL(URL(string: state.items.first?.kind == .stopwatch ? "chymee://stopwatch" : "chymee://timers"))
        }
    }
}

/// One side of the compact island: one line, or two stacked lines.
struct RunCompactSide: View {
    let items: [ChymeRunAttributes.Item]
    let measuredAt: Date
    let stacked: Bool
    let side: HorizontalAlignment
    var body: some View {
        if stacked {
            VStack(alignment: side, spacing: 0) {
                ForEach(items, id: \.id) { RunCompactRow(item: $0, measuredAt: measuredAt, size: 12) }
                if items.count == 1 {
                    // Third item alone on the right: it sits on the top line.
                    RunCompactRow(item: items[0], measuredAt: measuredAt, size: 12).hidden()
                }
            }
        } else if let item = items.first {
            RunCompactRow(item: item, measuredAt: measuredAt, size: 15)
        }
    }
}

struct RunCompactRow: View {
    let item: ChymeRunAttributes.Item
    let measuredAt: Date
    let size: CGFloat
    var body: some View {
        HStack(spacing: size > 13 ? 3 : 1.5) {
            Image(systemName: item.kind == .timer ? "timer" : "stopwatch")
                .font(.system(size: size * (size > 13 ? 0.8 : 0.62), weight: .bold))
            RunTime(item: item, measuredAt: measuredAt, size: size)
        }
        .foregroundStyle(item.isPaused ? Color.gray : Color.white)
        .lineLimit(1)
    }
}

/// The time itself, sized to its digits so nothing is left empty beside it.
struct RunTime: View {
    let item: ChymeRunAttributes.Item
    let measuredAt: Date
    let size: CGFloat
    private var width: CGFloat {
        let chars = RunWidth.characters(for: item.reading(at: measuredAt))
        let colons: CGFloat = chars >= 7 ? 2 : 1
        return (CGFloat(chars) - colons) * size * 0.62 + colons * size * 0.33 + 1
    }
    var body: some View {
        Group {
            if let anchor = item.anchor {
                if item.kind == .timer {
                    Text(timerInterval: min(measuredAt, anchor)...anchor, countsDown: true)
                } else {
                    Text(timerInterval: anchor...anchor.addingTimeInterval(360_000), countsDown: false)
                }
            } else {
                Text(RunText.short(item.frozen ?? 0))
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .multilineTextAlignment(.trailing)
        .minimumScaleFactor(0.7)
        .frame(width: width, alignment: .trailing)
    }
}

enum RunText {
    /// "9:15", "1:02:03" — the way the system timer text reads.
    static func short(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds).rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Every running item with its name and controls (expanded island and Lock Screen).
struct RunList: View {
    let state: ChymeRunAttributes.ContentState
    let big: Bool
    var body: some View {
        VStack(spacing: big ? 8 : 2) {
            ForEach(state.items, id: \.id) { RunListRow(item: $0, measuredAt: state.measuredAt, big: big) }
            if state.more > 0 && big {
                Text("+\(state.more) more running").font(.caption2).foregroundStyle(.gray)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct RunListRow: View {
    let item: ChymeRunAttributes.Item
    let measuredAt: Date
    let big: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.kind == .timer ? "timer" : "stopwatch")
                .font(.system(size: big ? 15 : 13, weight: .semibold))
                .foregroundStyle(item.isPaused ? Color.gray : Color.white)
                .frame(width: 18)
            Text(item.isPaused ? item.label + " · Paused" : item.label)
                .font(.system(size: big ? 15 : 13, weight: .medium))
                .foregroundStyle(.gray).lineLimit(1)
            Spacer(minLength: 4)
            RunTime(item: item, measuredAt: measuredAt, size: big ? 24 : 17)
                .foregroundStyle(item.isPaused ? Color.gray : Color.white)
            if item.kind == .timer {
                Button(intent: ChymeRunIntent(action: item.isPaused ? "resume" : "pause", itemID: item.id)) {
                    Image(systemName: item.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: big ? 12 : 10, weight: .bold))
                        .frame(width: big ? 30 : 24, height: big ? 30 : 24)
                        .background(Circle().fill(item.isPaused ? Color.green.opacity(0.35) : Color.white.opacity(0.18)))
                        .foregroundStyle(item.isPaused ? Color.green : Color.white)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.isPaused ? "Resume \(item.label)" : "Pause \(item.label)")
                Button(intent: ChymeRunIntent(action: "cancel", itemID: item.id)) {
                    Image(systemName: "xmark")
                        .font(.system(size: big ? 12 : 10, weight: .bold))
                        .frame(width: big ? 30 : 24, height: big ? 30 : 24)
                        .background(Circle().fill(Color.red.opacity(0.3)))
                        .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel \(item.label)")
            } else {
                Link(destination: URL(string: "chymee://stopwatch")!) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: big ? 12 : 10, weight: .bold))
                        .frame(width: big ? 30 : 24, height: big ? 30 : 24)
                        .background(Circle().fill(Color.white.opacity(0.18)))
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Open Stopwatch")
            }
        }
    }
}

struct RunLockScreen: View {
    let state: ChymeRunAttributes.ContentState
    var body: some View {
        RunList(state: state, big: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
    }
}
#endif
