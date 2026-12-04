import XCTest

/// Runs on a watch simulator that has no iPhone paired at all, so every pass
/// here is the watch working by itself.
final class ChymeWatchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset"] + arguments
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
        func cell(_ index: Int) -> XCUIElement { app.descendants(matching: .any)["crown-\(index)"] }
        func values() -> [String] { (0..<3).map { (cell($0).value as? String) ?? "?" } }
        if !cell(1).waitForExistence(timeout: 30) { print("QA-DUMP " + app.debugDescription.replacingOccurrences(of: "\n", with: " | ").prefix(6000)) }
        XCTAssertTrue(cell(1).exists, "custom timer page did not open")
        shot("crown-before")
        for index in [2, 0, 1, 2, 0, 1] {
            let before = values()
            cell(index).tap()
            XCUIDevice.shared.rotateDigitalCrown(delta: 0.5)
            sleep(1)
            if values() == before { XCUIDevice.shared.rotateDigitalCrown(delta: -1.0); sleep(1) }
            let after = values()
            print("QA-CROWN field \(index): \(before) -> \(after)")
            XCTAssertNotEqual(after[index], before[index], "Crown did not move field \(index): \(before) -> \(after)")
            for other in 0..<3 where other != index {
                XCTAssertEqual(after[other], before[other], "turning field \(index) changed field \(other): \(before) -> \(after)")
            }
        }
        shot("crown-after")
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

    /// Sound set to 2 seconds, vibration to 6: the ring must last about 6 seconds.
    func test5_VibrationOutlastsSound() {
        let app = launch(["--qa-screen", "home", "--qa-timer", "5", "--qa-cutoff", "2", "--qa-vibration", "6"])
        let stop = app.buttons["ring-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), "never rang")
        let began = Date()
        sleep(4)
        XCTAssertTrue(stop.exists, "ring ended at the sound time instead of carrying on with the vibration")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        wait(for: [gone], timeout: 10)
        let rang = Date().timeIntervalSince(began)
        print("QA-SPLIT vibration-longer rang \(rang)s")
        XCTAssertGreaterThan(rang, 5.0, "stopped too early: \(rang)s with a 6s vibration")
        XCTAssertLessThan(rang, 8.0, "rang \(rang)s with a 6s vibration")
    }

    /// Sound set to 6 seconds, vibration to 2: the ring must last about 6 seconds.
    func test6_SoundOutlastsVibration() {
        let app = launch(["--qa-screen", "home", "--qa-timer", "5", "--qa-cutoff", "6", "--qa-vibration", "2"])
        let stop = app.buttons["ring-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), "never rang")
        let began = Date()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        wait(for: [gone], timeout: 12)
        let rang = Date().timeIntervalSince(began)
        print("QA-SPLIT sound-longer rang \(rang)s")
        XCTAssertGreaterThan(rang, 5.0, "stopped too early: \(rang)s with a 6s sound")
        XCTAssertLessThan(rang, 8.0, "rang \(rang)s with a 6s sound")
    }

    /// The custom timer page has both rows, and the vibration page offers Same as Sound.
    func test7_SettingsRowsExist() {
        let app = launch(["--qa-screen", "timers", "--qa-seconds", "60"])
        func labelled(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR identifier == %@", text,
                text == "Stop Vibration After" ? "stop-vibration-row" : "stop-sound-row")).firstMatch
        }
        let row = labelled("Stop Vibration After")
        XCTAssertTrue(app.descendants(matching: .any)["crown-1"].waitForExistence(timeout: 30), "custom timer page did not open")
        var tries = 0
        while !row.exists && tries < 10 {
            let labels = app.buttons.allElementsBoundByIndex.map(\.label).joined(separator: " / ")
            print("QA-ROWS step \(tries): \(labels)")
            // Small drags: a full swipe jumps past rows the list only builds when they come on screen.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1); tries += 1
        }
        XCTAssertTrue(row.exists, "no Stop Vibration After row")
        XCTAssertTrue(labelled("Stop Sound After").exists, "no Stop Sound After row")
        shot("rows")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vibration-same"].waitForExistence(timeout: 10), "no Same as Sound switch")
        shot("vibration-page")
    }

    /// Press and hold a timer button, move it, and check nothing started.
    func test8_PressAndHoldRearranges() {
        let app = launch(["--qa-screen", "timers"])
        let one = app.buttons["preset-60"], three = app.buttons["preset-180"]
        XCTAssertTrue(one.waitForExistence(timeout: 30), "preset grid missing")
        XCTAssertLessThan(one.frame.minX, three.frame.minX, "1 MIN should start on the left")
        three.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["arrange-done"].waitForExistence(timeout: 5), "press and hold did not start rearranging")
        shot("arranging")
        one.tap()   // 3 MIN is already picked up; drop it where 1 MIN is
        sleep(1)
        print("QA-ARRANGE 1min x=\(one.frame.minX) 3min x=\(three.frame.minX)")
        XCTAssertLessThan(three.frame.minX, one.frame.minX, "3 MIN did not move in front of 1 MIN")
        app.buttons["arrange-done"].tap()
        XCTAssertFalse(app.buttons["arrange-done"].waitForExistence(timeout: 2), "still rearranging after Done")
        XCTAssertFalse(app.staticTexts["timer-remaining"].exists, "rearranging started a timer")
        shot("arranged")
    }

    /// With no screen asked for, the app opens on the Timers grid.
    func test9_OpensOnTimers() {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["preset-60"].waitForExistence(timeout: 30), "did not open on Timers")
    }

    /// A finger drag on a box moves its number (not only the Crown), and only that number.
    func test10_DragMovesNumber() {
        let app = launch(["--qa-screen", "timers", "--qa-seconds", "300"])
        func cell(_ index: Int) -> XCUIElement { app.descendants(matching: .any)["crown-\(index)"] }
        func values() -> [String] { (0..<3).map { (cell($0).value as? String) ?? "?" } }
        XCTAssertTrue(cell(1).waitForExistence(timeout: 30), "custom timer page did not open")
        let before = values()
        let start = cell(1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)))
        sleep(1)
        let after = values()
        print("QA-DRAG minutes \(before) -> \(after)")
        XCTAssertGreaterThan(Int(after[1]) ?? 0, Int(before[1]) ?? 0, "drag up did not raise minutes: \(before) -> \(after)")
        XCTAssertEqual(after[0], before[0]); XCTAssertEqual(after[2], before[2])
    }
}

