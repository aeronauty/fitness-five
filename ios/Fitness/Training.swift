import Foundation

/// A civil date. Work on whole Gregorian days, including across daylight saving
/// changes. Rebuild local noon only for display and notification scheduling.
struct Day: Hashable, Codable, Comparable {
    let index: Int
    static var today: Day { Day(.now) }
    static var calendar: Calendar { Calendar(identifier: .gregorian) }
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    init(_ date: Date, zone: TimeZone = .current) {
        var local = Self.calendar
        local.timeZone = zone
        let civil = local.dateComponents([.year, .month, .day], from: date)
        index = Int(Self.utc.date(from: civil)!.timeIntervalSinceReferenceDate / 86400)
    }
    private init(index: Int) { self.index = index }
    func adding(_ days: Int) -> Day { Day(index: index + days) }
    var weekday: Int { (index % 7 + 7) % 7 } // Monday = 0
    var monday: Day { adding(-weekday) }
    var date: Date {
        let instant = Date(timeIntervalSinceReferenceDate: Double(index) * 86400)
        var civil = Self.utc.dateComponents([.year, .month, .day], from: instant)
        civil.hour = 12
        return Self.calendar.date(from: civil) ?? instant
    }
    var short: String { date.formatted(.dateTime.day().month(.abbreviated)) }
    var iso: String { dayString(date) }
    static func < (lhs: Day, rhs: Day) -> Bool { lhs.index < rhs.index }
}

func dayString(_ date: Date = .now, in zone: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    let d = cal.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
}

struct Block: Decodable, Hashable {
    let name, modality: String
    var amount: Double
    let unit: String
    var detail: String
    let segment: String?
    var cardio: Bool { modality.hasPrefix("cardio") }
}

struct Plan: Decodable, Identifiable {
    let kind: String
    var title: String
    var minutes: Double
    var blocks: [Block]
    var heavyLower = false
    var deload = false
    var id: String { kind }
    var isLift: Bool { blocks.contains { $0.unit == "sets" } }
    var isRest: Bool { kind == "rest" }
    var cardio: Double { blocks.filter(\.cardio).reduce(0) { $0 + $1.amount } }
    var symbol: String {
        switch kind {
        case "walk", "long_run", "zone2": return "figure.walk"
        case "intervals": return "figure.run"
        case "mobility_30", "unwind", "stretch": return "figure.flexibility"
        case "rest": return "moon.stars.fill"
        case "power_strength_a", "power_strength_b": return "bolt.fill"
        default: return "dumbbell.fill"
        }
    }

    /// The advanced templates budget 2.5 minutes per work set. Keep whole
    /// lifts where possible, and never squeeze the same work into less time.
    func fitted(minutes limit: Int?, deload: Bool) -> Plan? {
        var p = self
        let strength = blocks.firstIndex { $0.unit == "sets" }
        if deload && !isRest {
            p.deload = true
            for i in blocks.indices where ["sets", "contacts"].contains(blocks[i].unit) {
                let b = blocks[i]
                p.blocks[i].amount = floor(b.amount / 2)
                if b.unit == "sets" { p.minutes -= (b.amount - p.blocks[i].amount) * 2.5 }
            }
        }
        guard let limit, p.minutes > Double(limit) else { return p }
        let budget = Double(limit)
        if let i = strength {
            let count = Int(p.blocks[i].amount)
            let slot = count - Int(ceil((p.minutes - budget) / 2.5))
            let perLift = max(1, count / 3)
            guard slot >= perLift else { return nil }
            let kept = slot / perLift * perLift
            p.minutes -= Double(count - kept) * 2.5
            p.blocks[i].amount = Double(kept)
            return p
        }
        guard let i = p.blocks.firstIndex(where: { $0.cardio || kind == "mobility_30" }) else { return nil }
        let fixed = p.minutes - p.blocks[i].amount
        var left = budget - fixed
        if kind == "mobility_30" {
            guard budget >= 10 else { return nil }
            if left < 10 { p.blocks = [p.blocks[i]]; left = budget }
            p.title = "\(Int(left)) min mobility"
        } else if kind == "walk" {
            guard left >= 4 else { return nil }
        } else {
            guard left >= 15 else { return nil }
            if kind == "intervals" {
                left = floor(left / 5) * 5
                p.blocks[i].detail = "\(Int(left / 5)) rounds of 3 minutes hard and 2 easy"
            }
        }
        p.minutes = kind == "mobility_30" && budget < 15 ? budget : fixed + left
        p.blocks[i].amount = left
        return p
    }
}

struct HRZone {
    let low, high: Int
    init?(_ modality: String, _ maximum: Int?) {
        guard let maximum, ["cardio_easy", "cardio_hard"].contains(modality) else { return nil }
        let easy = modality == "cardio_easy"
        low = Int((Double(maximum) * (easy ? 0.60 : 0.90)).rounded())
        high = Int((Double(maximum) * (easy ? 0.70 : 0.95)).rounded())
    }
}

/// A snapshot keeps the actual workout stable even if recovery changes or midnight passes.
struct Workout {
    let plan: Plan
    let guide: [Segment?]
    let activity: String?
    let maximum: Int?
    var hr: [HRZone?] { plan.blocks.map { HRZone($0.modality, maximum) } }
    var jogHr: HRZone? { HRZone("cardio_easy", maximum) }

    /// Account for warm-up, recovery and stretching before sharing the rest
    /// between sets and explosive work.
    var spans: [Double] {
        let timed = plan.blocks.reduce(0.0) { $0 + ($1.unit == "min" ? $1.amount : 0) }
        let rest = max(0, plan.minutes - timed)
        let sets = plan.blocks.first(where: { $0.unit == "sets" })?.amount ?? 0
        let power = plan.blocks.contains { $0.unit == "contacts" }
        return plan.blocks.map { block in
            if block.unit == "min" { return block.amount * 60 }
            let lifting = power ? min(rest, sets * 2.5) : rest
            return (block.unit == "sets" ? lifting : rest - lifting) * 60
        }
    }
}

struct Lift: Identifiable {
    let name, exerciseId: String
    let sets: Int
    let loadKg: Double?
    let reps: Int?
    var id: String { exerciseId }
}

struct SetLog: Codable, Equatable {
    let exerciseId: String
    let reps: Int
    let loadKg: Double
}

struct SessionLog: Codable, Identifiable {
    var id = UUID()
    let day: Day
    let kind, title: String
    var strengthSets = 0, groundContacts = 0
    var easyMin = 0.0, hardMin = 0.0, mobilityMin = 0.0, stretchMin = 0.0, runKm = 0.0
    var minutes = 0.0
    var heavyLower = false, deload = false, practice = false
    var sets: [SetLog] = []
    var legs: [Leg] = []

    init(plan: Plan, day: Day, practice: Bool = false) {
        self.day = day
        kind = plan.kind
        title = plan.title
        heavyLower = plan.heavyLower
        deload = plan.deload
        minutes = plan.minutes
        self.practice = practice
        for b in plan.blocks {
            switch b.modality {
            case "strength" where b.unit == "sets": strengthSets += Int(b.amount)
            case "strength" where b.segment == "chair_strength": strengthSets += 3
            case "power": groundContacts += b.unit == "contacts" ? Int(b.amount) : 0
            case "cardio_easy": easyMin += b.amount
            case "cardio_hard":
                hardMin += b.amount * 0.6
                easyMin += b.amount * 0.4
            case "mobility": mobilityMin += b.amount
            case "stretch": stretchMin += b.amount
            default: break
            }
        }
    }
}

struct RecoveryDay: Codable, Equatable {
    let day: String
    let restingHr, hrvMs, sleepH: Double?
    var measured: Bool { restingHr != nil || hrvMs != nil || sleepH != nil }
}

struct Measure: Codable, Equatable {
    let day, metric: String
    let value: Double
}

extension String {
    var decimalValue: Double? {
        guard let n = Double(trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")),
              n.isFinite else { return nil }
        return n
    }
}

struct Movement: Identifiable {
    let id: Int
    let block: Int
    let from, to: Double
    let detail: SegmentItem?
}

extension Workout {
    var movements: [Movement] {
        let spans = spans
        var output: [Movement] = []
        var from = 0.0
        for i in plan.blocks.indices {
            let items = guide[i]?.items ?? []
            let span = spans[i]
            defer { from += span }
            if items.isEmpty {
                output.append(Movement(id: output.count, block: i, from: from, to: from + span, detail: nil))
                continue
            }
            let weights = items.map { $0.minutes ?? Double($0.sets ?? 1) }
            let total = max(0.01, weights.reduce(0,+))
            var cursor = from
            for (j, item) in items.enumerated() {
                let end = j == items.count - 1 ? from + span : cursor + span * weights[j] / total
                output.append(Movement(id: output.count, block: i, from: cursor, to: end, detail: item))
                cursor = end
            }
        }
        return output
    }
}
