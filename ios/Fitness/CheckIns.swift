import Foundation

/// Home observations. The ranges only catch entry errors. They are never used
/// as population norms, risk bands or estimates of life expectancy.
struct Check: Identifiable {
    enum Timing: Equatable { case count(Int), hold(Int), none }
    let id, name, focus, symbol, unit: String
    let range: ClosedRange<Double>
    let step: Double
    let timing: Timing
    let setup: String
    let steps: [String]
    let reason: String
    let source: String
    let practice: Plan
    var extra = false
    var gentle: Bool { id == "reach" }
    var demoID: String { "test_" + id }
    var limit: Int? {
        switch timing { case .count(let n), .hold(let n): return n; case .none: return nil }
    }
    var formatHint: String {
        if id == "reach" { return "Use − for a gap, 0 at the toes and + past them." }
        if step == 1 { return "Enter a whole number." }
        if step == 0.5 { return "Use half points, e.g. 7.5." }
        return "Use up to one decimal place."
    }
    func validate(_ n: Double) -> Bool {
        guard n.isFinite, range.contains(n) else { return false }
        let scaled = n / step
        return abs(scaled - scaled.rounded()) < 0.00001
    }
    func display(_ value: Double, signed: Bool = false) -> String {
        let prefix = (signed || id == "reach") && value > 0.00001 ? "+" : ""
        let v = abs(value) < 0.00001 ? 0 : value
        return "\(prefix)\(v.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
    }

    static let all: [Check] = [
        Check(id: "chair", name: "30-second chair stand", focus: "Leg strength", symbol: "chair", unit: "stands",
              range: 0...60, step: 1, timing: .count(30),
              setup: "Use a firm, straight chair without arms, about 43 cm high, braced against a wall. Have someone stand beside you to help and count.",
              steps: ["Sit halfway back with feet flat. Cross your arms with a hand on each shoulder.",
                      "On the signal, stand fully, sit back down and repeat with control for 30 seconds. If you need your arms, stop and record zero.",
                      "Count full stands. Count a final rise if you are more than halfway up at the signal. Use the same chair each time."],
              reason: "Getting up from a chair uses leg strength and endurance. This follows the CDC chair stand protocol. Track the count over time.",
              source: "https://www.cdc.gov/steadi/media/pdfs/steadi-assessment-30sec-508.pdf", practice: Everyday.balance),
        Check(id: "reach", name: "Seated reach", focus: "Hamstring flexibility", symbol: "ruler", unit: "cm",
              range: -70...50, step: 0.1, timing: .none,
              setup: "Warm up with a short walk. Use a sturdy chair against a wall and a ruler. Ask someone to read it if reaching would unbalance you.",
              steps: ["Sit near the front with one foot flat. Extend the other leg, heel down, toes up. Keep the knee straight without locking it.",
                      "Stack your hands with fingers level. Hinge forward from the hips until you feel mild tension. Hold briefly. Avoid bouncing or forcing a stretch.",
                      "Measure fingertips relative to the toes in centimetres. A gap of 4 cm is −4, touching is 0, and 2 cm beyond is +2.",
                      "Try both legs and log the lower number each time. Use the same chair and footwear."],
              reason: "This home variation of the chair sit-and-reach helps you notice changes in how far you can reach comfortably.",
              source: "https://pubmed.ncbi.nlm.nih.gov/9864752/", practice: Everyday.practice),
        Check(id: "one_leg_stand", name: "One-leg stand", focus: "Balance", symbol: "figure.stand", unit: "s",
              range: 0...60, step: 0.1, timing: .hold(60),
              setup: "Use a level, clear floor beside a fixed counter. Ask someone to time you and stand near you. Skip this if you may fall.",
              steps: ["Stand with eyes open on a fixed point. Keep the counter in reach and arms by your sides.",
                      "Place the front of one foot against the other calf. Start the clock when steady. Stop as soon as you move a foot, take support or reach 60 seconds.",
                      "Try both sides, up to three tries each. Compare the best time on each side and enter the shorter time."],
              reason: "This tracks steadiness. A study looked at a 10-second hold in a specific group. A home time cannot predict an individual lifespan.",
              source: "https://pubmed.ncbi.nlm.nih.gov/35728834/", practice: Everyday.balance),
        Check(id: "walk", name: "Two-minute walk", focus: "Easy endurance", symbol: "figure.walk", unit: "m",
              range: 0...400, step: 1, timing: .count(120),
              setup: "Mark a flat, obstacle-free route of known length. Choose a pace at which you can talk. Ask for help timing or counting lengths if needed.",
              steps: ["Walk for two minutes at your usual comfortable pace. Slow down or rest at any point. Keep the timer going.",
                      "Add the lengths and the distance covered on the last one. Enter metres walked, including any turns.",
                      "For comparison, use the same route, pace and usual walking aid next time."],
              reason: "A personal way to track comfortable walking on a familiar route. This is a home activity, without a clinical score.",
              source: "https://www.cdc.gov/physical-activity-basics/adding-adults/what-counts.html", practice: Everyday.balance),
        Check(id: "ankle", name: "Knee to wall", focus: "Ankle mobility", symbol: "shoeprints.fill", unit: "cm",
              range: 0...35, step: 0.1, timing: .none,
              setup: "Use a flat wall, a ruler on the floor and a steady support. Skip this if your knee or ankle hurts.",
              steps: ["Face the wall. Place the front foot a few centimetres away and hold on. Keeping your heel down, bend the front knee gently towards the wall in line with your toes.",
                      "Move back in small steps until you find the furthest comfortable position where the knee touches and the heel stays down.",
                      "Measure the big toe to the wall in centimetres. Repeat on the other side. Log the smaller distance each time."],
              reason: "This home variation of a weight-bearing lunge follows ankle movement. The result can vary with foot position.",
              source: "https://pubmed.ncbi.nlm.nih.gov/11676731/", practice: Everyday.practice),
        Check(id: "wall_sit", name: "Wall sit", focus: "Leg endurance", symbol: "figure.strengthtraining.functional", unit: "s",
              range: 0...180, step: 0.1, timing: .hold(180),
              setup: "Only if you already practise wall sits. Use a dry wall, firm shoes and a helper. Skip sustained holds if you have been told to avoid them.",
              steps: ["Place your back against the wall, feet forward and knees lined up over your feet.",
                      "Slide to a comfortable depth. Note that depth and use it next time. Keep breathing normally.",
                      "Time your hold, stopping before strain, if your position changes or at three minutes. Rise with support."],
              reason: "Compare leg endurance at the same depth. A hold time does not measure blood pressure.",
              source: "https://www.nhs.uk/live-well/exercise/strength-exercises/", practice: Everyday.balance, extra: true),
        Check(id: "dead_hang", name: "Supported hang", focus: "Grip endurance", symbol: "hand.raised", unit: "s",
              range: 0...90, step: 0.1, timing: .hold(90),
              setup: "For experienced users with healthy shoulders and a secure, reachable bar. Keep your feet on the ground and ask a partner to time you.",
              steps: ["Wrap both thumbs around the bar. Let your feet support part of your weight and keep the shoulders engaged.",
                      "Time a comfortable hold. Stop before your grip weakens, at discomfort, or at 90 seconds.",
                      "Use the same bar, grip and foot support on each occasion."],
              reason: "This is a grip endurance marker. It cannot replace a calibrated handgrip measurement.",
              source: "https://pubmed.ncbi.nlm.nih.gov/25982160/", practice: Everyday.shoulders, extra: true),
        Check(id: "sit_rise", name: "Floor sit and rise", focus: "Coordination", symbol: "figure.cooldown", unit: "points",
              range: 0...10, step: 0.5, timing: .none,
              setup: "Only if you already get to and from the floor comfortably. Have a helper and a sturdy support nearby. Use support whenever you need it.",
              steps: ["Lower yourself to a seated position on the floor. Pause, then return to standing.",
                      "Score the descent and rise separately. Start each at 5. Take off 1 per supporting hand, forearm or knee and 0.5 for a loss of balance. Stop at zero for each half.",
                      "Add the two scores. If you cannot complete the movement safely, skip it."],
              reason: "An observation of coordination and strength together. Any support you need is worth using, whatever the score.",
              source: "https://pubmed.ncbi.nlm.nih.gov/23242910/", practice: Everyday.practice, extra: true),
        Check(id: "push_ups", name: "Push-ups", focus: "Upper-body strength", symbol: "figure.core.training", unit: "reps",
              range: 0...80, step: 1, timing: .none,
              setup: "Use a firm, non-slip surface. Choose a wall or the floor to match your experience. Use the same version each time.",
              steps: ["Start with hands at shoulder width and body in a straight line. Bend your elbows with control and press back up.",
                      "Breathe throughout. Count full repetitions with a consistent depth and pace. Stop before form changes, or at 80."],
              reason: "Compare the same movement over time. Wall and floor versions have different loads.",
              source: "https://www.nhs.uk/live-well/exercise/strength-exercises/", practice: Everyday.shoulders, extra: true),
        Check(id: "broad_jump", name: "Standing broad jump", focus: "Power", symbol: "figure.jumprope", unit: "cm",
              range: 0...400, step: 1, timing: .none,
              setup: "For experienced jumpers only. Warm up first. Use a clear, non-slip landing area and a spotter. Skip with pain, soreness, fatigue or balance concerns.",
              steps: ["Stand behind a marked line with feet apart. Make a controlled two-foot jump and land softly on both feet.",
                      "Only measure stable landings. Measure from the line to the nearer heel. Rest fully between attempts.",
                      "Record the longest comfortable jump in up to three attempts. Stop if your landing changes."],
              reason: "A personal marker of leg power and landing technique. Compare on the same surface with the same footwear.",
              source: "https://www.cdc.gov/physical-activity-basics/adding-adults/what-counts.html", practice: Everyday.balance, extra: true)
    ]
    static func find(_ id: String) -> Check? { all.first { $0.id == id } }
}

struct Reading: Codable, Identifiable, Equatable {
    let test: String
    let day: Day
    let value: Double
    var id: String { "\(test)-\(day.index)" }
}

struct Rotation: Codable {
    var anchor = Day.today
    var interval = 28
    var enabled = Set(Check.all.filter { !$0.extra }.map(\.id))
    var deferred: [String: Day] = [:]
    var history: [Reading] = []
    var remind = false
    var hour = 9

    func readings(_ check: Check) -> [Reading] {
        history.filter { $0.test == check.id }.sorted { $0.day < $1.day }
    }

    func due(_ check: Check) -> Day {
        // Spread the first round out. Skipping one can never stall the rest.
        let slot = check.extra ? 0 : Check.all.firstIndex(where: { $0.id == check.id }) ?? 0
        let first = anchor.adding(slot * max(1, interval / 6))
        let retest = readings(check).last.map { $0.day.adding(interval) } ?? first
        return max(deferred[check.id] ?? retest, retest)
    }

    func queue() -> [Check] {
        Check.all.filter { enabled.contains($0.id) }.sorted { due($0) < due($1) }
    }

    func suggestion(_ day: Day, easyOnly: Bool) -> Check? {
        guard !history.contains(where: { $0.day == day }) else { return nil }
        return queue().first { due($0) <= day && (!easyOnly || $0.gentle) }
    }

    @discardableResult
    mutating func record(_ check: Check, _ value: Double, day: Day) -> Bool {
        guard check.validate(value) else { return false }
        let result = Reading(test: check.id, day: day, value: value)
        history.removeAll { $0.id == result.id }
        history.append(result)
        deferred[check.id] = nil
        return true
    }

    /// Keep notifications generic and separate on the calendar. No reading
    /// or test name appears on a locked screen.
    func reminderDays(from day: Day) -> [Day] {
        var next = day.adding(1)
        return queue().map { test in
            let slot = max(due(test), next)
            next = slot.adding(1)
            return slot
        }
    }
}
