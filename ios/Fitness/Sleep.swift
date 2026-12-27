import Foundation

struct SleepSample {
    let start, end: Date
    let source: String
    var zone: TimeZone = .current  // where it was recorded
}

/// Hours asleep per night, credited to the day of the night's final wake, in the time zone it was recorded in.
///
/// Samples from one source less than 2 h apart are one night, so a night isn't split at midnight.
/// Overlapping samples (sleep stages plus "asleep", common with third-party trackers) are unioned, not added.
/// Phone and watch both record sleep, so each source is counted on its own and the larger total kept.
func nightlyHours(_ samples: [SleepSample]) -> [String: Double] {
    var best: [String: Double] = [:]
    for group in Dictionary(grouping: samples, by: \.source).values {
        var perDay: [String: Double] = [:]
        var end: Date?
        var zone = TimeZone.current
        var asleep = 0.0
        for s in group.sorted(by: { $0.start < $1.start }) {
            if let e = end, s.start.timeIntervalSince(e) > 2 * 3600 {
                perDay[dayString(e, in: zone), default: 0] += asleep / 3600
                asleep = 0
                end = nil
            }
            let from = max(s.start, end ?? s.start)
            if s.end > from { asleep += s.end.timeIntervalSince(from) }
            end = max(end ?? s.end, s.end)
            zone = s.zone
        }
        if let e = end { perDay[dayString(e, in: zone), default: 0] += asleep / 3600 }
        for (day, hours) in perDay { best[day] = max(best[day] ?? 0, hours) }
    }
    return best
}
