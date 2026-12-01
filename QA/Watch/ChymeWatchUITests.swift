import XCTest

/// Runs on a watch simulator that has no iPhone paired at all, so every pass
/// here is the watch working by itself.
final class ChymeWatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }

    func test1_PresetStartsTimerOnWatchAlone() {
        let app = launch(["--qa-screen", "timers"])
        let preset = app.buttons["preset-60"]
        XCTAssertTrue(preset.waitForExistence(timeout: 30), "preset grid missing")
        shot("presets")
        preset.tap()
        XCTAssertTrue(app.staticTexts["timer-remaining"].waitForExistence(timeout: 8), "tapping 1 MIN did not start a timer")
        shot("timer-running")
    }

    func test2_CrownTurnsEveryField() {
        let app = launch(["--qa-screen", "timers", "--qa-seconds", "300"])
        for index in [2, 0, 1, 2, 0, 1] {
            let cell = app.descendants(matching: .any)["crown-\(index)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 30), "field \(index) missing")
            cell.tap()
            let before = cell.value as? String
            XCUIDevice.shared.rotateDigitalCrown(delta: 0.5)
            sleep(1)
            if (cell.value as? String) == before {
                XCUIDevice.shared.rotateDigitalCrown(delta: -1.0)
                sleep(1)
            }
            XCTAssertNotEqual(cell.value as? String, before, "Crown did not move field \(index) (stuck)")
        }
        shot("crown")
    }

    func test3_RingsThenStopsByItselfOnScreen() {
        let app = launch(["--qa-screen", "home", "--qa-timer", "5", "--qa-cutoff", "3"])
        let stop = app.buttons["ring-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), "never rang")
        let began = Date()
        shot("ringing")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        wait(for: [gone], timeout: 10)
        let rang = Date().timeIntervalSince(began)
        XCTAssertLessThan(rang, 5.0, "rang \(rang)s with a 3s stop time")
        XCTAssertFalse(app.staticTexts["timer-remaining"].exists, "finished timer still listed")
    }

    func test4_RingsThenStopsByItselfOffScreen() {
        let app = launch(["--qa-screen", "home", "--qa-timer", "25", "--qa-cutoff", "3"])
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(45)
        app.activate()
        sleep(3)
        shot("after-background")
        XCTAssertFalse(app.buttons["ring-stop"].exists, "still ringing long after the stop time")
    }
}
