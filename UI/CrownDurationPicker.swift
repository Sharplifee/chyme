import SwiftUI

#if os(watchOS)
/// Hours, minutes and seconds on the watch, set with the Digital Crown.
///
/// Three system wheel pickers side by side fight over Crown focus: whichever
/// one is touched first keeps it and the other two never respond. So there is
/// exactly one Crown receiver here, and tapping a box only chooses which of the
/// three numbers that one receiver is turning.
struct CrownDurationPicker: View {
    @Binding var seconds: Int
    var maximumHours = 23
    @State private var field = 1                 // 0 hours, 1 minutes, 2 seconds
    @State private var crown = 0.0
    @FocusState private var crownFocused: Bool

    private static let divisors = [3600, 60, 1]
    private static let names = ["Hours", "Minutes", "Seconds"]
    private static let units = ["hr", "min", "sec"]

    private func limit(_ index: Int) -> Int { index == 0 ? maximumHours : 59 }
    private func value(_ index: Int) -> Int {
        index == 0 ? min(maximumHours, seconds / 3600) : seconds / Self.divisors[index] % 60
    }
    private func set(_ index: Int, _ new: Int) {
        let clamped = min(limit(index), max(0, new))
        seconds += (clamped - value(index)) * Self.divisors[index]
    }
    private func select(_ index: Int) {
        if field != index { EventLog.action("tap.crown_field", ["field": Self.names[index]]) }
        field = index
        crown = Double(value(index))
        crownFocused = true
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                VStack(spacing: 0) {
                    Text(String(format: index == 0 ? "%d" : "%02d", value(index)))
                        .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(field == index ? Theme.accent : Theme.neutral)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(Self.units[index]).font(.caption2)
                        .foregroundStyle(field == index ? Theme.on : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(field == index ? Theme.on : Color.clear, lineWidth: 2))
                .contentShape(Rectangle())
                .onTapGesture { select(index) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.names[index])
                .accessibilityValue("\(value(index))")
                .accessibilityAddTraits(field == index ? [.isButton, .isSelected] : .isButton)
                .accessibilityAdjustableAction { direction in
                    select(index)
                    set(index, value(index) + (direction == .increment ? 1 : -1))
                    crown = Double(value(index))
                }
                .accessibilityIdentifier("crown-\(index)")
            }
        }
        .focusable(true)
        .focused($crownFocused)
        .digitalCrownRotation($crown, from: 0, through: Double(limit(field)), by: 1,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, turned in
            let target = Int(turned.rounded())
            if target != value(field) { set(field, target) }
        }
        .onChange(of: seconds) { _, _ in
            // Changed from outside (a complication's duration, a quick-set button).
            if Int(crown.rounded()) != value(field) { crown = Double(value(field)) }
        }
        .onAppear { select(field) }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
    }
}
#endif
