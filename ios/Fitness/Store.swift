import SwiftUI
import UserNotifications

/// One journal per installation. Saving is atomic. Never silently replace a
/// journal which was unreadable (e.g. before the first unlock after a reboot).
@MainActor
final class FitnessStore: ObservableObject {
    @Published private(set) var data = Journal()
    @Published private(set) var day = Day.today
    @Published var error: String?
    @Published private(set) var syncing = false
    @Published var healthStatus: String?
    @Published private(set) var readOnly = false
    private var reschedule: Task<Void, Never>?
    private let file: URL
    var planner: Planner { Planner(data, day: day) }
    var suggested: Check? { data.rotation.suggestion(day, easyOnly: planner.easyOnly) }

    init(file: URL? = nil, fresh: Bool = false) {
        let directory = Installation.folder
        self.file = file ?? directory.appending(path: "journal.json")
        do {
            if fresh || !FileManager.default.fileExists(atPath: self.file.path) {
                try write(data)
            } else {
                let snapshot = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: self.file))
                guard snapshot.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
                data = snapshot
            }
        } catch {
            readOnly = true
            self.error = "Your log could not be opened safely. The original is unchanged. Unlock your phone and reopen Fitness Five."
        }
    }

    private func write(_ value: Journal) throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try folder.setResourceValues(policy)
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    @discardableResult
    func update(_ change: (inout Journal) -> Void) -> Bool {
        guard !readOnly else { error = "Your log is read-only. Reopen Fitness Five to retry."; return false }
        var copy = data
        change(&copy)
        do {
            try write(copy)
            data = copy
            return true
        } catch {
            self.error = "Couldn’t save your changes. Check the available space and try again."
            return false
        }
    }

    func binding<T>(_ path: WritableKeyPath<Journal, T>) -> Binding<T> {
        Binding(get: { self.data[keyPath: path] },
                set: { value in self.update { $0[keyPath: path] = value } })
    }

    func adjust(_ change: (inout DayChoices) -> Void) {
        update { journal in
            var picks = journal.choices(on: day)
            change(&picks)
            journal.choices = picks
            if !Planner(journal, day: day).options.contains(where: { $0.id == picks.pinned }) {
                journal.choices.pinned = nil
            }
        }
    }

    @discardableResult
    func changeRotation(_ change: (inout Rotation) -> Void) -> Bool {
        let wasOn = data.rotation.remind
        let saved = update { change(&$0.rotation) }
        if saved && (wasOn || data.rotation.remind) { schedule() }
        return saved
    }

    func refresh() async {
        day = .today
        if data.rotation.remind { schedule() }
        if data.health { await syncHealth() }
    }

    func syncHealth() async {
        guard data.health, !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            let (recovery, measures) = try await HealthSync.snapshot()
            guard data.health else { return }
            if update({ $0.recovery = recovery; $0.measures = measures }) {
                healthStatus = recovery.isEmpty && measures.isEmpty ?
                    "No readings available. Check access in Apple Health." :
                    "Updated \(recovery.count) days with recovery readings."
            }
        } catch {
            healthStatus = "Couldn’t refresh Apple Health. Your last readings may be out of date."
        }
    }

    func setHealth(_ enabled: Bool) {
        guard update({ value in
            value.health = enabled
            if !enabled {
                value.recovery.removeAll()
                value.measures.removeAll()
                for s in value.sessions.indices {
                    for l in value.sessions[s].legs.indices {
                        value.sessions[s].legs[l].avgHr = nil
                        value.sessions[s].legs[l].maxHr = nil
                    }
                }
            }
        }) else { return }
        if enabled { Task { await syncHealth() } }
        else { healthStatus = "Local Apple Health readings cleared." }
    }

    func setReminders(_ enabled: Bool) async {
        if enabled {
            do {
                guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                    error = "Allow notifications for Fitness Five in iPhone Settings to receive check-in reminders."
                    return
                }
            } catch {
                self.error = "Couldn’t request notifications. Try again in Settings."
                return
            }
        }
        changeRotation { $0.remind = enabled }
    }

    // Notification removal is a synchronous system service call. Serialise
    // replacements, but never let a stalled service block saving or the UI.
    private func schedule(erase: Bool = false) {
        let previous = reschedule
        previous?.cancel()
        let rotation = data.rotation, days = rotation.reminderDays(from: day)
        reschedule = Task.detached(priority: .utility) { [weak self] in
            await previous?.value
            let center = UNUserNotificationCenter.current()
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: Check.all.indices.map { "check-\($0)" })
            if erase { center.removeAllDeliveredNotifications() }
            guard rotation.remind else { return }
            for (index, date) in days.enumerated() {
                guard !Task.isCancelled else { return }
                let content = UNMutableNotificationContent()
                content.title = "Fitness Five"
                content.body = "There’s a short check-in ready when it suits you."
                content.sound = .default
                var components = Day.calendar.dateComponents([.year, .month, .day], from: date.date)
                components.hour = rotation.hour
                components.minute = 0
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                do {
                    try await center.add(UNNotificationRequest(identifier: "check-\(index)", content: content, trigger: trigger))
                } catch {
                    if !Task.isCancelled { await self?.schedulingError() }
                    return
                }
            }
        }
    }

    private func schedulingError() {
        error = "Couldn’t schedule check-ins. Check notification access."
    }

    func erase() {
        guard update({ $0 = Journal() }) else { return }
        if !Installation.testing { schedule(erase: true) }
        healthStatus = nil
    }
}
