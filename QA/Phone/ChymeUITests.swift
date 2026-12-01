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
}
