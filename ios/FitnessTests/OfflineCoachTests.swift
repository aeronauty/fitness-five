import Foundation
import XCTest
@testable import Fitness

private final class SimulatedProvider: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.absoluteString == "https://api.deepseek.com/chat/completions",
              request.value(forHTTPHeaderField: "Cookie") == nil, request.httpMethod == "POST",
              let authorization = request.value(forHTTPHeaderField: "Authorization") else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let status = authorization == "Bearer preview" ? 200 : 402
        let edit = #"{"kind":"walk","activity":"walk","minutes":18}"#
        let body = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": edit]]]])
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class OfflineCoachTests: XCTestCase {
    func testSessionAndPaymentErrorWithoutNetwork() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SimulatedProvider.self]
        let result = try await Coach.perform("Eighteen minute stroll", key: "preview", configuration: config)
        let preview = try result.preview(Journal(), day: .today)
        XCTAssertEqual(preview.selected.kind, "walk")
        XCTAssertEqual(preview.selected.minutes, 18)
        do {
            _ = try await Coach.perform("A short walk", key: "empty", configuration: config)
            XCTFail("No credit should never yield a paid edit")
        } catch { XCTAssertEqual(error as? RequestEdit.Issue, .balance) }
    }

    func testReminderUsesLocalDayAfterTravel() throws {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-29T22:30:00Z"))
        let west = Day(instant, zone: try XCTUnwrap(TimeZone(identifier: "America/New_York")))
        let east = Day(instant, zone: try XCTUnwrap(TimeZone(identifier: "Europe/Berlin")))
        XCTAssertEqual(west.adding(1), east)
        XCTAssertEqual(east.weekday, 0)
        var r = Rotation()
        r.anchor = west
        let check = try XCTUnwrap(Check.find("chair"))
        XCTAssertTrue(r.record(check, 11, day: west))
        XCTAssertEqual(r.due(check), west.adding(28))
    }

    func testFirstWeekDemonstrationsAreInBundle() {
        for id in ["test_chair","test_reach","seated_march","wall_press","chair_knee","test_ankle"] {
            XCTAssertNotNil(Library.shared.exercises[id]?.animation, id)
        }
        for plan in [Everyday.chairPlan, Everyday.walk, Everyday.mobility] {
            let workout = Library.shared.workout(plan, activity: plan.kind == "walk" ? "walk" : nil, maximum: nil)
            XCTAssertTrue(workout.movements.allSatisfy { $0.to > $0.from })
            XCTAssertEqual(workout.movements.last?.to, plan.minutes * 60)
        }
    }
}
