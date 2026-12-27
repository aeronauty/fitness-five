import SwiftUI

struct LiftEntry: Identifiable {
    let lift: Lift
    var reps, kg: String
    var count: Int
    var id: String { lift.id }
    init(_ lift: Lift) {
        self.lift = lift
        count = lift.sets
        reps = lift.reps.map(String.init) ?? ""
        kg = lift.loadKg.map { $0.formatted(.number.grouping(.never)) } ?? ""
    }
    var valid: Bool {
        count == 0 || (reps.isEmpty && kg.isEmpty) ||
            ((1...200).contains(Int(reps) ?? -1) && (0...1000).contains(kg.decimalValue ?? -1))
    }
    var sets: [SetLog] {
        guard count > 0, valid, let n = Int(reps), let load = kg.decimalValue else { return [] }
        return Array(repeating: SetLog(exerciseId: lift.id, reps: n, loadKg: load), count: count)
    }
}

/// A stopped clock is not consent to credit the full prescription. Keep the
/// measured duration and allow corrections before any log entry is created.
struct ReviewSession: View {
    let summary: Summary
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SessionLog
    @State private var lifts: [LiftEntry] = []
    @State private var distance = ""
    @State private var saving = false
    @State private var prepared = false
    @State private var issue: String?
    private var workout: Workout { summary.ticket.workout }
    private var early: Bool { (summary.elapsed ?? .infinity) + 2 < workout.plan.minutes * 60 }
    init(summary: Summary) {
        self.summary = summary
        let ticket = summary.ticket
        var log = SessionLog(plan: ticket.workout.plan, day: ticket.day, practice: ticket.practice)
        log.id = ticket.id
        if let elapsed = summary.elapsed {
            log.minutes = max(1, (elapsed / 60).rounded())
            if elapsed + 2 < ticket.workout.plan.minutes * 60 {
                log.groundContacts = 0; log.strengthSets = 0
                log.mobilityMin = 0; log.stretchMin = 0; log.easyMin = 0; log.hardMin = 0
                log.heavyLower = false
                var left = elapsed / 60
                for i in ticket.workout.plan.blocks.indices {
                    let b = ticket.workout.plan.blocks[i]
                    let worked = min(max(left, 0), ticket.workout.spans[i] / 60)
                    switch b.modality {
                    case "mobility": log.mobilityMin += worked
                    case "stretch": log.stretchMin += worked
                    case "cardio_easy": log.easyMin += worked
                    case "cardio_hard": log.hardMin += worked * 0.6; log.easyMin += worked * 0.4
                    default: break
                    }
                    left -= worked
                }
            }
        }
        _draft = State(initialValue: log)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(draft.title).font(.title2.bold())
                    if let elapsed = summary.elapsed { LabeledContent("On the clock", value: floor(elapsed).clockText) }
                    Stepper("\(Int(draft.minutes)) min total", value: $draft.minutes, in: 1...720, step: 1)
                    if early {
                        Button("I completed the full plan") {
                            let oldId = draft.id
                            draft = SessionLog(plan: workout.plan, day: summary.ticket.day, practice: summary.ticket.practice)
                            draft.id = oldId
                            lifts = store.data.lifts(for: workout).map(LiftEntry.init)
                        }
                    }
                } footer: {
                    Text(early ? "You finished early. Check what you actually did. Sets and power reps start at zero." :
                         "Check the amounts you completed before saving. Minutes are rounded to the nearest minute.")
                }
                Section("Work completed") {
                    let blocks = workout.plan.blocks
                    if blocks.contains(where: { $0.modality == "strength" && $0.segment == "chair_strength" }) {
                        Stepper("\(draft.strengthSets) strength sets", value: $draft.strengthSets, in: 0...100)
                    }
                    if blocks.contains(where: { $0.modality == "power" }) {
                        Stepper("\(draft.groundContacts) power reps", value: $draft.groundContacts, in: 0...500)
                    }
                    if workout.plan.cardio > 0 || !summary.marks.isEmpty {
                        quantity("easy cardio", $draft.easyMin)
                        if blocks.contains(where: { $0.modality == "cardio_hard" }) { quantity("hard cardio", $draft.hardMin) }
                        if workout.activity == "run" || !summary.marks.isEmpty {
                            TextField("Distance run in km", text: $distance).keyboardType(.decimalPad)
                        }
                    }
                    quantity("mobility", $draft.mobilityMin)
                    quantity("stretching", $draft.stretchMin)
                    if let stats = loopLine(draft.legs) { Text(stats) }
                }
                ForEach($lifts) { $entry in
                    Section(entry.lift.name) {
                        Stepper("\(entry.count) working sets", value: $entry.count, in: 0...50)
                        if entry.count > 0 {
                            TextField("Reps per set", text: $entry.reps).keyboardType(.numberPad)
                            TextField("Load in kg", text: $entry.kg).keyboardType(.decimalPad)
                            if !entry.valid { Text("Enter reps and load, or leave both blank. Use 0 for bodyweight.").font(.footnote) }
                        }
                    }
                }
                if let issue { Section { Text(issue).foregroundStyle(.red) } }
            }
            .paperList().navigationTitle("Review session").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Discard") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(saving || !prepared || !lifts.allSatisfy(\.valid))
                }
            }
            .interactiveDismissDisabled(saving)
            .task {
                guard !prepared else { return }
                lifts = store.data.lifts(for: workout).map(LiftEntry.init)
                if early { for i in lifts.indices { lifts[i].count = 0 } }
                if !summary.marks.isEmpty {
                    if store.data.health {
                        draft.legs = await HealthSync.legs(summary.marks, live: store.data.useWatch ? PhoneLink.shared.samples : [])
                    } else { draft.legs = legStats(summary.marks, samples: []) }
                    let totals = loopTotals(draft.legs, lapKm: max(0, store.data.lapKm))
                    draft.easyMin = totals.easyMin
                    if totals.runKm > 0 { distance = totals.runKm.formatted(.number.grouping(.never)) }
                }
                prepared = true
            }
        }
    }

    private func quantity(_ name: String, _ amount: Binding<Double>) -> some View {
        Stepper("\(amount.wrappedValue.formatted(.number.precision(.fractionLength(0...1)))) min \(name)",
                value: amount, in: 0...720, step: 1)
    }
    private func save() {
        guard !saving else { return }
        guard distance.isEmpty || (0...500).contains(distance.decimalValue ?? -1) else {
            issue = "Enter the distance in kilometres, or leave it blank."; return
        }
        guard draft.easyMin + draft.hardMin + draft.stretchMin + draft.mobilityMin <= draft.minutes + 0.51 else {
            issue = "The movement minutes add up to more than the total. Adjust the times above."; return
        }
        saving = true
        draft.runKm = distance.decimalValue ?? 0
        draft.sets = lifts.flatMap(\.sets)
        if !lifts.isEmpty {
            draft.strengthSets = lifts.map(\.count).reduce(0,+)
            draft.heavyLower = workout.plan.heavyLower && draft.strengthSets > 0
        }
        if store.update({ $0.log(draft) }) { dismiss() }
        else { saving = false; issue = "Couldn’t save. Check the available space on this iPhone." }
    }
}
