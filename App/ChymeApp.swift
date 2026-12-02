import SwiftUI

@main
struct ChymeApp: App {
    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--qa-reset"), let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        #endif
        TailRinger.registerNotifications()
        EventLog.configure(url: "https://lbvaosyfikkpvcwksiph.supabase.co", apiKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxidmFvc3lmaWtrcHZjd2tzaXBoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzUwMDg0MDksImV4cCI6MjA5MDU4NDQwOX0.Gh9whjmUPz4rdKYr5yo8ZHS0nSNpkQUOwdIladX6mG4", project: "chyme")   // append-only event log (public.event_log)
    }
    @StateObject private var clock = ClockController()
    @StateObject private var tail = TailRinger.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            TabView(selection: $clock.tab) {
                NavigationStack { AlarmsView() }.tabItem { Label("Alarms", systemImage: "alarm.fill") }.tag("alarms")
                NavigationStack { TimersView() }.tabItem { Label("Timers", systemImage: "timer") }.tag("timers")
                NavigationStack { StopwatchView() }.tabItem { Label("Stopwatch", systemImage: "stopwatch.fill") }.tag("stopwatch")
                NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }.tag("settings")
            }
            .tint(.white).preferredColorScheme(.dark).environmentObject(clock)
            .safeAreaInset(edge: .top) {
                // The longer of sound or vibration, still going after the system alert ended.
                if let current = tail.tails.values.min(by: { $0.started < $1.started }) {
                    HStack(spacing: 12) {
                        Image(systemName: current.kind == .vibration ? "iphone.radiowaves.left.and.right" : "speaker.wave.2.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(current.label).font(.headline)
                            Text("\(current.kind == .vibration ? "Vibrating" : "Sounding") for \(Text(timerInterval: Date()...max(Date(), current.until), countsDown: true))")
                                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Stop") { tail.stopAll() }
                            .buttonStyle(.borderedProminent).tint(Theme.stop).accessibilityIdentifier("tail-stop")
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
            }
            .onOpenURL { clock.open($0) }
            .task { await clock.refresh(quiet: true) }
            .onChange(of: phase) { _, value in if value == .active { Task { await clock.refresh(quiet: true) } } }
            .alert("Couldn’t Complete Change", isPresented: Binding(get: { clock.error != nil }, set: { if !$0 { clock.error = nil } })) {
                Button("OK") { clock.error = nil }
            } message: { Text(clock.error ?? "") }
        }
    }
}
