import Foundation

/// A static, dependency-free version of the starter programme. Both players
/// use the same clock, exercise order, instructions and joint positions.
@main
struct WebExport {
    static func main() throws {
        let options = CommandLine.arguments
        let checking = options.contains("--check")
        let data = try Data(contentsOf: URL(fileURLWithPath: "ios/Fitness/Training.json"))
        let library = try Library.decode(data)
        let plans = [Everyday.chairPlan, Everyday.walk, Everyday.mobility, Everyday.practice, Everyday.balance, Everyday.shoulders]
        let checks = Check.all.filter { !$0.extra }
        var animations = Set<String>()
        func video(_ name: String?) -> String {
            guard let name, library.exercises[name]?.animation != nil else { return "" }
            animations.insert(name)
            return name
        }
        let workouts: [[String: Any]] = plans.map { plan in
            let workout = library.workout(plan, activity: nil, maximum: nil)
            let steps: [[String: Any]] = workout.movements.map { m in
                let block = plan.blocks[m.block]
                let step = Everyday.segments[block.segment!]!.steps[m.detail!.id]
                return ["name": step.name, "cue": step.cue, "safety": block.detail,
                        "block": workout.guide[m.block]!.title!, "demo": video(step.demo),
                        "mode": block.modality, "seconds": Int((m.to - m.from).rounded())]
            }
            return ["id": plan.kind, "name": plan.title, "minutes": Int(plan.minutes), "steps": steps]
        }
        let tests: [[String: Any]] = checks.map { c in
            let hold: Bool = { if case .hold = c.timing { return true }; return false }()
            return ["id": c.id, "name": c.name, "focus": c.focus, "unit": c.unit,
                    "lower": c.range.lowerBound, "upper": c.range.upperBound, "step": c.step,
                    "limit": c.limit ?? 0, "hold": hold, "hint": c.formatHint, "setup": c.setup,
                    "steps": c.steps, "reason": c.reason, "source": c.source, "demo": video(c.demoID),
                    "practice": c.practice.kind]
        }
        try write("web/content.json", ["plans": workouts, "tests": tests], pretty: true, check: checking)

        var clips: [String: Any] = [:]
        let joints = Figure.points(Pose()).keys.sorted()
        for id in animations.sorted() {
            let anim = library.exercises[id]!.animation!
            let duration = anim.keyframes.last!.t
            let count = Int(ceil(duration * 12))
            let frames: [[Int]] = (0...count).map { i in
                let pose = Figure.pose(anim, at: duration * Double(i)/Double(count)).0
                let points = Figure.points(pose)
                return joints.flatMap { name -> [Int] in
                    let v = points[name]!
                    return [v.x, v.y, v.z].map { Int(($0 * 10000).rounded()) }
                }
            }
            let props: [[Double]] = (anim.props ?? []).map { box in
                [box.x ?? 0, box.y ?? 0, box.z ?? 0, box.w ?? 0.4, box.h ?? 0.3, box.d ?? (box.kind == "wall" ? 1.2 : 0.17)]
            }
            clips[id] = ["frames": frames, "duration": duration, "props": props,
                         "az": anim.camera?.az ?? 30, "el": anim.camera?.el ?? 15] as [String: Any]
        }
        try write("web/motion.json", ["joints": joints, "clips": clips], pretty: false, check: checking)
        print("\(workouts.count) guided sessions, \(tests.count) checks, \(clips.count) demonstrations")
    }

    static func write(_ name: String, _ body: [String: Any], pretty: Bool, check: Bool) throws {
        let url = URL(fileURLWithPath: name)
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        let bytes = try JSONSerialization.data(withJSONObject: body, options: options) + Data([10])
        if check {
            let old = try Data(contentsOf: url)
            guard old == bytes else {
                FileHandle.standardError.write(Data("Stale \(name). Run scripts/pack-web.sh\n".utf8))
                exit(1)
            }
        } else { try bytes.write(to: url, options: .atomic) }
    }
}
