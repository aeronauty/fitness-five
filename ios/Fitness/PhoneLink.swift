import HealthKit
import WatchConnectivity

/// The phone's end of the watch link. The phone starts the watch's workout, which the watch mirrors back
/// here; legs tapped on either side are passed across it, and the watch sends each heart-rate reading as it
/// takes it. Either side's End stops the watch's session, which saves it to Health. Without a mirrored
/// session the same messages go by WatchConnectivity.
@MainActor
final class PhoneLink: NSObject, ObservableObject {
    static let shared = PhoneLink()
    private var enabled = false
    private var pending: UUID?
    @Published var issue: String?
    /// The leg the watch last switched to.
    @Published var remoteLeg: LegMark?
    /// The watch's newest reading.
    @Published var hr: (at: Date, bpm: Double)?
    /// Every reading this session, for each leg's heart rate.
    private(set) var samples: [(at: Date, bpm: Double)] = []
    /// When the watch's workout was ended on the watch, so the phone's session ends with it.
    @Published var watchEnded: Date?
    /// The watch's workout, mirrored here while it runs.
    private var mirrored: HKWorkoutSession?

    /// Install the mirroring handler only on installations that opted in.
    func enable(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        guard on else {
            pending = nil
            HealthSync.store.workoutSessionMirroringStartHandler = nil
            mirrored?.delegate = nil
            mirrored = nil
            samples.removeAll()
            hr = nil
            remoteLeg = nil
            issue = nil
            return
        }
        HealthSync.store.workoutSessionMirroringStartHandler = { @Sendable s in  // called off the main thread
            Task { @MainActor in
                guard self.enabled else { return }
                s.delegate = self
                self.mirrored = s
            }
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Failure to start a Watch never blocks the phone timer.
    func startWatch(_ today: Workout) {
        guard enabled else { return }
        samples = []
        hr = nil
        issue = nil
        let c = workoutConfiguration(today)
        let id = UUID()
        pending = id
        Task {
            do {
                guard WCSession.isSupported(), WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else {
                    throw CocoaError(.featureUnsupported)
                }
                try await HealthSync.store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
                guard self.pending == id, self.enabled else { return }
                guard HealthSync.store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
                    self.issue = "Allow workout access in Apple Health to start the Watch. The phone timer continues."
                    return
                }
                try await HealthSync.store.startWatchApp(toHandle: c)
            } catch {
                if self.pending == id { self.issue = "Couldn’t start the Watch. The phone timer continues." }
            }
        }
    }

    func send(leg kind: String, at: Date = .now) { send(["leg": kind, "at": at.timeIntervalSince1970]) }

    /// Stops the watch's workout, which saves it to Health.
    func endWatch() {
        pending = nil
        guard let s = mirrored else { return send(["end": true]) }
        mirrored = nil  // so the stop coming back isn't taken for an End on the watch
        s.stopActivity(with: .now)
    }

    private func send(_ message: [String: Any]) {
        if let m = mirrored, let data = try? JSONSerialization.data(withJSONObject: message) {
            Task { try? await m.sendToRemoteWorkoutSession(data: data) }
            return
        }
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        s.sendMessage(message, replyHandler: nil)
    }

    /// A message from the watch, by either route.
    nonisolated private func receive(_ message: [String: Any]) {
        let at = (message["at"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .now
        let bpm = message["bpm"] as? Double, kind = message["leg"] as? String, end = message["end"] as? Bool ?? false
        Task { @MainActor in
            guard self.enabled else { return }
            if end { self.watchEnded = at }
            if let bpm {
                self.samples.append((at, bpm))
                self.hr = (at, bpm)
            }
            if let kind { self.remoteLeg = LegMark(kind: kind, start: at) }
        }
    }
}

/// The watch workout for the day's plan: its cardio activity when every block is cardio, cross-training
/// otherwise (a mixed day, a garage-and-jog loop). Rowing and riding are taken as indoors, at home.
func workoutConfiguration(_ today: Workout) -> HKWorkoutConfiguration {
    let c = HKWorkoutConfiguration()
    let cardio = today.plan.cardio > 0 && !today.plan.isLift
    switch cardio ? today.activity : nil {
    case "row": (c.activityType, c.locationType) = (.rowing, .indoor)
    case "ride": (c.activityType, c.locationType) = (.cycling, .indoor)
    case "walk": (c.activityType, c.locationType) = (.walking, .outdoor)
    case "run": (c.activityType, c.locationType) = (.running, .outdoor)
    default:
        if ["unwind", "mobility_30"].contains(today.plan.kind) {
            (c.activityType, c.locationType) = (.flexibility, .indoor)
        } else if today.plan.kind == "chair" {
            (c.activityType, c.locationType) = (.functionalStrengthTraining, .indoor)
        } else { (c.activityType, c.locationType) = (.crossTraining, .indoor) }
    }
    return c
}

extension PhoneLink: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .stopped || toState == .ended else { return }
        Task { @MainActor in
            guard workoutSession === self.mirrored else { return }
            self.mirrored = nil
            self.watchEnded = date
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard workoutSession === self.mirrored else { return }
            self.mirrored = nil
            self.issue = "Watch connection lost. The phone timer continues."
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        for d in data {
            if let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { receive(m) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in if workoutSession === self.mirrored { self.mirrored = nil } }
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
}
