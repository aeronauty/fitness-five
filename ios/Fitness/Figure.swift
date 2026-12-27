import Foundation

// The animation format and its kinematics: a line-for-line port of backend/fitness/content.py `points`,
// `pose_at`, `props_at` and `held`. Foundation only, so backend/tests/test_content.py can compile this file
// with swiftc and prove the two agree on every exercise.

struct Animation: Decodable {
    let props: [Prop]?
    let keyframes: [Keyframe]
    let camera: Camera?
}

/// The view an exercise opens on: `az` degrees round from the side view (from the body's right) towards
/// the front, `el` degrees above the horizontal.
struct Camera: Decodable {
    let az, el: Double?
}

struct Keyframe: Decodable {
    let t: Double
    let via: Bool?
    let label: String?
    let pose: Pose
    let props: [Prop]?
}

struct Prop: Decodable {
    let kind: String
    let at: String?
    let x, y, z, w, h, d: Double?
}

/// Joint angles and placement. Keys are normalised (no underscores, lower case), so "hip_abd_l" and the
/// decoder's snake-case conversion "hipAbdL" are the same key.
struct Pose: Decodable {
    var values: [String: Double] = [:]
    var pin: String?

    init(values: [String: Double] = [:], pin: String? = nil) { self.values = values; self.pin = pin }

    struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        for k in c.allKeys {
            let name = k.stringValue.replacingOccurrences(of: "_", with: "").lowercased()
            if name == "pin" { pin = try c.decode(String.self, forKey: k) }
            else if let v = try? c.decode(Double.self, forKey: k) { values[name] = v }
        }
    }

    subscript(_ k: String) -> Double { values[k] ?? 0 }
}

typealias V3 = SIMD3<Double>

enum Figure {
    static let trunk = 0.30, neck = 0.05, headR = 0.065, upperArm = 0.186, forearm = 0.19
    static let thigh = 0.245, shin = 0.246, heelDrop = 0.045, heelBack = 0.03, foot = 0.15
    static let hipW = 0.05, shoulderW = 0.13

    typealias M = [[Double]]

    static func rot(_ axis: Character, _ deg: Double) -> M {
        let r = deg * (Double.pi / 180), c = cos(r), s = sin(r)
        switch axis {
        case "x": return [[1, 0, 0], [0, c, -s], [0, s, c]]
        case "y": return [[c, 0, s], [0, 1, 0], [-s, 0, c]]
        default: return [[c, -s, 0], [s, c, 0], [0, 0, 1]]
        }
    }

    static func mul(_ a: M, _ b: M) -> M {
        (0..<3).map { (i: Int) -> [Double] in
            (0..<3).map { (j: Int) -> Double in
                let x: Double = a[i][0] * b[0][j] + a[i][1] * b[1][j]
                return x + a[i][2] * b[2][j]
            }
        }
    }

    static func chain(_ m: M, _ turns: (Character, Double)...) -> M {
        turns.reduce(m) { mul($0, rot($1.0, $1.1)) }
    }

    static func at(_ p: V3, _ m: M, _ v: V3) -> V3 {
        V3(p.x + m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
           p.y + m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
           p.z + m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z)
    }

    /// Every joint in the body's own frame, the pelvis at the origin, before placement.
    static func skeleton(_ pose: Pose) -> [String: V3] {
        let pelvis = chain(rot("y", -pose["yaw"]), ("z", -pose["trunk"]), ("x", pose["roll"]))
        let chest = chain(pelvis, ("x", pose["trunkside"]), ("y", -pose["trunktwist"]))
        let o = V3(0, 0, 0)
        var p: [String: V3] = ["hip": o, "shoulder": at(o, chest, V3(0, trunk, 0))]
        p["head"] = at(p["shoulder"]!, chain(chest, ("z", -pose["head"])), V3(0, neck + headR, 0))
        for (s, side) in [("l", -1.0), ("r", 1.0)] {
            let thighM = chain(pelvis, ("z", pose["hip\(s)"]), ("x", -side * pose["hipabd\(s)"]), ("y", -side * pose["hiprot\(s)"]))
            let shinM = chain(thighM, ("z", -pose["knee\(s)"]))
            let footM = chain(shinM, ("z", pose["ankle\(s)"]))
            p["hip_\(s)"] = at(o, pelvis, V3(0, 0, side * hipW))
            p["knee_\(s)"] = at(p["hip_\(s)"]!, thighM, V3(0, -thigh, 0))
            p["ankle_\(s)"] = at(p["knee_\(s)"]!, shinM, V3(0, -shin, 0))
            p["heel_\(s)"] = at(p["ankle_\(s)"]!, footM, V3(-heelBack, -heelDrop, 0))
            p["toe_\(s)"] = at(p["heel_\(s)"]!, footM, V3(foot, 0, 0))
            let upper = chain(chest, ("z", pose["shoulder\(s)"]), ("x", -side * pose["shoulderabd\(s)"]),
                              ("y", -side * pose["shoulderrot\(s)"]))
            p["shoulder_\(s)"] = at(p["shoulder"]!, chest, V3(0, 0, side * shoulderW))
            p["elbow_\(s)"] = at(p["shoulder_\(s)"]!, upper, V3(0, -upperArm, 0))
            p["hand_\(s)"] = at(p["elbow_\(s)"]!, chain(upper, ("z", pose["elbow\(s)"])), V3(0, -forearm, 0))
        }
        p["hands"] = (p["hand_l"]! + p["hand_r"]!) / 2
        p["feet"] = (p["ankle_l"]! + p["ankle_r"]!) / 2
        return p
    }

    static let restZ: [String: Double] = skeleton(Pose()).mapValues(\.z).merging(["foot_l": -hipW, "foot_r": hipW]) { a, _ in a }

    static func anchorOf(_ sk: [String: V3], _ pin: String) -> V3 {
        sk[["foot_r": "ankle_r", "foot_l": "ankle_l"][pin] ?? pin] ?? sk["ankle_r"]!
    }

    /// The same placed pose with its x and z given for another pin, so a move can change pins smoothly.
    static func repin(_ pose: Pose, _ pin: String) -> Pose {
        let old = pose.pin ?? "foot_r"
        if old == pin { return pose }
        let sk = skeleton(pose), a = anchorOf(sk, pin), b = anchorOf(sk, old)
        var out = pose
        out.pin = pin
        out.values["x"] = pose["x"] + a.x - b.x
        out.values["z"] = pose["z"] + (restZ[old] ?? hipW) - b.z - (restZ[pin] ?? hipW) + a.z
        return out
    }

    static func points(_ pose: Pose) -> [String: V3] {
        var p = skeleton(pose)
        let pin = pose.pin ?? "foot_r"
        let anchor = anchorOf(p, pin)
        let hands = p.removeValue(forKey: "hands")!
        p.removeValue(forKey: "feet")
        var dy: Double
        if let hy = pose.values["hipy"] {
            dy = hy
        } else if let hy = pose.values["handsy"] {
            dy = hy - hands.y
        } else {
            dy = -p.map { $0.key == "head" ? $0.value.y - headR : $0.value.y }.min()!
        }
        let d = V3(pose["x"] - anchor.x, dy + pose["air"], pose["z"] + (restZ[pin] ?? hipW) - anchor.z)
        return p.mapValues { $0 + d }
    }

    /// Where a held prop sits: between the hands, in one hand, or across the upper back. Nil for a static prop.
    static func held(_ prop: Prop, _ p: [String: V3]) -> V3? {
        switch prop.at {
        case "hand_l", "hand_r": return p[prop.at!]
        case "hands": return (p["hand_l"]! + p["hand_r"]!) / 2
        case "back": return V3(p["shoulder"]!.x - 0.03, p["shoulder"]!.y - 0.02, p["shoulder"]!.z)
        default: return nil
        }
    }

    /// Eased from stop to stop; a keyframe with `via` is passed through without stopping (see `pose_at`).
    static func pose(_ anim: Animation, at time: Double) -> (Pose, [Prop]) {
        let frames = anim.keyframes
        let end = frames.last!.t
        let time = end > 0 ? time.truncatingRemainder(dividingBy: end) : 0
        let stops = frames.indices.filter { !(frames[$0].via ?? false) || $0 == 0 || $0 == frames.count - 1 }
        let s0 = stops.last { frames[$0].t <= time } ?? 0
        let s1 = stops.first { $0 > s0 } ?? s0
        let t0 = frames[s0].t, t1 = frames[s1].t
        var te = t0
        if t1 > t0 {
            let u = (time - t0) / (t1 - t0)
            te = t0 + u * u * (3 - 2 * u) * (t1 - t0)
        }
        let i = (s0...s1).last { frames[$0].t <= te } ?? s0
        let a = frames[i], b = frames[min(i + 1, s1)]
        let u = b.t > a.t ? (te - a.t) / (b.t - a.t) : 0
        let pb = repin(b.pose, a.pose.pin ?? "foot_r")  // the next keyframe, placed by this one's pin
        var out = Pose(values: [:], pin: a.pose.pin)
        for k in Set(a.pose.values.keys).union(pb.values.keys) {
            let va = a.pose.values[k], vb = pb.values[k]
            // A height pin missing on one side holds the other's value; joints, x, z and air missing are 0.
            let joint = !["hipy", "handsy"].contains(k)
            let x = va ?? (joint ? 0 : vb!), y = vb ?? (joint ? 0 : va!)
            out.values[k] = x + (y - x) * u
        }
        let shown = frames.last { $0.t <= time } ?? frames[0]
        return (out, shown.props ?? anim.props ?? [])
    }
}
