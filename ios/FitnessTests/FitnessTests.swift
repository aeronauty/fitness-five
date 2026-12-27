import AVFoundation
import XCTest
@testable import Fitness

final class FitnessTests: XCTestCase {
    let monday = Day.today.monday
    func testCalendarDaysAndWeekBoundary() {
        for month in [3, 10, 12] {
            let start = Day(Day.calendar.date(from: DateComponents(year: 2026, month: month, day: 24))!)
            for n in 0...12 {
                let date = start.adding(n)
                XCTAssertEqual(Day(date.date), date)
                XCTAssertEqual(date.monday.weekday, 0)
                XCTAssertEqual(date.weekday, (start.weekday + n) % 7)
            }
        }
        let start = Day(Day.calendar.date(from: DateComponents(year: 2026, month: 12, day: 31))!)
        XCTAssertEqual(start.adding(1).iso, "2027-01-01")
    }

    func testPlansRunWithoutServices() throws {
        let library = Library.shared
        XCTAssertGreaterThanOrEqual(library.exercises.count, 72)
        XCTAssertEqual(library.segments.count, 22)
        XCTAssertEqual(library.plans.count, 3)
        XCTAssertFalse(Journal().health)
        XCTAssertFalse(Journal().useWatch)
        XCTAssertEqual(Planner(Journal()).selected.kind, "chair")
        for (kit, templates) in library.plans {
            XCTAssertEqual(templates.count, 8)
            for original in templates + Everyday.basics + [Everyday.shoulders, Everyday.balance, Everyday.practice] {
                for reduced in [false, true] {
                    for minutes in [nil,10,15,20,30,45,60,90] as [Int?] {
                        guard let plan = original.fitted(minutes: minutes, deload: reduced) else { continue }
                        let context = "\(kit) \(plan.id) \(String(describing: minutes)) reduced \(reduced)"
                        XCTAssertLessThanOrEqual(plan.minutes, Double(minutes ?? 100), context)
                        let workout = library.workout(plan, activity: "run", maximum: 184)
                        XCTAssertEqual(workout.guide.count, plan.blocks.count, context)
                        XCTAssertEqual(workout.spans.reduce(0,+), plan.minutes * 60, accuracy: 0.01, context)
                        if !plan.isRest {
                            XCTAssertTrue(workout.movements.allSatisfy { $0.to > $0.from }, context)
                            XCTAssertEqual(workout.movements.last?.to ?? 0, plan.minutes * 60, accuracy: 0.01, context)
                        }
                        for (block, section) in zip(plan.blocks, workout.guide) {
                            let items = try XCTUnwrap(section, context).items
                            XCTAssertFalse(items.isEmpty, context)
                            XCTAssertEqual(Set(items.map(\.id)).count, items.count)
                            if block.unit == "sets" {
                                XCTAssertEqual(items.compactMap(\.sets).reduce(0,+), Int(block.amount), context)
                                XCTAssertFalse(Journal().lifts(for: workout).isEmpty)
                            }
                            if block.unit == "min" {
                                XCTAssertEqual(items.compactMap(\.minutes).reduce(0,+), block.amount, accuracy: 0.001, context)
                            }
                            if block.unit == "contacts" && block.segment != "rise" {
                                let contacts = items.reduce(0) { $0 + ($1.sets ?? 1) * (Int($1.reps ?? "") ?? 1) }
                                XCTAssertEqual(contacts, Int(block.amount), context)
                            }
                        }
                    }
                }
            }
        }
    }

    func testWeeklyGoalsAndRestAcrossEquipment() {
        for kit in ["home", "dumbbells", "bodyweight"] {
            for advanced in [true, false] {
                var j = Journal()
                j.advanced = advanced
                j.kit = kit
                for n in 0..<7 {
                    let day = monday.adding(n)
                    let p = Planner(j, day: day)
                    if !p.selected.isRest {
                        j.log(SessionLog(plan: p.selected, day: day))
                        XCTAssertTrue(Planner(j, day: day).selected.isRest)
                    }
                }
                let week = Week(j, day: monday.adding(6), reduced: false)
                XCTAssertLessThan(week.sessions.count, 7)
                for goal in week.goals { XCTAssertEqual(goal.fraction, 1, "\(kit) \(advanced) \(goal.title)") }
            }
        }
    }

    func testRecoveryOverridesPinnedChoicesAndNeverAsksForMissingHealth() {
        var j = Journal()
        j.advanced = true
        j.choices = DayChoices(day: monday, pinned: "power_strength_a")
        j.recovery = [RecoveryDay(day: monday.iso, restingHr: nil, hrvMs: nil, sleepH: 5.9)]
        XCTAssertEqual(Planner(j, day: monday).selected.kind, "power_strength_a")
        j.health = true
        XCTAssertEqual(Planner(j, day: monday).selected.kind, "unwind")
        XCTAssertTrue(Planner(j, day: monday.adding(1)).restricted)
        XCTAssertFalse(Planner(j, day: monday.adding(2)).restricted)
        j.health = false
        j.choices.sore = true
        XCTAssertEqual(Set(Planner(j, day: monday).options.map(\.kind)), ["unwind","rest"])
        j.choices.day = monday.adding(-1)
        XCTAssertFalse(Planner(j, day: monday).restricted)
    }

    func testHeartBaselineDeloadAndRunLimit() {
        var j = Journal()
        j.health = true
        j.advanced = true
        j.kit = "home"
        j.recovery = (-12...0).map { offset in
            let outlier = offset >= -2
            return RecoveryDay(day: monday.adding(offset).iso, restingHr: outlier ? 59 : 50, hrvMs: outlier ? 60 : 83, sleepH: 7)
        }
        XCTAssertEqual(Planner(j, day: monday).flags.count, 2)
        XCTAssertTrue(Planner(j, day: monday).reduced)
        j.health = false
        var log = SessionLog(plan: Everyday.walk, day: monday)
        log.runKm = 12
        j.log(log)
        let next = monday.adding(1)
        j.choices = DayChoices(day: next, pinned: "zone2", activity: "run")
        let plan = Planner(j, day: next)
        XCTAssertEqual(plan.week.runLeft, 0)
        XCTAssertEqual(plan.activity, "row")
        XCTAssertFalse(plan.options.contains { $0.kind == "intervals" })
        XCTAssertEqual(Week(j, day: monday.adding(7), reduced: false).runLeft, 13.2, accuracy: 0.01)
    }

    func testRotationAndCorrections() throws {
        var r = Rotation(anchor: monday)
        let chair = try XCTUnwrap(Check.find("chair"))
        let reach = try XCTUnwrap(Check.find("reach"))
        XCTAssertEqual(r.suggestion(monday, easyOnly: false)?.id, chair.id)
        XCTAssertNil(r.suggestion(monday, easyOnly: true))
        XCTAssertFalse(r.record(chair, 0.5, day: monday))
        XCTAssertTrue(r.record(chair, 0, day: monday))
        XCTAssertTrue(r.record(chair, 12, day: monday))
        XCTAssertEqual(r.history.count, 1)
        XCTAssertNil(r.suggestion(monday, easyOnly: false))
        XCTAssertEqual(r.suggestion(monday.adding(4), easyOnly: false)?.id, reach.id)
        r.enabled = [chair.id]
        XCTAssertNil(r.suggestion(monday.adding(27), easyOnly: false))
        XCTAssertEqual(r.suggestion(monday.adding(28), easyOnly: false)?.id, chair.id)
        r.deferred[chair.id] = monday.adding(31)
        XCTAssertNil(r.suggestion(monday.adding(28), easyOnly: false))
        XCTAssertTrue(r.record(chair, 13, day: monday.adding(31)))
        XCTAssertNil(r.deferred[chair.id])
        XCTAssertEqual(r.readings(chair).map(\.value), [12, 13])
        XCTAssertTrue(r.record(reach, -3.2, day: monday))
        XCTAssertEqual(r.readings(reach).last?.value, -3.2)
        r.interval = 42
        XCTAssertEqual(r.due(reach), monday.adding(42))
    }

    func testNotificationSpacingAndSkippedChecks() {
        var r = Rotation(anchor: monday)
        r.enabled = Set(Check.all.map(\.id))
        r.deferred["chair"] = monday.adding(100)
        let when = monday.adding(33)
        let days = r.reminderDays(from: when)
        XCTAssertEqual(Set(days).count, Check.all.count)
        XCTAssertEqual(days, days.sorted())
        XCTAssertTrue(days.allSatisfy { $0 > when })
        XCTAssertEqual(days.last, monday.adding(100))
        XCTAssertNotEqual(r.suggestion(when, easyOnly: false)?.id, "chair")
        r.enabled = []
        XCTAssertTrue(r.reminderDays(from: monday).isEmpty)
        XCTAssertNil(r.suggestion(monday, easyOnly: false))
    }

    func testResultsValidateFiniteAndStep() {
        for test in Check.all {
            XCTAssertFalse(test.validate(.nan))
            XCTAssertFalse(test.validate(.infinity))
            XCTAssertFalse(test.validate(test.range.upperBound + 1))
            XCTAssertFalse(test.validate(test.range.lowerBound - 1))
            XCTAssertTrue(test.validate(test.range.lowerBound))
            XCTAssertTrue(test.validate(test.range.upperBound))
            XCTAssertFalse(test.validate(test.step / 2))
        }
        XCTAssertEqual(" -0,4 ".decimalValue, -0.4)
        XCTAssertNil("Inf".decimalValue)
        XCTAssertNil("1,2.0".decimalValue)
    }

    func testPracticeDoesNotConsumeMainSessionAndLogIsIdempotent() {
        var j = Journal()
        let log = SessionLog(plan: Everyday.practice, day: monday, practice: true)
        j.log(log); j.log(log)
        XCTAssertEqual(j.sessions.count, 1)
        let plan = Planner(j, day: monday)
        XCTAssertTrue(plan.done.isEmpty)
        XCTAssertFalse(plan.selected.isRest)
        XCTAssertEqual(plan.week.goals.last?.amount, 1)
        let copy = try? JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(j))
        XCTAssertEqual(copy?.sessions.first?.id, log.id)
    }

    func testPaidRequestUsesOnlyTypedTextAndFixedContext() throws {
        let input = "Would like to walk for 20 minutes"
        let req = try Coach.request(input, key: "test-placeholder")
        XCTAssertEqual(req.url?.absoluteString, "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(req.httpMethod, "POST")
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(dict["messages"] as? [[String: String]])
        XCTAssertEqual(messages, [["role":"system","content":Coach.instructions],["role":"user","content":input]])
        XCTAssertEqual(dict["max_tokens"] as? Int, 160)
        XCTAssertThrowsError(try Coach.request(String(repeating: "a", count: 501), key: "placeholder"))
    }

    func testAssistantIsPreviewOnlyAndRechecksRecovery() throws {
        func response(_ edit: String) throws -> RequestEdit {
            let body = try JSONSerialization.data(withJSONObject: ["choices":[["message":["content":edit]]]])
            return try Coach.parse(body, status: 200)
        }
        var j = Journal()
        let parsed = try response(#"{"kind":"walk","minutes":20,"activity":"walk","sore":null}"#)
        let local = try RequestEdit.local("20 minute walk")
        XCTAssertEqual(try local.preview(j, day: monday).selected.kind, "walk")
        XCTAssertEqual(try parsed.preview(j, day: monday).selected.minutes, 20)
        XCTAssertNil(j.choices.pinned)
        XCTAssertThrowsError(try response("{}").preview(j, day: monday))
        XCTAssertThrowsError(try response(#"{"kind":"invented"}"#).preview(j, day: monday))
        XCTAssertThrowsError(try response(#"{"minutes":10000}"#).preview(j, day: monday))
        XCTAssertThrowsError(try response(#"{"minutes":false}"#))
        XCTAssertThrowsError(try RequestEdit.local("why not a walk?"))
        j.choices = DayChoices(day: monday, sore: true)
        XCTAssertThrowsError(try parsed.preview(j, day: monday))
        XCTAssertThrowsError(try response(#"{"kind":"chair","sore":false}"#).preview(j, day: monday))
        for status in [200, 307, 400, 401, 402, 429, 500] { XCTAssertThrowsError(try Coach.parse(Data(), status: status)) }
    }

    func testEveryEarwardRecordingAndShareFile() throws {
        XCTAssertEqual(Episode.shelf.map(\.seconds), [120,300,480])
        for item in Episode.shelf {
            let clip = try item.clip()
            let audio = try AVAudioPlayer(contentsOf: clip)
            XCTAssertEqual(audio.duration, Double(item.seconds), accuracy: 0.2)
            XCTAssertEqual(item.cues.count, item.paragraphs.count)
            XCTAssertEqual(item.cues, item.cues.sorted())
            XCTAssertTrue(item.voice.shareable)
            XCTAssertFalse(item.voice.ids.contains("narrator"))
            let file = try item.package()
            let bytes = try Data(contentsOf: file)
            XCTAssertTrue(bytes.starts(with: Data("EARWARD1\n".utf8)))
            let len = bytes[9..<17].reduce(0) { $0 << 8 + Int($1) }
            XCTAssertGreaterThan(len, 0)
            XCTAssertLessThan(len, 1<<20)
            let header = try JSONDecoder().decode(Episode.self, from: bytes[17..<(17 + len)])
            XCTAssertEqual(header.id, item.id)
            XCTAssertEqual(Data(bytes.dropFirst(17+len)), try Data(contentsOf: clip))
        }
    }

    @MainActor func testJournalWritesAndDoesNotClobberUnreadableData() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = folder.appending(path: "log.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FitnessStore(file: file)
        XCTAssertTrue(store.update { $0.rotation.record(Check.all[0], 14, day: monday) })
        let second = FitnessStore(file: file)
        XCTAssertEqual(second.data.rotation.history.first?.value, 14)
        let invalid = Data("invalid".utf8)
        try invalid.write(to: file)
        let bad = FitnessStore(file: file)
        XCTAssertTrue(bad.readOnly)
        XCTAssertFalse(bad.update { $0 = Journal() })
        XCTAssertEqual(try Data(contentsOf: file), invalid)
    }
}
