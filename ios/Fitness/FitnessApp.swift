import SwiftUI

enum Installation {
    #if DEBUG
    static let testing = ProcessInfo.processInfo.arguments.contains("-fitness-ui-test")
    #else
    static let testing = false
    #endif
    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: testing ? "UITests" : "FitnessFive", directoryHint: .isDirectory)
    }
}

@main
struct FitnessApp: App {
    @StateObject private var store: FitnessStore
    @StateObject private var sessions = SessionRouter()
    @StateObject private var audio = MindfulPlayer()
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        if Installation.testing {
            let file = Installation.folder.appending(path: "journal.json")
            _store = StateObject(wrappedValue: FitnessStore(file: file, fresh: !ProcessInfo.processInfo.arguments.contains("-continue")))
            return
        }
        #endif
        _store = StateObject(wrappedValue: FitnessStore())
    }

    var body: some Scene {
        WindowGroup {
            HomeTabs()
                .fullScreenCover(item: $sessions.running, onDismiss: sessions.didDismiss) { ticket in
                    WorkoutView(ticket: ticket)
                }
                .sheet(item: $sessions.summary) { summary in
                    ReviewSession(summary: summary)
                }
                .environmentObject(sessions)
                .environmentObject(store)
                .environmentObject(audio)
                .tint(Palette.accent)
                .onChange(of: store.data.useWatch, initial: true) { _, enabled in
                    PhoneLink.shared.enable(enabled)
                }
                .task { await store.refresh() }
                .onChange(of: phase) { _, next in
                    if next == .active { Task { await store.refresh() } }
                    else { audio.savePosition() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    Task { await store.refresh() }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    Task { await store.refresh() }
                }
                .alert("Fitness Five", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                    Button("OK") { store.error = nil }
                } message: { Text(store.error ?? "") }
        }
    }
}

struct HomeTabs: View {
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var audio: MindfulPlayer
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: 0) { TodayView() }
            Tab("Check-ins", systemImage: "chart.xyaxis.line", value: 1) { CheckInsView() }
            Tab("Week", systemImage: "calendar", value: 2) { WeekView() }
            if store.data.mindful {
                Tab("Pause", systemImage: "waveform", value: 3) { MindfulView() }
            }
            Tab("Settings", systemImage: "gearshape", value: 4) { SettingsView() }
        }
        .onChange(of: store.data.mindful) { _, enabled in
            if !enabled { audio.stop() }
        }
    }
}
