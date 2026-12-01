import SwiftUI

/// One place for what each colour means, so nothing in the app is white-on-white
/// or relies on a single colour to carry state.
///  - white: the app's accent — rings, countdowns, links, selection ticks
///  - green: on / go (switches that are on, Start, Resume)
///  - red: stop / end / delete
///  - gray: neutral or secondary actions (Cancel, Lap, Reset) and anything off
enum Theme {
    static let accent = Color.white
    static let on = Color.green
    static let stop = Color.red
    static let neutral = Color.gray
    static let surface = Color(white: 0.16)
}

/// Round buttons need a visible press, which the plain style does not give.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
