import Foundation

struct Exercise: Decodable, Hashable {
    let id, name: String
    var libraryId: String?
    var equipment: [String]?
    let cues: [String]
    var faults: [String]?
    var easier, harder: String?
    var animation: Animation?
    var sources: [String]?
    static func == (a: Exercise, b: Exercise) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Segment {
    let title: String?
    let intent: String?
    let items: [SegmentItem]
    var sources: [String]?
}

struct SegmentItem: Identifiable {
    let id: Int
    var sets: Int?
    var reps: String?
    var minutes: Double?
    var restS: Int?
    var load, tempo, notes: String?
    let detail: Exercise
    var dose: String {
        var parts: [String] = []
        if let sets, let reps { parts.append("\(sets) × \(reps)") }
        else if let sets { parts.append("\(sets) sets") }
        else if let reps { parts.append(reps) }
        if let minutes {
            if minutes < 1 { parts.append("\(Int((minutes * 60).rounded())) sec") }
            else { parts.append("\(minutes.formatted(.number.precision(.fractionLength(0...1)))) min") }
        }
        if let restS { parts.append("rest \(restS) s") }
        return parts.joined(separator: ", ")
    }
}

/// Load the exercise cues and 3D movement data bundled with the app.
struct Library: Decodable {
    struct Template: Decodable {
        struct Item: Decodable {
            let exercise: String
            let sets: Int?
            let reps: String?
            let minutes: Double?
            let restS: Int?
            let load, tempo, notes: String?
            let notesByActivity: [String: String]?
        }
        let title, intent, shrink: String?
        let items: [Item]
        let sources: [String]?
    }
    let plans: [String: [Plan]]
    let segments: [String: Template]
    let exercises: [String: Exercise]
    let swap: [String: [String: String]]

    static let shared: Library = {
        guard let url = Bundle.main.url(forResource: "Training", withExtension: "json"),
              let data = try? Data(contentsOf: url), let library = try? decode(data) else {
            // The starter workouts are built in Swift and still work with a missing resource.
            return Library(plans: [:], segments: [:], exercises: [:], swap: [:])
        }
        return library
    }()
    static func decode(_ data: Data) throws -> Library {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Library.self, from: data)
    }

    func workout(_ plan: Plan, activity: String?, maximum: Int?) -> Workout {
        let guide = plan.blocks.map { guide($0, activity: activity, reduced: plan.deload) }
        return Workout(plan: plan, guide: guide, activity: activity, maximum: maximum)
    }

    func guide(_ block: Block, activity: String?, reduced: Bool) -> Segment? {
        guard let key = block.segment else { return nil }
        if let simple = Everyday.segments[key] {
            return simple.scaled(to: block, library: exercises)
        }
        guard let source = segments[key] else { return nil }
        let total = source.items.compactMap(\.minutes).reduce(0,+)
        var left = block.amount
        let liftCount = Int(block.amount)
        let keep = min(source.items.count, max(1, liftCount / (reduced ? 2 : 5)))
        // Divide each exercise's dose across its existing sets. On odd
        // halves, give one extra rep to the first moves until the total fits.
        let halfDoses = source.items.map { (($0.sets ?? 1) * (Int($0.reps ?? "") ?? 1)) / 2 }
        var remainder = Int(block.amount) - halfDoses.reduce(0,+)
        var scaled: [SegmentItem] = []
        for (i, item) in source.items.enumerated() {
            let variant = activity.flatMap { swap[key]?[$0] }
            let cardio = ["easy_row_or_bike", "rowing", "cardio_interval", "cycling", "easy_run"].contains(item.exercise)
            let id = (cardio ? variant : nil) ?? item.exercise
            guard let detail = exercises[id] else { continue }
            var output = SegmentItem(id: i, sets: item.sets, reps: item.reps, minutes: item.minutes, restS: item.restS,
                                     load: item.load, tempo: item.tempo,
                                     notes: activity.flatMap { item.notesByActivity?[$0] } ?? item.notes, detail: detail)
            switch block.unit {
            case "sets":
                guard i < keep else { continue }
                output.sets = liftCount / keep + (i < liftCount % keep ? 1 : 0)
                if reduced { output.notes = "Use an easy load and keep several reps in reserve." }
            case "contacts" where reduced:
                let reps = Int(item.reps ?? "") ?? 1
                let full = (item.sets ?? 1) * reps
                var allowed = halfDoses[i]
                if remainder > 0 && full % 2 == 1 { allowed += 1; remainder -= 1 }
                guard allowed > 0 else { continue }
                // A prime number of contacts must not become one long set.
                // Keep full sets and a shorter final set, both under the original per-set limit.
                let groups = allowed / reps, partial = allowed % reps
                if groups > 0 {
                    output.sets = groups
                    scaled.append(output)
                }
                if partial > 0 {
                    scaled.append(SegmentItem(id: source.items.count+i, sets: 1, reps: String(partial),
                                              restS: item.restS, notes: "Short final set. Rest fully before starting.", detail: detail))
                }
                continue
            case "min" where total > 0:
                guard left > 0.0001 else { continue }
                let part = item.minutes ?? 0
                let wanted = source.shrink == "drop" ? part : part * block.amount / total
                output.minutes = min(left, wanted)
                left -= min(left, wanted)
                if block.amount < total && source.shrink != "drop" {
                    output.reps = nil
                    output.notes = "Stay within the time shown. Move comfortably and change sides halfway where needed."
                }
            default: break
            }
            scaled.append(output)
        }
        let modified = (block.unit == "min" && abs(total - block.amount) > 0.01) ||
            (block.unit == "sets" && block.amount < 15) || (block.unit == "contacts" && reduced)
        return Segment(title: modified ? block.name.capitalized : source.title,
                       intent: modified ? "Adjusted for today's plan. Use the times and counts below." : source.intent,
                       items: scaled, sources: source.sources)
    }
}

/// Short, low-impact ways into the same five modalities. A stable chair and
/// a wall are sufficient. Each step has its own instructions and clock.
enum Everyday {
    struct Step {
        let name, cue: String
        let seconds: Double
        var demo: String?
        init(_ name: String, _ cue: String, _ seconds: Double, _ demo: String? = nil) {
            self.name = name; self.cue = cue; self.seconds = seconds; self.demo = demo
        }
    }
    struct Flow {
        let title, guidance: String
        let steps: [Step]
        init(_ title: String, _ guidance: String, _ steps: [Step]) {
            self.title = title; self.guidance = guidance; self.steps = steps
        }
        func scaled(to block: Block, library: [String: Exercise]) -> Segment {
            let duration = steps.map(\.seconds).reduce(0,+)
            let factor = block.unit == "min" ? block.amount * 60 / duration : 1
            let items = steps.enumerated().map { index, step in
                let exercise = Exercise(id: step.name, name: step.name, cues: [step.cue, guidance],
                                        animation: step.demo.flatMap { library[$0]?.animation })
                return SegmentItem(id: index, minutes: step.seconds * factor / 60, notes: step.cue, detail: exercise)
            }
            return Segment(title: title, intent: guidance, items: items)
        }
    }
    static let chair = "Choose a firm chair without wheels, braced against a wall. Move only as far as feels comfortable."
    static let stretch = "Warm up first. Keep breathing and stop at mild tension. Ease off if you feel pain."
    static let segments: [String: Flow] = [
        "warm_chair": Flow("Ease in", chair, [
            Step("Seated march", "Sit tall. Lift one foot a little, then the other. Start slowly.", 60, "seated_march"),
            Step("Shoulder rolls", "Roll your shoulders back in small circles, with your arms at your sides.", 60),
            Step("Heel and toe taps", "Alternate tapping heels and toes. Rest when you need to.", 60)
        ]),
        "rise": Flow("Power with control", chair, [
            Step("Chair rises", "Try up to five smooth rises. Stand a little faster than you sit down. Use your hands if needed. Rest in between.", 120, "test_chair")
        ]),
        "chair_strength": Flow("Build strength", "One comfortable set per movement. Rest for the time left in each step.", [
            Step("Wall press", "Face a wall, hands at shoulder height. Bend the elbows slowly and press back. Try four to eight.", 120, "wall_press"),
            Step("Supported calf raise", "Hold a fixed counter. Lift the heels together, then lower slowly. Try five to ten.", 120),
            Step("Seated knee extension", "Straighten one knee, keeping your thigh on the seat. Lower slowly. Try five on each side.", 120, "chair_knee")
        ]),
        "walking": Flow("An easy walk", "Choose a level route. You should be able to speak comfortably.", [
            Step("Find your pace", "Let your arms swing naturally. Slow down or take a break whenever you want.", 60)
        ]),
        "balance": Flow("Stay steady", "Practise beside a solid support and hold on. Skip this if you feel unsteady.", [
            Step("Weight shift", "Hold the counter. Let one foot take a little more weight, then change sides.", 60),
            Step("Side steps", "Facing the counter, take a small step sideways. Bring the other foot to meet it. Return.", 60)
        ]),
        "seated": Flow("Seated mobility", chair, [
            Step("Ankle movements", "Lift one foot slightly. Point and flex the foot slowly, then change sides.", 60),
            Step("Turn and return", "Arms folded loosely, turn your chest a little to one side. Return to centre. Alternate sides.", 60),
            Step("Open the chest", "Draw your shoulders back and down. Lift your chest slightly, pause and release.", 60),
            Step("Look around", "Keep your shoulders relaxed. Turn your head gently to one side, then the other.", 60),
            Step("Reach forward", "Reach forward with both hands, then draw your elbows back comfortably.", 60)
        ]),
        "lengthen": Flow("Gentle stretches", stretch, [
            Step("Calf stretch", "Hands on the wall, take a small step back. Keep the rear heel down for 15 seconds. Release and change sides.", 60, "calf_stretch_wall"),
            Step("Seated hamstring stretch", "Extend one leg, heel down. Tip forward at the hips until you feel a gentle stretch. Hold for 15 seconds and change sides.", 60, "test_reach"),
            Step("Chest opener", "Sit tall. Take both elbows back a little. Lift the breastbone gently, hold for 10 seconds, then relax. Repeat.", 60)
        ]),
        "upper": Flow("Unwind the shoulders", chair, [
            Step("Shoulder blades", "Sit tall. Draw your shoulders back and down, pause, then release slowly.", 60),
            Step("Side reach", "Sit upright and reach one arm to the side. Hold a comfortable stretch briefly, then change sides.", 60)
        ])
    ]
    static func clock(_ key: String, _ mode: String, _ minutes: Double) -> Block {
        let flow = segments[key]!
        return Block(name: flow.title, modality: mode, amount: minutes, unit: "min", detail: flow.guidance, segment: key)
    }
    static let warm = clock("warm_chair", "mobility", 3)
    static let finish = clock("lengthen", "stretch", 3)
    static let chairPlan = Plan(kind: "chair", title: "Strength at home", minutes: 16,
        blocks: [warm, Block(name: "Power", modality: "power", amount: 5, unit: "contacts",
                             detail: "Five controlled chair rises", segment: "rise"),
                 clock("chair_strength", "strength", 6), clock("balance", "mobility", 2), finish])
    static let walk = Plan(kind: "walk", title: "Walk & stretch", minutes: 26,
        blocks: [warm, clock("walking", "cardio_easy", 20), finish])
    static let mobility = Plan(kind: "unwind", title: "Seated mobility", minutes: 10,
        blocks: [warm, clock("seated", "mobility", 5), clock("upper", "stretch", 2)])
    static let rest = Plan(kind: "rest", title: "Rest day", minutes: 0, blocks: [])
    static let basics = [chairPlan, walk, mobility, rest]
    static let practice = Plan(kind: "stretch", title: "Five-minute reset", minutes: 5,
                               blocks: [clock("seated", "mobility", 2), finish])
    static let balance = Plan(kind: "steady", title: "Steadier steps", minutes: 5,
                              blocks: [warm, clock("balance", "mobility", 2)])
    static let shoulders = Plan(kind: "shoulders", title: "Shoulder break", minutes: 5,
                                blocks: [clock("seated", "mobility", 3), clock("upper", "stretch", 2)])
}
