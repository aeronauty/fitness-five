import Foundation

// Compiled with ../Fitness/Figure.swift by backend/tests/test_content.py: reads [{animation, times}] on stdin,
// decoded as the app decodes it, and prints each time's points and held-prop centres for comparison with Python.
struct Case: Decodable { let animation: Animation; let times: [Double] }

let d = JSONDecoder()
d.keyDecodingStrategy = .convertFromSnakeCase
let cases = try d.decode([Case].self, from: FileHandle.standardInput.readDataToEndOfFile())
let out: [[[String: [Double]]]] = cases.map { c in
    c.times.map { t in
        let (pose, props) = Figure.pose(c.animation, at: t)
        var p = Figure.points(pose).mapValues { [$0.x, $0.y, $0.z] }
        for (i, prop) in props.enumerated() { if let h = Figure.held(prop, Figure.points(pose)) { p["prop\(i)"] = [h.x, h.y, h.z] } }
        return p
    }
}
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: out))
