import HealthKit
import SwiftUI
import WatchKit

@main
struct FitnessWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate
    var body: some Scene { WindowGroup { WatchView() } }
}

/// The phone opens the app with a workout configuration when a session starts on it.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() { WatchWorkout.shared.activate() }
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) { Task { await WatchWorkout.shared.start(workoutConfiguration) } }
}

/// Heart rate, the leg you're on and how long for, one button to switch, End below.
struct WatchView: View {
    @ObservedObject private var w = WatchWorkout.shared

    var body: some View {
        if w.running {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                ScrollView {
                    VStack(spacing: 8) {
                        HStack {
                            Image(systemName: "heart.fill").foregroundStyle(.red)
                            Text(w.bpm.map { "\(Int($0))" } ?? "--")
                                .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                            Text("bpm").foregroundStyle(.secondary)
                        }
                        Text("\(w.leg == "jog" ? "Jog \(w.jogs)" : w.title)  "
                             + Duration.seconds(tl.date.timeIntervalSince(w.legStart)).formatted(.time(pattern: .minuteSecond)))
                            .font(.headline).monospacedDigit()
                        if w.loops {
                            Button {
                                w.switchLeg()
                            } label: {
                                Label(w.leg == "jog" ? "Back home" : "Out for a jog",
                                      systemImage: w.leg == "jog" ? "dumbbell" : "figure.run")
                            }.tint(.green)
                        }
                        Button("End", role: .destructive) { w.end() }
                            .padding(.top, 24)
                    }
                }
            }
        } else {
            VStack(spacing: 12) {
                Text(w.issue ?? "Start from your iPhone or record a workout here.").font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(w.starting ? "Starting…" : "Start") { Task { await w.start() } }
                    .tint(.green).disabled(w.starting)
            }
        }
    }
}
