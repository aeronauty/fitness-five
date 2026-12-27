import SwiftUI
import AVFoundation

/// Keep elapsed time independent of animation callbacks and stop announcements
/// when leaving the foreground. Never auto-save a measurement.
struct TestTimer: View {
    let check: Check
    let use: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var start: ContinuousClock.Instant?
    @State private var elapsed = -5.0
    @State private var finished = false
    @State private var speech = AVSpeechSynthesizer()
    @State private var voiced = true
    private var duration: Double { Double(check.limit ?? 0) }
    private var hold: Bool { if case .hold = check.timing { return true }; return false }
    var body: some View {
        NavigationStack {
            Page {
                Text(check.name).font(.title.bold())
                Text("Put the phone where you or a helper can see it. There’s a five-second lead-in. Stop at any discomfort.")
                    .foregroundStyle(.secondary)
                ZStack {
                    Circle().stroke(Palette.accent.opacity(0.12), lineWidth: 13)
                    Circle().trim(from: 0, to: min(1, max(0, elapsed / max(duration, 1))))
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 13, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 8) {
                        Text(finished ? "Stopped" : start == nil ? "Ready" : elapsed < 0 ? "Get ready" : hold ? "Elapsed" : "Remaining")
                            .eyebrow()
                        Text(clock).font(.system(size: 58, weight: .semibold, design: .rounded)).monospacedDigit()
                        if hold { Text("Up to \(Int(duration)) s").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 310)
                .padding(18).frame(maxWidth: .infinity)
                if finished {
                    if hold {
                        Button { use((elapsed * 10).rounded() / 10); dismiss() } label: {
                            Text("Use this time").actionFill()
                        }
                        if check.id == "one_leg_stand" {
                            Text("Compare both legs first. Use the shorter of the best times. You can edit before saving.")
                                .font(.subheadline)
                        }
                    } else {
                        Button { dismiss() } label: { Text("Enter result").actionFill() }
                    }
                    Button("Reset") { reset() }.frame(maxWidth: .infinity, minHeight: 44)
                } else if start != nil {
                    Button { if hold && elapsed >= 0 { finish() } else { reset() } } label: {
                        Text(hold && elapsed >= 0 ? "Stop timer" : "Cancel timer").actionFill()
                    }
                } else {
                    Toggle("Spoken start and stop", isOn: $voiced)
                    Button { start = ContinuousClock.now.advanced(by: .seconds(5)) } label: {
                        Label("Start timer", systemImage: "play.fill").actionFill()
                    }
                }
            }
            .navigationTitle("Test timer").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; speech.stopSpeaking(at: .immediate) }
        .onChange(of: phase) { _, next in if next == .background && start != nil { reset() } }
        .task(id: start) {
            guard let start else { return }
            while !Task.isCancelled {
                let delta = start.duration(to: .now).components
                let t = Double(delta.seconds) + Double(delta.attoseconds) / 1e18
                if elapsed < 0 && t >= 0 { say("Go") }
                elapsed = min(t, duration)
                if elapsed >= duration { finish(); break }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private var clock: String {
        if start == nil && !finished { return duration.clockText }
        if elapsed < 0 { return String(Int(ceil(-elapsed))) }
        if hold { return String(format: "%.1f s", elapsed) }
        return max(0, duration - elapsed).clockText
    }
    private func say(_ text: String) {
        guard voiced else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-GB")
        speech.speak(utterance)
    }
    private func finish() { start = nil; finished = true; say("Stop") }
    private func reset() { start = nil; finished = false; elapsed = -5; speech.stopSpeaking(at: .immediate) }
}
