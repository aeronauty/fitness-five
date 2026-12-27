import Foundation

/// A loop session: lifting or jumps in the garage, then an easy jog round the block, repeated as long as you like.
/// Each tap of the switch closes one leg and opens the next.
struct LegMark {
    let kind: String  // "garage" or "jog"
    let start: Date
    var end: Date?
}

/// One finished leg in the local journal, with optional heart-rate readings.
struct Leg: Codable, Hashable {
    let kind: String
    let seconds: Double
    var avgHr: Double?
    var maxHr: Double?
}

/// Closes the open leg at `end`, drops legs under 5 s (mis-taps, not work) and joins the legs either side of one,
/// so a tap straight back doesn't split a jog into two laps.
func closeLegs(_ marks: [LegMark], at end: Date) -> [LegMark] {
    var out: [LegMark] = []
    for (i, m) in marks.enumerated() {
        var m = m
        m.end = m.end ?? (i + 1 < marks.count ? marks[i + 1].start : end)
        guard m.end!.timeIntervalSince(m.start) >= 5 else { continue }
        if out.last?.kind == m.kind { out[out.count - 1].end = m.end } else { out.append(m) }
    }
    return out
}

/// What a loop adds to the log: easy minutes from the jogs, and distance as laps times the lap.
func loopTotals(_ legs: [Leg], lapKm: Double) -> (easyMin: Double, runKm: Double, laps: Int) {
    let jogs = legs.filter { $0.kind == "jog" }
    return (jogs.map(\.seconds).reduce(0, +) / 60, Double(jogs.count) * lapKm, jogs.count)
}

/// One line for the Done section: "3 loops, jogs at 134 bpm".
func loopLine(_ legs: [Leg]) -> String? {
    let jogs = legs.filter { $0.kind == "jog" }
    guard !jogs.isEmpty else { return nil }
    let hr = jogs.compactMap(\.avgHr)
    let line = "\(jogs.count) loop\(jogs.count == 1 ? "" : "s")"
    return hr.isEmpty ? line : line + ", jogs at \(Int(hr.reduce(0, +) / Double(hr.count))) bpm"
}

/// Each closed leg's mean and peak heart rate from samples (time, bpm), as the watch sends them live.
/// A leg with no samples gets nil, for Health to fill in.
func legStats(_ legs: [LegMark], samples: [(at: Date, bpm: Double)]) -> [Leg] {
    legs.map { m in
        let v = samples.filter { $0.at >= m.start && $0.at < m.end! }.map(\.bpm)
        return Leg(kind: m.kind, seconds: m.end!.timeIntervalSince(m.start),
                   avgHr: v.isEmpty ? nil : v.reduce(0, +) / Double(v.count), maxHr: v.max())
    }
}
