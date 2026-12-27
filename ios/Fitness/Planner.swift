import Foundation

struct DayChoices: Codable, Equatable {
    var day = Day.today
    var minutes: Int?
    var sore = false
    var pinned: String?
    var activity: String?
}

struct Listen: Codable, Identifiable {
    var id = UUID()
    let day: Day
    let episode: String
    let seconds: Int
}

struct Journal: Codable {
    var version = 1
    var advanced = false
    var template = false
    var kit = "bodyweight"
    var maxHR: Int?
    var health = false
    var useWatch = false
    var mindful = true
    var rotation = Rotation()
    var choices = DayChoices()
    var sessions: [SessionLog] = []
    var listens: [Listen] = []
    var recovery: [RecoveryDay] = []
    var measures: [Measure] = []
    var positions: [String: Double] = [:]
    var lapKm: Double = 0

    func choices(on day: Day) -> DayChoices { choices.day == day ? choices : DayChoices(day: day) }
    mutating func log(_ session: SessionLog) {
        guard !sessions.contains(where: { $0.id == session.id }) else { return }
        sessions.append(session)
    }

    /// Rep targets come from the same lift with the same equipment.
    func lifts(for workout: Workout) -> [Lift] {
        workout.plan.blocks.indices.filter { workout.plan.blocks[$0].unit == "sets" }.flatMap { i -> [Lift] in
            guard let guide = workout.guide[i] else { return [] }
            return guide.items.compactMap { item in
                guard let id = item.detail.libraryId, let count = item.sets else { return nil }
                let previous = sessions.last { log in log.sets.contains { $0.exerciseId == id } }
                let logs = previous?.sets.filter { $0.exerciseId == id } ?? []
                let kg = logs.map(\.loadKg).min()
                let reps = logs.map(\.reps).min()
                let increase = (reps ?? 0) >= 10 && (kg ?? 0) > 0 && !workout.plan.deload && logs.count >= count
                return Lift(name: item.detail.name, exerciseId: id, sets: count,
                            loadKg: kg.map { increase ? $0 + 2.5 : $0 },
                            reps: reps.map { increase ? 6 : min(10, $0 + 1) })
            }
        }
    }
}

struct Goal: Identifiable {
    let id, title, symbol: String
    let amount, target: Int
    let unit: String
    var fraction: Double { target == 0 ? 1 : min(1, Double(amount) / Double(target)) }
    var summary: String { "\(amount) of \(target) \(unit)" }
}

struct Week {
    let sessions: [SessionLog]
    let goals: [Goal]
    let runLeft: Double
    init(_ journal: Journal, day: Day, reduced: Bool) {
        let start = day.monday
        let this = journal.sessions.filter { start <= $0.day && $0.day <= day }
        sessions = this
        let last = journal.sessions.filter { start.adding(-7) <= $0.day && $0.day < start }
        runLeft = max(0, max(12, last.map(\.runKm).reduce(0,+) * 1.10) - this.map(\.runKm).reduce(0,+))
        func days(_ condition: (SessionLog) -> Bool) -> Int { Set(this.filter(condition).map(\.day)).count }
        let volume = this.map(\.groundContacts).reduce(0,+)
        let cardio = Int(this.map { $0.easyMin + $0.hardMin }.reduce(0,+).rounded())
        let trained = journal.advanced
        goals = [
            Goal(id: "cardio", title: "Cardio", symbol: "figure.walk", amount: cardio, target: trained ? 145 : 60, unit: "min"),
            Goal(id: "strength", title: "Strength", symbol: "dumbbell", amount: days { $0.strengthSets > 0 },
                 target: trained ? 3 : 2, unit: "days"),
            Goal(id: "power", title: "Power", symbol: "bolt", amount: volume,
                 target: (trained ? 100 : 10) / (reduced ? 2 : 1), unit: trained ? "reps" : "rises"),
            Goal(id: "mobility", title: "Mobility", symbol: "figure.flexibility", amount: days { $0.mobilityMin > 0 },
                 target: 5, unit: "days"),
            Goal(id: "stretch", title: "Stretching", symbol: "figure.cooldown", amount: days { $0.stretchMin > 0 },
                 target: 5, unit: "days")
        ]
    }
}

/// A first-party rule engine is the sole source of eligible plans. The same
/// gates apply to manual picks, automatic choices and any assistant preview.
struct Planner {
    let day: Day
    let choices: DayChoices
    let done: [SessionLog]
    let flags: [String]
    let reduced: Bool
    let week: Week
    let options: [Plan]
    let selected: Plan
    let reason: String
    let activities: [String]
    let activity: String?
    let maximum: Int?
    let restricted: Bool
    let restDay: Bool
    var easyOnly: Bool { restricted || restDay || reduced || !done.isEmpty }
    var workout: Workout { Library.shared.workout(selected, activity: activity, maximum: maximum) }

    init(_ data: Journal, day today: Day = .today, library: Library = .shared) {
        day = today
        let prefs = data.choices(on: today)
        choices = prefs
        let history = data.sessions.filter { !$0.practice && $0.day <= today }
        let last = history.filter { $0.day == today.adding(-1) }
        let doneToday = history.filter { $0.day == today }
        done = doneToday
        let recovery = data.health ? data.recovery : []
        let warnings = Self.flags(recovery, on: today)
        flags = warnings
        let reduce = Self.deload(history, recovery: recovery, day: today)
        reduced = reduce
        let progress = Week(data, day: today, reduced: reduce)
        week = progress
        maximum = data.maxHR
        let protected = !warnings.isEmpty || prefs.sore
        restricted = protected
        let trained = Set(history.filter { $0.kind != "rest" }.map(\.day))
        let rest = (1...6).allSatisfy { trained.contains(today.adding(-$0)) }
        restDay = rest
        let yesterdayStrength = last.contains { $0.strengthSets > 0 }
        let recent = history.filter { $0.day >= today.adding(-6) }
        let easy = recent.map(\.easyMin).reduce(0,+)
        let hard = recent.map(\.hardMin).reduce(0,+)
        var pool = Everyday.basics
        if data.advanced, let advanced = library.plans[data.kit] {
            pool = advanced.filter { !$0.isRest } + pool
        }
        let eligible: [Plan] = pool.compactMap { plan in
            if plan.isRest { return plan }
            if rest || !doneToday.isEmpty { return nil }
            if protected && !["unwind", "walk", "mobility_30"].contains(plan.kind) { return nil }
            if prefs.sore && plan.kind != "unwind" { return nil }
            if yesterdayStrength && (plan.isLift || plan.kind == "chair") { return nil }
            if reduce && plan.kind == "chair" { return nil }
            if data.kit == "bodyweight" && ["long_run", "zone2", "intervals"].contains(plan.kind) {
                // A no-machine option still needs room under the running limit.
                guard let fitted = plan.fitted(minutes: prefs.minutes, deload: reduce),
                      fitted.cardio / 6.5 <= progress.runLeft else { return nil }
            }
            if plan.kind == "intervals" {
                guard !reduce, !last.contains(where: { $0.heavyLower || $0.hardMin > 0 }),
                      (hard + 25) / (easy + hard + 25) <= 0.20 else { return nil }
            }
            let limit = protected ? min(20, prefs.minutes ?? 20) : prefs.minutes
            return plan.fitted(minutes: limit, deload: reduce)
        }
        options = eligible
        let chosen: Plan
        let why: String
        let sequence = data.advanced
            ? ["power_strength_a", "zone2", "power_strength_b", "rest", "intervals", "strength_c", "long_run"]
            : ["chair", "walk", "unwind", "chair", "walk", "walk", "rest"]
        if !doneToday.isEmpty {
            chosen = Everyday.rest
            why = "Your session is in the log. Take a break or choose a short practice below."
        } else if rest {
            chosen = Everyday.rest
            why = "Six training days in a row. Leave today free for recovery."
        } else if let pinned = eligible.first(where: { $0.kind == prefs.pinned }) {
            chosen = pinned
            why = "You chose this session for today. Your time and recovery limits still apply."
        } else if prefs.sore {
            chosen = eligible.first ?? Everyday.rest
            why = "With sore legs, leave out jumps and heavy work. Skip any uncomfortable movement."
        } else if !warnings.isEmpty {
            chosen = eligible.first(where: { $0.kind == "unwind" }) ?? Everyday.rest
            why = "Your recent readings suggest taking it easy. Rest is also an option."
        } else if data.template, let planned = eligible.first(where: { $0.kind == sequence[today.weekday] }) {
            chosen = planned
            why = "This is today's session in your weekly routine."
        } else {
            let scored = eligible.map { ($0, Self.score($0, week: progress, advanced: data.advanced)) }
            chosen = scored.max(by: { $0.1 < $1.1 })?.0 ?? Everyday.rest
            if chosen.isRest { why = "You've covered your weekly goals. Make space for recovery." }
            else if chosen.kind == "unwind" || chosen.kind == "mobility_30" {
                why = "Make room for comfortable movement today, with time to stretch."
            } else if chosen.cardio > 0 {
                why = yesterdayStrength ? "You did strength work yesterday. Change the pace with cardio." :
                    "You've logged \(progress.goals[0].amount) minutes of cardio this week. This session adds \(Int(chosen.cardio)) more."
            } else {
                why = "You've trained strength on \(progress.goals[1].amount) of \(progress.goals[1].target) days this week. This session also works on power and flexibility."
            }
        }
        var actual = chosen
        var available: [String] = []
        if chosen.cardio > 0 && chosen.kind != "walk" {
            available = data.kit == "bodyweight" ? [] : ["row", "ride"]
            if chosen.cardio / 6.5 <= progress.runLeft { available.append("run") }
        }
        activities = available
        let chosenActivity = available.first { $0 == prefs.activity } ?? available.first
        activity = chosen.kind == "walk" ? "walk" : chosenActivity
        if chosen.kind == "long_run", let chosenActivity { actual.title = "Long easy \(chosenActivity)" }
        selected = actual
        reason = why
    }

    private static func score(_ p: Plan, week: Week, advanced: Bool) -> Double {
        if p.isRest { return 0.12 }
        let modes = Set(p.blocks.map(\.modality))
        var score = 0.0
        for goal in week.goals {
            if goal.id == "cardio" && p.cardio > 0 {
                score += (1 - goal.fraction) * 1.6
            } else if modes.contains(goal.id) {
                score += (1 - goal.fraction) * (goal.id == "strength" || goal.id == "power" ? 1 : 0.5)
            }
        }
        if p.kind == "intervals" && !week.sessions.contains(where: { $0.hardMin > 0 }) { score += 1.2 }
        // Once the long flow is covered, prefer the longer easy outing. Give
        // the third lift room before a six-day rest, even with no power reps due.
        if p.kind == "long_run" && week.sessions.contains(where: { $0.kind == "zone2" }) && week.goals[0].fraction < 1 { score += 0.1 }
        if p.isLift && week.goals[1].amount == 2 { score += 0.45 }
        if advanced && Everyday.basics.contains(where: { $0.kind == p.kind }) { score *= 0.5 }
        let repeats = week.sessions.filter { $0.kind == p.kind }.count
        if p.isLift || p.kind == "long_run" { score -= Double(repeats) * 0.35 }
        return score
    }

    static func flags(_ readings: [RecoveryDay], on day: Day, carry: Bool = true) -> [String] {
        guard !readings.isEmpty else { return [] }
        let stamp = day.iso
        guard let current = readings.first(where: { $0.day == stamp && $0.measured }) else {
            if !carry { return [] }
            return flags(readings, on: day.adding(-1), carry: false).map { "Yesterday · \($0)" }
        }
        let start = day.adding(-28).iso
        let prior = readings.filter { $0.day >= start && $0.day < stamp }.sorted { $0.day < $1.day }
        func baseline(_ key: KeyPath<RecoveryDay, Double?>, isOutlier: (Double, Double) -> Bool) -> Double? {
            var clean: [Double] = []
            func median() -> Double? {
                let values = clean.suffix(7).sorted()
                guard values.count >= 3 else { return nil }
                return (values[values.count / 2] + values[(values.count - 1) / 2]) / 2
            }
            for value in prior.compactMap({ $0[keyPath: key] }) {
                if let centre = median(), isOutlier(value, centre) { continue }
                clean.append(value)
            }
            return median()
        }
        var out: [String] = []
        if let n = current.sleepH, n < 6 { out.append("Less than six hours of sleep") }
        if let n = current.restingHr, let m = baseline(\.restingHr, isOutlier: { $0 > $1 + 5 }), n > m + 5 {
            out.append("Resting pulse above your usual range")
        }
        if let n = current.hrvMs, let m = baseline(\.hrvMs, isOutlier: { $0 < $1 * 0.85 }), n < m * 0.85 {
            out.append("Heart rate variability below your usual range")
        }
        return out
    }

    static func deload(_ history: [SessionLog], recovery: [RecoveryDay], day: Day) -> Bool {
        let days = Set(history.filter { $0.deload && $0.day < day }.map(\.day)).sorted(by: >)
        if var first = days.first, day.index - first.index < 7 {
            for earlier in days.dropFirst() {
                if first.index - earlier.index >= 7 { break }
                first = earlier
            }
            if day.index - first.index < 7 { return true }
            if day.index - first.index == 7 { return false }
        }
        if !recovery.isEmpty && (0..<3).allSatisfy({ !flags(recovery, on: day.adding(-$0), carry: false).isEmpty }) {
            return true
        }
        var weeks = 0
        for i in 1...52 {
            let start = day.monday.adding(-7 * i)
            let wk = history.filter { $0.day >= start && $0.day < start.adding(7) }
            if wk.isEmpty || wk.contains(where: \.deload) { break }
            if wk.count >= 2 { weeks += 1 }
            if weeks >= 5 { return true }
        }
        return weeks >= 3 && (1...7).contains { !flags(recovery, on: day.adding(-$0)).isEmpty }
    }
}
