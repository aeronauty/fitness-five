import HealthKit
import SwiftUI

/// Live heart rate while a session is on: the newest heart-rate sample Health has, as the Apple Watch writes it.
/// The watch app's readings arrive straight away through PhoneLink; this covers sessions without it.
@MainActor
final class HeartRateMonitor: ObservableObject {
    @Published var bpm: Double?
    @Published var at: Date?
    private var query: HKAnchoredObjectQuery?

    func start(from: Date) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let type = HKQuantityType(.heartRate)
        let unit = HKUnit.count().unitDivided(by: .minute())
        let since = HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-120), end: nil)
        let handle: @Sendable (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = { [weak self] _, samples, _, _, _ in
            guard let last = (samples as? [HKQuantitySample])?.max(by: { $0.endDate < $1.endDate }) else { return }
            let value = last.quantity.doubleValue(for: unit), when = last.endDate
            Task { @MainActor in
                guard let self, (self.at ?? .distantPast) <= when else { return }
                self.bpm = value
                self.at = when
            }
        }
        let q = HKAnchoredObjectQuery(type: type, predicate: since, anchor: nil, limit: HKObjectQueryNoLimit, resultsHandler: handle)
        q.updateHandler = handle
        HealthSync.store.execute(q)
        query = q
    }

    func stop() {
        if let query { HealthSync.store.stop(query) }
        query = nil
    }
}

struct Ticket: Identifiable {
    let id = UUID()
    let workout: Workout
    let day = Day.today
    let practice: Bool
}

struct Summary: Identifiable {
    let ticket: Ticket
    let elapsed: TimeInterval?
    let marks: [LegMark]
    var id: UUID { ticket.id }
}

@MainActor
final class SessionRouter: ObservableObject {
    @Published var running: Ticket?
    @Published var summary: Summary?
    private var pending: Summary?
    func start(_ workout: Workout, practice: Bool = false) {
        guard !workout.plan.blocks.isEmpty, running == nil else { return }
        running = Ticket(workout: workout, practice: practice)
    }
    func end(elapsed: TimeInterval, marks: [LegMark]) {
        guard let ticket = running else { return }
        pending = Summary(ticket: ticket, elapsed: elapsed, marks: marks)
        running = nil
    }
    func didDismiss() { summary = pending; pending = nil }
    func review(_ workout: Workout) {
        summary = Summary(ticket: Ticket(workout: workout, practice: false), elapsed: nil, marks: [])
    }
}

struct WorkoutView: View {
    let ticket: Ticket
    @EnvironmentObject private var store: FitnessStore
    @EnvironmentObject private var sessions: SessionRouter
    @StateObject private var hr = HeartRateMonitor()
    @ObservedObject private var sound = WorkoutSound.shared
    @State private var watchIssue: String?
    @State private var started = Date.now
    @State private var pausedAt: Date?
    @State private var pausedSeconds = 0.0
    @State private var offset = 0.0
    @State private var loop = false
    @State private var legs: [LegMark] = []
    @State private var muted = false
    @State private var began = false
    @State private var exitConfirm = false
    @State private var demo: Exercise?
    @State private var ended = false
    private var workout: Workout { ticket.workout }
    private var watch: Bool { store.data.useWatch && !ticket.practice }

    private func elapsed(_ date: Date) -> Double {
        max(0, (pausedAt ?? date).timeIntervalSince(started) - pausedSeconds)
    }

    var body: some View {
        let moves = workout.movements
        NavigationStack {
            TimelineView(.periodic(from: started, by: 0.5)) { timeline in
                let seconds = elapsed(timeline.date)
                let cursor = max(0, seconds + offset)
                let current = moves.first { $0.to > cursor }
                let index = current?.block ?? max(0, workout.plan.blocks.count - 1)
                let group = loop ? (legs.last?.kind == "jog" ? "cardio" : "strength") : workout.plan.blocks[index].modality
                Page {
                    if loop, let leg = legs.last {
                        loopCard(leg, now: timeline.date)
                    } else if let current {
                        guidance(current, moves: moves, elapsed: cursor)
                    } else {
                        VStack(alignment: .leading, spacing: 15) {
                            Label("Time’s up", systemImage: "checkmark.circle.fill").font(.title.bold())
                            Text("Finish at your own pace. Review what you completed before saving.")
                            Button("Review session") { end() }.actionFill()
                        }.panel()
                    }
                    HStack {
                        Label(floor(seconds).clockText, systemImage: "timer")
                            .font(.title3.bold().monospacedDigit())
                        Spacer()
                        if store.data.health || watch { heart(index) }
                    }.panel()
                    if watch, let watchIssue { Text(watchIssue).font(.footnote) }
                    if let issue = sound.issue { Text(issue).font(.footnote) }
                    if !loop && current != nil {
                        HStack(spacing: 12) {
                            Button { pauseOrResume() } label: {
                                Label(pausedAt == nil ? "Pause" : "Resume", systemImage: pausedAt == nil ? "pause.fill" : "play.fill")
                                    .actionFill()
                            }
                            if let current {
                                Button {
                                    offset = current.to - elapsed(.now)
                                } label: { Label("Next", systemImage: "forward.end.fill").font(.headline).frame(minHeight: 50).padding(.horizontal, 22) }
                                    .background(Palette.surface, in: Capsule())
                            }
                        }.buttonStyle(.plain)
                        if pausedAt != nil && watch {
                            Text("The phone timer is paused. Your Watch continues recording.").font(.footnote)
                        }
                    }
                    if !ticket.practice && store.data.advanced && pausedAt == nil {
                        Toggle("Garage and jog loop", isOn: $loop).panel()
                            .onChange(of: loop) { _, on in
                                if on && legs.isEmpty {
                                    legs = [LegMark(kind: "garage", start: .now)]
                                    if watch { PhoneLink.shared.send(leg: "garage") }
                                } else if !on { legs = [] }
                            }
                    }
                    if !sound.names.isEmpty {
                        Button {
                            muted.toggle()
                            sound.muted = muted
                            if muted { sound.stop() }
                            else if pausedAt == nil { sound.play(group) }
                        } label: { Label(muted ? "Enable workout audio" : "Mute workout audio", systemImage: muted ? "speaker.slash" : "speaker.wave.2") }
                    }
                    Text("Stop for pain, dizziness or unusual breathlessness. Rest as needed. The timer is a guide.")
                        .font(.footnote).foregroundStyle(Palette.detail)
                }
                .onChange(of: "\(group)-\(pausedAt == nil)-\(current == nil && !loop)", initial: true) { _, _ in
                    if pausedAt != nil || (current == nil && !loop) { sound.stop() }
                    else { sound.play(group) }
                }
            }
            .navigationTitle(workout.plan.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { exitConfirm = true } }
                ToolbarItem(placement: .confirmationAction) { Button("End") { end() } }
            }
            .alert("Leave this session?", isPresented: $exitConfirm) {
                Button("Keep going", role: .cancel) {}
                Button("Leave without logging", role: .destructive) {
                    ended = true
                    if watch { PhoneLink.shared.endWatch() }
                    sessions.running = nil
                }
            } message: { Text(watch ? "The Watch may still save its workout in Apple Health." : "This session won’t be saved.") }
        }
        .onAppear {
            guard !began else { return }
            began = true
            started = .now
            sound.muted = false
            if store.data.health { hr.start(from: started) }
            if watch { PhoneLink.shared.startWatch(workout) }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onReceive(PhoneLink.shared.$issue) { watchIssue = $0 }
        .onReceive(PhoneLink.shared.$remoteLeg.compactMap { $0 }) { mark in
            guard watch, store.data.advanced, mark.start >= started else { return }
            if !loop { legs = [LegMark(kind: "garage", start: started)]; loop = true }
            if legs.last?.kind != mark.kind { legs.append(mark) }
        }
        .onReceive(PhoneLink.shared.$watchEnded.compactMap { $0 }) {
            if watch && $0 >= started { end(fromWatch: true) }
        }
        .onReceive(PhoneLink.shared.$hr.compactMap { $0 }) { reading in
            if watch && reading.at >= started && (hr.at ?? .distantPast) <= reading.at {
                hr.bpm = reading.bpm; hr.at = reading.at
            }
        }
        .onDisappear {
            hr.stop()
            sound.stop()
            sound.muted = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .sheet(isPresented: Binding(get: { demo != nil }, set: { if !$0 { demo = nil } })) {
            if let demo {
                NavigationStack {
                    ExerciseView(exercise: demo).toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { self.demo = nil } }
                    }
                }
            }
        }
    }

    private func guidance(_ movement: Movement, moves: [Movement], elapsed: Double) -> some View {
        let block = workout.plan.blocks[movement.block]
        let step = movement.detail
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(workout.guide[movement.block]?.title ?? block.name).eyebrow()
                Spacer()
                Text("\(movement.id+1) / \(moves.count)").font(.caption.monospacedDigit())
            }.foregroundStyle(Palette.leaf)
            Text(step?.detail.name ?? block.name.capitalized).font(.title.bold())
            Text((movement.to - elapsed).clockText)
                .font(.system(size: 66, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.55)
                .lineLimit(1).contentTransition(.numericText(countsDown: true))
            ProgressView(value: min(1, max(0, (elapsed - movement.from) / max(0.001, movement.to - movement.from))))
                .tint(Palette.leaf)
            if let step {
                if step.sets != nil || step.reps != nil { Text(step.dose).font(.headline) }
                Text(step.notes ?? step.detail.cues.first ?? block.detail).lineSpacing(3)
                if let load = step.load { Text(load).font(.subheadline) }
                if step.detail.animation != nil || step.detail.cues.count > 2 {
                    Button { demo = step.detail } label: { Label("See how", systemImage: "figure.strengthtraining.functional") }
                        .tint(Palette.leaf).buttonStyle(.bordered)
                }
            } else { Text(block.detail) }
            if moves.indices.contains(movement.id + 1), let next = moves[movement.id+1].detail {
                Divider().overlay(Color.white.opacity(0.3))
                Text("Next · \(next.detail.name)").font(.subheadline).foregroundStyle(Palette.leaf)
            }
        }
        .padding(22).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.pine, in: RoundedRectangle(cornerRadius: 26))
    }

    private func pauseOrResume() {
        let now = Date.now
        if let pausedAt { pausedSeconds += now.timeIntervalSince(pausedAt); self.pausedAt = nil }
        else { pausedAt = now }
    }

    private func end(fromWatch: Bool = false) {
        guard !ended else { return }
        ended = true
        if watch && !fromWatch { PhoneLink.shared.endWatch() }
        sessions.end(elapsed: elapsed(.now), marks: loop ? closeLegs(legs, at: .now) : [])
    }

    @ViewBuilder private func heart(_ i: Int) -> some View {
        let target = loop ? (legs.last?.kind == "jog" ? workout.jogHr : nil) : workout.hr[i]
        VStack(alignment: .trailing) {
            if let bpm = hr.bpm, (hr.at ?? .distantPast).timeIntervalSinceNow > -90 {
                Label("\(Int(bpm)) bpm", systemImage: "heart.fill").foregroundStyle(.red)
            } else { Text("Waiting for pulse").font(.footnote).foregroundStyle(Palette.detail) }
            if let target { Text("Guide · \(target.low)–\(target.high)").font(.caption) }
        }
    }

    private func loopCard(_ leg: LegMark, now: Date) -> some View {
        let jogging = leg.kind == "jog"
        return VStack(alignment: .leading, spacing: 16) {
            Text(jogging ? "Jog \(legs.filter { $0.kind == "jog" }.count)" : "Garage").font(.headline)
            Text(floor(now.timeIntervalSince(leg.start)).clockText).font(.largeTitle.bold().monospacedDigit())
            Button {
                let next = LegMark(kind: jogging ? "garage" : "jog", start: .now)
                legs.append(next)
                if watch { PhoneLink.shared.send(leg: next.kind, at: next.start) }
            } label: { Text(jogging ? "Back in the garage" : "Out for a jog").actionFill() }
            TextField("Lap length in km", value: store.binding(\.lapKm), format: .number).keyboardType(.decimalPad)
        }.panel()
    }
}
