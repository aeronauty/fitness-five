import HealthKit
import WatchConnectivity

/// The watch's workout: a workout session so the heart is read every few seconds, the current leg of a
/// garage-and-jog loop, and the link to the phone. The session is mirrored to the phone, and each reading
/// goes across it as it's taken; a tap here switches the leg on the phone, and the phone's taps come back
/// the same way. Either side's End stops the session, and the watch alone saves it to Health.
/// Without a mirrored session (the phone app missing or out of reach at the start) WatchConnectivity carries them.
@MainActor
final class WatchWorkout: NSObject, ObservableObject {
    static let shared = WatchWorkout()
    let store = HKHealthStore()
    @Published var running = false
    @Published var title = "Workout"
    @Published var loops = true
    @Published var starting = false
    @Published var issue: String?
    @Published var bpm: Double?
    @Published var leg = "garage"
    @Published var legStart = Date.now
    @Published var jogs = 0
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var mirrored = false

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Starts a workout of the phone's activity, or cross-training when started here.
    func start(_ c: HKWorkoutConfiguration = WatchWorkout.crossTraining) async {
        guard session == nil, !starting else { return }
        starting = true
        defer { starting = false }
        issue = nil
        let s: HKWorkoutSession
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [HKQuantityType(.heartRate)])
            guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
                issue = "Allow workout access in Apple Health to record on this Watch."
                return
            }
            s = try HKWorkoutSession(healthStore: store, configuration: c)
        } catch {
            issue = "Couldn’t start a Watch workout. Try again."
            return
        }
        bpm = nil
        loops = c.activityType == .crossTraining
        switch c.activityType {
        case .walking: title = "Walk"
        case .cycling: title = "Ride"
        case .running: title = "Run"
        case .rowing: title = "Row"
        case .flexibility: title = "Mobility"
        case .functionalStrengthTraining: title = "Strength"
        default: title = "Home"
        }
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: c)
        b.delegate = self
        s.delegate = self
        session = s
        builder = b
        leg = "garage"
        legStart = .now
        jogs = 0
        running = true
        s.startActivity(with: .now)
        do { try await b.beginCollection(at: .now) }
        catch {
            issue = "Couldn’t record this workout. Check Apple Health access."
            end()
            return
        }
        guard session === s else { return }
        // Launches the phone app in the background if need be; fails without it, and WatchConnectivity carries on.
        mirrored = (try? await s.startMirroringToCompanionDevice()) != nil
    }

    nonisolated static var crossTraining: HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .crossTraining
        c.locationType = .outdoor
        return c
    }

    /// Switches to `kind`, or to the other leg; `tell` is false when the phone sent it.
    func switchLeg(to kind: String? = nil, at: Date = .now, tell: Bool = true) {
        let next = kind ?? (leg == "jog" ? "garage" : "jog")
        guard next != leg else { return }
        loops = true
        leg = next
        legStart = at
        if next == "jog" { jogs += 1 }
        if tell { send(["leg": next, "at": at.timeIntervalSince1970]) }
    }

    /// Stops the session; `finish` then saves it to Health. The phone's End arrives as the same stop.
    func end() { session?.stopActivity(with: .now) }

    private func finish(_ s: HKWorkoutSession, at: Date) async {
        guard s === session, let builder else { return }
        if !mirrored { send(["end": true]) }  // a mirrored phone sees the stop itself
        session = nil
        self.builder = nil
        mirrored = false
        running = false
        do {
            try await builder.endCollection(at: at)
            _ = try await builder.finishWorkout()
        } catch { issue = "Saving to Apple Health failed. Check your workout history." }
        s.end()
    }

    private func send(_ message: [String: Any]) {
        if mirrored, let session, let data = try? JSONSerialization.data(withJSONObject: message) {
            Task { try? await session.sendToRemoteWorkoutSession(data: data) }
            return
        }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        s.sendMessage(message, replyHandler: nil)
    }

    /// A message from the phone, by either route.
    nonisolated private func receive(_ message: [String: Any]) {
        let at = (message["at"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .now
        let kind = message["leg"] as? String, end = message["end"] as? Bool ?? false
        Task { @MainActor in
            if let kind { self.switchLeg(to: kind, at: at, tell: false) }
            if end { self.end() }
        }
    }
}

extension WatchWorkout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .stopped || toState == .ended else { return }
        Task { @MainActor in await self.finish(workoutSession, at: date) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            self.issue = "The Watch workout ended unexpectedly."
            await self.finish(workoutSession, at: .now)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        for d in data {
            if let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { receive(m) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in self.mirrored = false }
    }
}

extension WatchWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard types.contains(type), let stats = workoutBuilder.statistics(for: type),
              let q = stats.mostRecentQuantity() else { return }
        let v = q.doubleValue(for: .count().unitDivided(by: .minute()))
        let at = stats.mostRecentQuantityDateInterval()?.end ?? .now
        Task { @MainActor in
            self.bpm = v
            self.send(["bpm": v, "at": at.timeIntervalSince1970])
        }
    }
}

extension WatchWorkout: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
}
