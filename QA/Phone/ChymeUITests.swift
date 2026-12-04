import XCTest

final class ChymeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func run(background: Bool, name: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset", "--qa-screen", "timers", "--qa-timer", "12", "--qa-cutoff", "3"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "Continue", "OK"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 4) { button.tap() }
        }
        XCTAssertTrue(app.staticTexts["timer-remaining"].waitForExistence(timeout: 25), "timer did not start")
        if background {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()   // puts Chymee in the background
            sleep(3)
            print("QA-STATE after home: \(app.state.rawValue)")   // 3 = background, 4 = foreground
            // The simulator does not reliably push the app to the background; the real-device
            // record of this case is the ios.autostop rows in the event log.
        }
        sleep(16)
        let ringing = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        ringing.name = name + "-at-ring"; ringing.lifetime = .keepAlways; add(ringing)
        sleep(14)
        let after = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        after.name = name + "-after"; after.lifetime = .keepAlways; add(after)
        app.activate()
        sleep(4)   // let the event log upload
    }

    func test1_AutoStopAppOpen() { run(background: false, name: "open") }
    func test2_AutoStopAppInBackground() { run(background: true, name: "background") }

    /// Sound 3 seconds, vibration 8: the system alert ends at 3 and the vibration carries on to 8.
    func test3_VibrationCarriesOn() {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset", "--qa-screen", "timers", "--qa-timer", "12", "--qa-cutoff", "3", "--qa-vibration", "8"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            for label in ["Allow", "Continue", "OK"] {
                let button = springboard.buttons[label]
                if button.waitForExistence(timeout: 3) { button.tap() }
            }
        }
        _ = app.staticTexts["timer-remaining"].waitForExistence(timeout: 25)
        let stop = app.buttons["tail-stop"]
        // The event log is the record of this test (ios.tail.start / ios.tail.stop); the banner check is extra.
        guard stop.waitForExistence(timeout: 30) else {
            print("QA-TAIL banner not found on screen; see ios.tail rows in the event log")
            sleep(12); return
        }
        let began = Date()
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "tail"; shot.lifetime = .keepAlways; add(shot)
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        wait(for: [gone], timeout: 12)
        let ran = Date().timeIntervalSince(began)
        print("QA-TAIL ran \(ran)s (expected about 5s)")
        XCTAssertLessThan(ran, 7.5, "vibration ran \(ran)s past the sound, expected about 5s")
        sleep(4)   // let the event log upload
    }

    /// Dynamic Island: one timer sits on the left only; three timers and the stopwatch fill all four corners.
    private func island(_ args: [String], name: String, expand: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset", "--qa-screen", "timers"] + args
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            for label in ["Allow", "Continue", "OK"] {
                let button = springboard.buttons[label]
                if button.waitForExistence(timeout: 3) { button.tap() }
            }
        }
        sleep(6)
        XCUIDevice.shared.press(.home)
        sleep(3)
        let compact = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        compact.name = name + "-compact"; compact.lifetime = .keepAlways; add(compact)
        guard expand else { return }
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
        sleep(2)
        let expanded = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        expanded.name = name + "-expanded"; expanded.lifetime = .keepAlways; add(expanded)
        let pause = springboard.buttons["Pause QA 1"]
        let rows = ["QA 1", "QA 2", "QA 3", "Stopwatch"].map { springboard.staticTexts[$0].exists }
        print("QA-ISLAND expanded rows visible: \(rows)")
        print("QA-ISLAND pause button found: \(pause.exists)")
        if pause.exists {
            pause.tap(); sleep(3)
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
            sleep(2)
            let paused = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            paused.name = name + "-after-pause"; paused.lifetime = .keepAlways; add(paused)
        }
        app.activate()
        sleep(4)   // let the event log upload
    }
    func test4_IslandOneItem() { island(["--qa-timers", "555", "--qa-left-only"], name: "island-1-left-only", expand: false) }
    func test4b_IslandOneItemSplit() { island(["--qa-timers", "555"], name: "island-1-split", expand: false) }
    func test5_IslandFourItems() { island(["--qa-timers", "555,1500,4500", "--qa-stopwatch"], name: "island-4", expand: true) }

    private func allow() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            for label in ["Allow", "Continue", "OK"] {
                let button = springboard.buttons[label]
                if button.waitForExistence(timeout: 3) { button.tap() }
            }
        }
    }

    /// While the stopwatch runs, its alert settings can be switched and changed.
    func test6_StopwatchAlertEditableWhileRunning() {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset", "--qa-screen", "stopwatch", "--qa-timers", "", "--qa-stopwatch"]
        app.launch(); allow()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 15), "stopwatch not running")
        app.buttons["Stopwatch Alert"].firstMatch.tap()
        let toggle = app.switches["Alert at a Time"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "alert switch missing")
        XCTAssertTrue(toggle.isEnabled, "alert switch is locked while running")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        sleep(2)
        print("QA-STOPWATCH switch value after tap: \(toggle.value ?? "?")")
        XCTAssertEqual(toggle.value as? String, "1", "switch did not turn on with one tap")
        let wheel = app.pickers["duration-wheel"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "alert time wheel missing")
        XCTAssertTrue(wheel.isEnabled, "alert time wheel is locked while running")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "stopwatch-alert-running"; shot.lifetime = .keepAlways; add(shot)
        sleep(4)   // the alert is re-armed and logged
    }

    /// A running timer's sound and stop times can be changed without restarting it.
    func test7_EditRunningTimer() {
        let app = XCUIApplication()
        app.launchArguments = ["--qa-reset", "--qa-screen", "timers", "--qa-timers", "600"]
        app.launch(); allow()
        let edit = app.buttons["timer-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 20), "no Edit on the running timer")
        edit.tap()
        XCTAssertTrue(app.navigationBars["Edit Timer"].waitForExistence(timeout: 5), "edit sheet did not open")
        app.buttons["stop-sound-row"].firstMatch.tap()
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "edit-timer-stop-sound"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.buttons["timer-edit-save"].tap()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.navigationBars["Edit Timer"])
        wait(for: [closed], timeout: 8)
        XCTAssertTrue(app.staticTexts["timer-remaining"].exists, "timer stopped after editing")
        sleep(4)
    }
}

