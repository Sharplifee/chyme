import SwiftUI

#if os(watchOS)
/// One number the Crown picker can set.
struct CrownField {
    var name: String
    var unit: String
    var maximum: Int
    var text: (Int) -> String
}

/// Two or three numbers side by side, set by the Digital Crown OR by dragging a
/// finger up and down on a box.
///
/// Three system wheel pickers side by side fight over Crown focus: whichever
/// one is touched first keeps it and the other two never respond. So there is
/// exactly one Crown receiver here, and tapping (or dragging) a box chooses
/// which number it turns. Each whole box is the touch target, and a drag on a
/// box moves that number one step per 14 points of finger travel at any speed,
/// instead of the page scrolling.
struct CrownFieldsView: View {
    let fields: [CrownField]
    @Binding var values: [Int]
    var initial = 0
    @State private var field = -1
    @State private var crown = 0.0
    @State private var dragStart: Int?
    @FocusState private var crownFocused: Bool

    private func set(_ index: Int, _ new: Int) {
        let clamped = min(fields[index].maximum, max(0, new))
        guard clamped != values[index] else { return }
        var copy = values; copy[index] = clamped; values = copy
    }
    private func select(_ index: Int) {
        if field != index, field >= 0 { EventLog.action("tap.crown_field", ["field": fields[index].name]) }
        field = index
        crown = Double(values[index])
        crownFocused = true
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(fields.indices, id: \.self) { index in
                VStack(spacing: 0) {
                    Text(fields[index].text(values[index]))
                        .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(field == index ? Theme.accent : Theme.neutral)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(fields[index].unit).font(.caption2)
                        .foregroundStyle(field == index ? Theme.on : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 66)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(field == index ? Theme.on : Color.clear, lineWidth: 2))
                .contentShape(Rectangle())
                .onTapGesture { select(index) }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { drag in
                            if dragStart == nil { select(index); dragStart = values[index] }
                            // Up = bigger, like turning the Crown up. One step per 14 pt, any speed.
                            let steps = Int((-drag.translation.height / 14).rounded(.towardZero))
                            set(index, (dragStart ?? values[index]) + steps)
                            crown = Double(values[index])
                        }
                        .onEnded { _ in dragStart = nil }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(fields[index].name)
                .accessibilityValue(fields[index].text(values[index]))
                .accessibilityAddTraits(field == index ? [.isButton, .isSelected] : .isButton)
                .accessibilityAdjustableAction { direction in
                    select(index)
                    set(index, values[index] + (direction == .increment ? 1 : -1))
                    crown = Double(values[index])
                }
                .accessibilityIdentifier("crown-\(index)")
            }
        }
        .sensoryFeedback(.selection, trigger: values)
        .focusable(true)
        .focused($crownFocused)
        .digitalCrownRotation($crown, from: 0, through: Double(fields[max(0, field)].maximum), by: 1,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, turned in
            guard field >= 0 else { return }
            let target = Int(turned.rounded())
            if target != values[field] { set(field, target) }
        }
        .onChange(of: values) { _, _ in
            // Changed from outside (a complication's duration, a quick-set button).
            if field >= 0, Int(crown.rounded()) != values[field] { crown = Double(values[field]) }
        }
        .onAppear { select(field >= 0 ? field : initial) }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
    }
}

/// Hours, minutes and seconds on the watch.
struct CrownDurationPicker: View {
    @Binding var seconds: Int
    var maximumHours = 23
    private var parts: Binding<[Int]> {
        Binding(get: { [min(maximumHours, seconds / 3600), seconds / 60 % 60, seconds % 60] },
                set: { seconds = $0[0] * 3600 + $0[1] * 60 + $0[2] })
    }
    var body: some View {
        CrownFieldsView(fields: [
            CrownField(name: "Hours", unit: "hr", maximum: maximumHours, text: { "\($0)" }),
            CrownField(name: "Minutes", unit: "min", maximum: 59, text: { String(format: "%02d", $0) }),
            CrownField(name: "Seconds", unit: "sec", maximum: 59, text: { String(format: "%02d", $0) }),
        ], values: parts, initial: 1)
    }
}

/// An alarm's time of day on the watch: hour (12-hour with AM/PM) and minute.
struct CrownTimePicker: View {
    @Binding var minuteOfDay: Int
    private var parts: Binding<[Int]> {
        Binding(get: { [minuteOfDay / 60, minuteOfDay % 60] },
                set: { minuteOfDay = $0[0] * 60 + $0[1] })
    }
    var body: some View {
        CrownFieldsView(fields: [
            CrownField(name: "Hour", unit: minuteOfDay / 60 < 12 ? "AM" : "PM", maximum: 23,
                       text: { "\($0 % 12 == 0 ? 12 : $0 % 12)" }),
            CrownField(name: "Minute", unit: "min", maximum: 59, text: { String(format: "%02d", $0) }),
        ], values: parts, initial: 0)
    }
}
#endif
