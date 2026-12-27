import XCTest
@testable import Fitness

final class PortableLogTests: XCTestCase {
    func testPortableResultsStaySeparateFromHealth() throws {
        let d = Day.today
        var j = Journal()
        j.measures = [Measure(day: d.iso, metric: "private", value: 100)]
        let t = try XCTUnwrap(Check.find("reach"))
        j.rotation.record(t,-2.5,day:d)
        j.sessions = [SessionLog(plan: Everyday.walk, day:d)]
        let file = PortableLog.checks(j.rotation)
        XCTAssertEqual(file, "date,check_id,value,unit\r\n\(d.iso),reach,-2.5,cm\r\n")
        XCTAssertFalse(PortableLog.workouts(j.sessions).contains("private"))
        let copy = try PortableLog.preview(Data(file.utf8),rotation:Rotation(),today:d)
        XCTAssertEqual(copy,j.rotation.history)
        XCTAssertThrowsError(try PortableLog.preview(Data(file.utf8),rotation:j.rotation,today:d))
    }

    func testRejectsWrongUnitsBadDatesAndPartialFiles() throws {
        for line in ["2026-02-29,chair,5,stands","2025-01-02,chair,-5,stands","2025-01-02,reach,5,kg",
                     "2025-01-02,chair,nan,stands","2025-01-02,=value,1,cm","2025-01-02,chair,=123,stands",
                     "\(Day.today.adding(1).iso),chair,1,stands"] {
            let text = "date,check_id,value,unit\n2024-12-01,reach,-2.5,cm\n" + line
            XCTAssertThrowsError(try PortableLog.preview(Data(text.utf8),rotation:Rotation(),today:.today))
        }
        let text = "date,check_id,value,unit\n2024-12-01,reach,-2.5,cm\n2024-12-01,reach,2.2,cm"
        let one = try PortableLog.preview(Data(text.utf8),rotation:Rotation(),today:.today)
        XCTAssertEqual(one.count,1)
        XCTAssertEqual(one.first?.value,-2.5)
    }
}
