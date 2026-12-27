import XCTest

/// A separate local file, no server and no personal data. Each test starts
/// fresh, with an explicit relaunch when exercising persistence.
final class TodayFlowTests: XCTestCase {
    var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fitness-ui-test", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue(app.buttons["Start workout"].waitForExistence(timeout: 12))
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func find(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }
    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }
    private func show(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<8 {
            let present = item.exists
            let y = present ? item.frame.midY : app.frame.height
            // A view behind the floating tab bar may be present but only a
            // few pixels tall. Bring its centre clear before hit testing it.
            let clearance: CGFloat = app.tabBars.firstMatch.exists ? 84 : 30
            if present && y > 70 && y < app.frame.height - clearance && item.isHittable { return }
            let up = !present || y > app.frame.height * 0.30
            let first = app.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: up ? 0.70 : 0.40))
            let last = app.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: up ? 0.40 : 0.70))
            first.press(forDuration: 0.06, thenDragTo: last, withVelocity: .slow, thenHoldForDuration: 0.10)
        }
        XCTAssertTrue(item.isHittable, "Couldn’t reach \(item)", file: file, line: line)
    }
    private func tap(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        if !e.exists { XCTAssertTrue(e.waitForExistence(timeout: 6), "Missing \(e)", file: file, line: line) }
        e.tap()
    }
    private func toggle(_ name: String) {
        let control = app.switches[name].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
    }

    private func relaunch() {
        app.terminate()
        app.launchArguments += ["-continue"]
        app.launch()
    }

    func testTodayAndWeek() {
        shot("Today")
        tap(button("Ease in"))
        XCTAssertTrue(app.navigationBars["Ease in"].waitForExistence(timeout: 5))
        tap(button("Seated march"))
        XCTAssertTrue(app.navigationBars["Seated march"].waitForExistence(timeout: 5))
        shot("Movement")
        tap(app.buttons["Pause movement"])
        tap(app.buttons["Play movement"])
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.tabBars.buttons["Week"])
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
        shot("Week")
        tap(app.buttons["Previous week"])
        XCTAssertTrue(app.navigationBars["Past weeks"].waitForExistence(timeout: 5))
        tap(app.buttons["Next week"])
        XCTAssertTrue(app.navigationBars["This week"].waitForExistence(timeout: 5))
    }

    func testReviewAndUndoWorkout() {
        tap(app.buttons["Start workout"])
        XCTAssertTrue(find("Seated march").waitForExistence(timeout: 6))
        shot("Active workout")
        tap(app.buttons["Pause"].firstMatch)
        tap(app.buttons["Resume"])
        tap(app.buttons["Next"])
        XCTAssertTrue(find("Shoulder rolls").waitForExistence(timeout: 4))
        tap(app.buttons["End"])
        XCTAssertTrue(app.navigationBars["Review session"].waitForExistence(timeout: 6))
        shot("Review")
        tap(app.buttons["I completed the full plan"])
        tap(app.buttons["Save"])
        XCTAssertTrue(find("Session complete").waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(find("Session complete").waitForExistence(timeout: 6))
        tap(app.buttons["Undo"])
        tap(app.alerts.buttons["Remove"])
        XCTAssertTrue(app.buttons["Start workout"].waitForExistence(timeout: 4))
    }

    func testCheckInAndCorrection() {
        tap(app.buttons["today-check"])
        XCTAssertTrue(app.navigationBars["Check-in"].waitForExistence(timeout: 5))
        shot("Chair stand")
        let timer = app.buttons["Open timer"]
        show(timer); timer.tap()
        tap(app.buttons["Start timer"])
        XCTAssertTrue(find("Get ready").waitForExistence(timeout: 4))
        shot("Timer")
        tap(app.buttons["Cancel timer"])
        tap(app.buttons["Close"])
        let field = app.textFields.firstMatch
        show(field); field.tap(); field.typeText("99")
        tap(app.buttons["Save result"])
        XCTAssertTrue(find("Enter 0 to 60").waitForExistence(timeout: 4))
        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "12")
        tap(app.buttons["Save result"])
        XCTAssertTrue(find("Saved today").waitForExistence(timeout: 6))
        shot("Saved result")
        tap(app.buttons["Done"])
        XCTAssertTrue(app.buttons["today-check"].waitForNonExistence(timeout: 4))
        relaunch()
        tap(app.tabBars.buttons["Check-ins"])
        XCTAssertTrue(find("Checked in today").waitForExistence(timeout: 4))
        let chair = app.buttons["check-chair"]
        show(chair); chair.tap()
        XCTAssertTrue(find("12 stands").waitForExistence(timeout: 5))
        show(field); field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "4")
        tap(app.buttons["Update result"])
        XCTAssertTrue(find("14 stands").waitForExistence(timeout: 4))
        XCTAssertTrue(find("All results (1)").exists)
    }

    func testRotationAndPractice() {
        tap(app.tabBars.buttons["Check-ins"])
        XCTAssertTrue(app.buttons["Open check-in"].waitForExistence(timeout: 5))
        shot("Check-ins")
        tap(app.buttons["Try another day"])
        XCTAssertTrue(find("Up next").waitForExistence(timeout: 4))
        tap(app.buttons["Tests and reminders"])
        XCTAssertTrue(app.navigationBars["Tests & reminders"].waitForExistence(timeout: 5))
        shot("Rotation")
        app.navigationBars.buttons.firstMatch.tap()
        let practice = button("Five-minute reset")
        show(practice); practice.tap()
        tap(app.buttons["Start 5 minutes"])
        tap(app.buttons["End"])
        tap(app.buttons["I completed the full plan"])
        tap(app.buttons["Save"])
        XCTAssertTrue(find("Practised today").waitForExistence(timeout: 6))
        tap(app.tabBars.buttons["Today"])
        XCTAssertTrue(app.buttons["Start workout"].waitForExistence(timeout: 5))
    }

    func testMindfulOfflineAndHide() {
        tap(app.tabBars.buttons["Pause"])
        XCTAssertTrue(app.buttons["mindful-120"].waitForExistence(timeout: 5))
        shot("Pause")
        tap(app.buttons["mindful-120"])
        tap(app.buttons["Play recording"])
        tap(app.buttons["Forward 15 seconds"])
        tap(app.buttons["Pause recording"])
        XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 5))
        shot("Earward")
        relaunch()
        tap(app.tabBars.buttons["Pause"])
        XCTAssertTrue(find("Resume").waitForExistence(timeout: 6))
        tap(app.tabBars.buttons["Settings"])
        shot("Settings")
        toggle("Earward meditations")
        XCTAssertTrue(app.tabBars.buttons["Pause"].waitForNonExistence(timeout: 5))
    }

    func testAdjustAndFreeTextChange() {
        tap(app.buttons["Adjust today"])
        toggle("Legs sore today")
        XCTAssertTrue(button("Seated mobility").waitForExistence(timeout: 4))
        XCTAssertFalse(button("Strength at home").exists)
        toggle("Legs sore today")
        shot("Adjust")
        let change = button("Describe a change")
        show(change); change.tap()
        let field = app.textFields.firstMatch
        tap(field); field.typeText("20 minute walk")
        tap(app.buttons["Preview on this iPhone"])
        XCTAssertTrue(find("Walk & stretch").waitForExistence(timeout: 5))
        shot("Preview")
        tap(app.buttons["Apply"])
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 4))
        XCTAssertTrue(find("Walk & stretch").waitForExistence(timeout: 5))
        XCTAssertTrue(find("20 min").exists)
    }

    func testAdvancedAndOptionalKey() {
        tap(app.tabBars.buttons["Settings"])
        toggle("Advanced training")
        tap(app.alerts.buttons["Enable advanced"])
        let option = button("Optional paid AI")
        show(option); option.tap()
        XCTAssertTrue(find("No key configured").waitForExistence(timeout: 5))
        shot("AI off")
        tap(app.tabBars.buttons["Today"])
        XCTAssertTrue(find("Power + strength").waitForExistence(timeout: 6))
        shot("Advanced")
        let jumps = button("Jumps")
        show(jumps); jumps.tap()
        let demo = button("Squat jump")
        show(demo); demo.tap()
        XCTAssertTrue(find("Cues").waitForExistence(timeout: 5))
        shot("Figure")
    }

    func testRealClockFinishesButDoesNotInventAResult() {
        tap(app.buttons["today-check"])
        let timer = app.buttons["Open timer"]
        show(timer); timer.tap()
        toggle("Spoken start and stop")
        tap(app.buttons["Start timer"])
        XCTAssertTrue(find("Remaining").waitForExistence(timeout: 10))
        shot("Counting")
        XCTAssertTrue(app.buttons["Enter result"].waitForExistence(timeout: 38))
        tap(app.buttons["Enter result"])
        XCTAssertFalse(find("Saved today").exists)
        XCTAssertFalse(app.buttons["Save result"].isEnabled)
    }

    func testOfflineDataRemoval() {
        tap(app.tabBars.buttons["Check-ins"])
        tap(app.buttons["Try another day"])
        tap(app.tabBars.buttons["Settings"])
        let erase = app.buttons["Erase local data"]
        show(erase); erase.tap()
        let commit = app.alerts.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Erase'")).firstMatch
        tap(commit)
        tap(app.tabBars.buttons["Today"])
        XCTAssertTrue(app.buttons["today-check"].waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(app.buttons["today-check"].waitForExistence(timeout: 5))
    }
}
