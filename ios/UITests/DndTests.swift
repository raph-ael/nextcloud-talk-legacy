import XCTest

/// "Nicht stören" (docs/do-not-disturb.md) against the demo server. Skipped unless
/// `TALK_DEMO=1`; with `TALK_DEV_SERVER_2` also the change of accounts while a time still
/// rests. Screenshots are attachments named after the scene.
final class DndTests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment
    private var avatar: XCUIElement { app.buttons["settings"] }

    override func setUpWithError() throws {
        try XCTSkipUnless(env["TALK_DEMO"] == "1", "needs the demo server (TALK_DEMO=1)")
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-notifications.asked.start", "YES"]
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func launch(_ keys: [String]) {
        for key in keys {
            if let v = env[key] { app.launchEnvironment[key] = v }
        }
        app.launch()
        XCTAssertTrue(avatar.waitForExistence(timeout: 30), "no chat list")
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func until(_ e: XCUIElement, _ format: String, _ message: String, timeout: TimeInterval = 10) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, "\(message): '\(e.exists ? e.label : "-")'")
    }

    /// The status as the server itself sets it (`/demo/status`).
    private func status(_ body: String) {
        var req = URLRequest(url: URL(string: "\(env["TALK_DEV_SERVER"] ?? "")/demo/status")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(body.utf8)
        let done = expectation(description: "status")
        URLSession.shared.dataTask(with: req) { _, response, _ in
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode ?? 0, 200, "demo/status")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
    }

    private func openPage() {
        let row = app.buttons["settings:Nicht stören"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Nicht stören"].waitForExistence(timeout: 5))
    }

    private var state: XCUIElement { app.descendants(matching: .any)["dnd-state"].firstMatch }
    private var hours: XCUIElement { app.switches["dnd-hours"].firstMatch }

    /// The switch inside the row: a tap on the text does not change it.
    private func flipHours() { hours.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }

    func testPageMoonAndException() {
        status("status=online")
        launch(["TALK_DEV_SERVER", "TALK_DEV_USER", "TALK_DEV_PASS"])
        avatar.tap()
        until(app.buttons["settings:Nicht stören"], "label == 'Nicht stören, aus'", "row")
        shot("dnd-einstellungen")
        openPage()
        XCTAssertFalse(app.buttons["dnd-off"].exists)
        app.buttons["dnd-1h"].tap()
        until(state, "label CONTAINS 'ist an' AND label CONTAINS 'Bis '", "one hour")
        app.buttons["dnd-open"].tap()
        until(state, "label == 'Nicht stören ist an'", "without an end")
        app.buttons["dnd-morning"].tap()
        until(state, "label CONTAINS '8:00'", "until the morning")

        until(hours, "isEnabled == true", "working hours not loaded")
        if hours.value as? String != "1" { flipHours() }
        let monday = app.buttons["dnd-day:MO"], saturday = app.buttons["dnd-day:SA"]
        for _ in 0..<3 where !(app.datePickers["dnd-to"].exists && app.datePickers["dnd-to"].isHittable) { app.swipeUp() }
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        XCTAssertTrue(monday.isSelected)
        let before = saturday.isSelected
        saturday.tap()
        sleep(2)
        shot("dnd-seite-hell")
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("dnd-seite-dunkel")
        for _ in 0..<3 { app.swipeDown() }
        shot("dnd-seite-oben-dunkel")
        XCUIDevice.shared.appearance = .light
        sleep(1)
        shot("dnd-seite-oben-hell")

        // Saved: the page opened again asks the server.
        back()
        openPage()
        until(hours, "isEnabled == true", "working hours not loaded again")
        XCTAssertEqual(hours.value as? String, "1")
        for _ in 0..<3 where !saturday.exists { app.swipeUp() }
        XCTAssertEqual(saturday.isSelected, !before, "day not saved")
        saturday.tap()
        sleep(2)
        for _ in 0..<3 { app.swipeDown() }
        back()
        back()

        // The moon, and the state changed elsewhere (at the latest with the next full list).
        until(avatar, "label ENDSWITH ', Nicht stören ist an'", "no moon")
        shot("dnd-mond-hell")
        status("status=online")
        until(avatar, "NOT (label CONTAINS 'Nicht stören')", "moon stays", timeout: 90)
        status("status=dnd&messageId=availability")
        until(avatar, "label ENDSWITH ', Nicht stören ist an'", "working hours", timeout: 90)
        avatar.tap()
        until(app.buttons["settings:Nicht stören"], "label == 'Nicht stören, bis zur arbeitszeit'", "row by the hours")
        shot("dnd-einstellungen-arbeitszeit")
        openPage()
        app.buttons["dnd-off"].tap()
        until(state, "label == 'Nicht stören ist aus'", "not off")
        back()
        back()

        // Exception in the chat menu: on, shown at the next opening, off again.
        let tick = app.buttons["Auch bei „Nicht stören“"]
        for on in [false, true] {
            app.buttons["room:Gartenprojekt"].firstMatch.press(forDuration: 3)
            XCTAssertTrue(app.buttons["Benachrichtigungen"].waitForExistence(timeout: 10), "no chat menu")
            app.buttons["Benachrichtigungen"].tap()
            XCTAssertTrue(tick.waitForExistence(timeout: 5), "no exception in the menu")
            XCTAssertEqual(tick.isSelected, on)
            if on { shot("dnd-ausnahme") }
            tick.tap()
            sleep(2)
        }
    }

    /// A time still resting when the account changes belongs to the account it was set for.
    func testTimeStaysWithItsAccount() throws {
        try XCTSkipUnless(!(env["TALK_DEV_SERVER_2"] ?? "").isEmpty, "needs two demo servers")
        launch(["TALK_DEV_SERVER", "TALK_DEV_USER", "TALK_DEV_PASS", "TALK_DEV_SERVER_2", "TALK_DEV_USER_2", "TALK_DEV_PASS_2"])
        avatar.tap()
        app.buttons["account-settings"].tap()
        let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'account:'")).firstMatch
        func time() -> String {
            openPage()
            until(hours, "isEnabled == true", "working hours not loaded")
            if hours.value as? String != "1" { flipHours() }
            let from = app.datePickers["dnd-from"]
            for _ in 0..<3 where !(from.exists && from.isHittable) { app.swipeUp() }
            return from.buttons.firstMatch.value as? String ?? from.buttons.firstMatch.label
        }
        // The second account first, as it must not change.
        other.tap()
        sleep(1)
        let second = time()
        back()
        other.tap()
        sleep(1)
        let first = time()
        app.datePickers["dnd-from"].buttons.firstMatch.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "no wheels")
        wheel.adjust(toPickerWheelValue: first.hasPrefix("07") ? "06" : "07")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        back()
        other.tap()
        sleep(3)
        XCTAssertEqual(time(), second, "time went to the other account")
        back()
        other.tap()
        sleep(1)
        XCTAssertNotEqual(time(), first, "time not saved")
    }
}
