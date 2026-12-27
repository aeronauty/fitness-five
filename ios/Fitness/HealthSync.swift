import HealthKit

/// Optional HealthKit snapshots stay on this device. Replace the whole
/// window on each sync, including deleted samples and revoked access.
enum HealthSync {
    static let store = HKHealthStore()

    static func snapshot() async throws -> ([RecoveryDay], [Measure]) {
        guard HKHealthStore.isHealthDataAvailable() else { return ([], []) }
        let rhr = HKQuantityType(.restingHeartRate), hrv = HKQuantityType(.heartRateVariabilitySDNN)
        let sleep = HKCategoryType(.sleepAnalysis)
        try await store.requestAuthorization(toShare: [], read: Set([rhr, hrv, sleep, HKQuantityType(.heartRate)] + measures.map(\.type)))

        let end = Date.now
        let start = Calendar.current.date(byAdding: .day, value: -56, to: Calendar.current.startOfDay(for: end))!
        let hr = try await dailyAverage(rhr, .count().unitDivided(by: .minute()), start, end)
        let hv = try await dailyAverage(hrv, .secondUnit(with: .milli), start, end)
        let sl = try await sleepHours(sleep, start, end)
        let days = Set(hr.keys).union(hv.keys).union(sl.keys).sorted()
        let readings = days.map { RecoveryDay(day: $0, restingHr: hr[$0], hrvMs: hv[$0], sleepH: sl[$0]) }
        return (readings, try await syncMeasures(end))
    }

    /// Each loop leg with its mean and peak heart rate: from the watch's live samples where it sent some,
    /// otherwise from Health.
    /// shortcut: a leg the watch missed is read from Health when the session is logged, so samples the watch
    /// hasn't synced yet are missed there.
    static func legs(_ marks: [LegMark], live: [(at: Date, bpm: Double)] = []) async -> [Leg] {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let closed = closeLegs(marks, at: .now)
        var out = legStats(closed, samples: live)
        for (i, m) in closed.enumerated() where out[i].avgHr == nil {
            let query = HKStatisticsQueryDescriptor(
                predicate: .quantitySample(type: HKQuantityType(.heartRate),
                                           predicate: HKQuery.predicateForSamples(withStart: m.start, end: m.end)),
                options: [.discreteAverage, .discreteMax])
            let stats = try? await query.result(for: store)
            out[i].avgHr = stats?.averageQuantity()?.doubleValue(for: bpm)
            out[i].maxHr = stats?.maximumQuantity()?.doubleValue(for: bpm)
        }
        return out
    }

    /// Daily mean, sample type and display unit.
    private static let measures: [(metric: String, type: HKQuantityType, unit: HKUnit)] = [
        ("bp_systolic", HKQuantityType(.bloodPressureSystolic), .millimeterOfMercury()),
        ("bp_diastolic", HKQuantityType(.bloodPressureDiastolic), .millimeterOfMercury()),
        ("vo2max", HKQuantityType(.vo2Max), HKUnit(from: "ml/kg*min")),
        ("body_mass", HKQuantityType(.bodyMass), .gramUnit(with: .kilo)),
    ]

    /// A year each time, as daily means: readings are sparse and the patterns need months of them.
    private static func syncMeasures(_ end: Date) async throws -> [Measure] {
        let start = Calendar.current.date(byAdding: .day, value: -365, to: end)!
        var rows: [Measure] = []
        for m in measures {
            rows += try await dailyAverage(m.type, m.unit, start, end).map { Measure(day: $0.key, metric: m.metric, value: $0.value) }
        }
        return rows
    }

    /// Where a sample was recorded: Health stores the zone in metadata for most Apple sources.
    private static func zone(_ s: HKSample) -> TimeZone {
        (s.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// Mean of each day's samples, keyed by the day in the time zone the sample was recorded in.
    private static func dailyAverage(_ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date) async throws -> [String: Double] {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [])
        let byDay = Dictionary(grouping: try await query.result(for: store)) { dayString($0.startDate, in: zone($0)) }
        return byDay.mapValues { s in s.map { $0.quantity.doubleValue(for: unit) }.reduce(0, +) / Double(s.count) }
    }

    private static func sleepHours(_ type: HKCategoryType, _ start: Date, _ end: Date) async throws -> [String: Double] {
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [])
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let samples = try await query.result(for: store).filter { asleep.contains($0.value) }
            .map { SleepSample(start: $0.startDate, end: $0.endDate, source: $0.sourceRevision.source.bundleIdentifier,
                               zone: zone($0)) }
        return nightlyHours(samples)
    }
}
