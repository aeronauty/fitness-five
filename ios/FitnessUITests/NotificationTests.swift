import XCTest

#if targetEnvironment(simulator)
/// Only request simulator permission, in a test installation. Disable the
/// reminders at the end so no test notification is left pending.
final class NotificationTests: XCTestCase {
    func testRemindersAreOptIn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fitness-ui-test","-AppleLanguages","(en)","-AppleLocale","en_GB"]
        app.launch()
        app.tabBars.buttons["Check-ins"].tap()
        app.buttons["Tests and reminders"].tap()
        let toggle = app.switches["Local reminders"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "0")
        func flip() {
            toggle.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
        }
        flip()
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = prompt.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let hour = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Remind me at'")).firstMatch
        if !hour.waitForExistence(timeout: 8) && app.alerts.buttons["OK"].exists {
            app.alerts.buttons["OK"].tap()
            XCTAssertEqual(toggle.value as? String, "0")
            throw XCTSkip("Simulator notification access denied or unavailable")
        }
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(hour.exists)
        flip()
        XCTAssertTrue(hour.waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
    }
}
#endif
