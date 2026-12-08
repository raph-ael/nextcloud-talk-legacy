import XCTest

/// Online dot, status message and "Als ungelesen markieren" (docs/status.md) against the demo
/// server. Skipped unless `TALK_DEMO=1`. Screenshots are attachments named after the scene.
final class StatusTests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment

    override func setUpWithError() throws {
        try XCTSkipUnless(env["TALK_DEMO"] == "1", "needs the demo server (TALK_DEMO=1)")
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-notifications.asked.start", "YES"]
        for key in ["TALK_DEV_SERVER", "TALK_DEV_USER", "TALK_DEV_PASS"] {
            if let v = env[key] { app.launchEnvironment[key] = v }
        }
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func launch() {
        app.launch()
        XCTAssertTrue(app.buttons["new-message"].waitForExistence(timeout: 30), "no chat list")
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func room(_ name: String) -> XCUIElement { app.buttons["room:\(name)"].firstMatch }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func until(_ e: XCUIElement, _ format: String, _ message: String, timeout: TimeInterval = 15) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, "\(message): '\(e.exists ? "\(e.label) | \(e.value ?? "")" : "-")'")
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
    }

    /// A test hook of the demo server; without a body a GET.
    @discardableResult
    private func demo(_ path: String, _ body: String? = nil) -> String {
        var req = URLRequest(url: URL(string: "\(env["TALK_DEV_SERVER"] ?? "")/demo/\(path)")!)
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(body.utf8)
        }
        var text = ""
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: req) { data, response, _ in
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode ?? 0, 200, path)
            text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return text
    }

    private var heartbeats: Int { demo("heartbeats").components(separatedBy: "\"online\"").count - 1 }

    func testSigns() {
        demo("person", "user=lena&status=online&icon=🏡&message=Homeoffice")
        launch()
        until(room("Lena Hoffmann"), "label CONTAINS 'Online'", "no sign")
        until(room("Tobias Krüger"), "label CONTAINS 'Abwesend'", "not away")
        XCTAssertFalse(room("Hilde Lange").label.contains("Online"))
        demo("person", "user=paul&status=busy")
        demo("person", "user=hilde&status=dnd")
        for _ in 0..<3 where !(room("Paul Lange").exists && room("Paul Lange").isHittable) { app.swipeUp() }
        until(room("Paul Lange"), "label CONTAINS 'Beschäftigt'", "not busy", timeout: 40)
        until(room("Hilde Lange"), "label CONTAINS 'Nicht stören'", "no moon", timeout: 40)
        shot("status-liste-hell")
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("status-liste-dunkel")

        for _ in 0..<3 where !(room("Lena Hoffmann").exists && room("Lena Hoffmann").isHittable) { app.swipeDown() }
        room("Lena Hoffmann").tap()
        until(any("chat-title"), "value == 'Lena Hoffmann, Online · 🏡 Homeoffice'", "head")
        shot("status-chat-dunkel")
        XCUIDevice.shared.appearance = .light
        sleep(2)
        shot("status-chat-hell")
        any("chat-title").tap()
        until(any("chat-info-status"), "label == 'Online · 🏡 Homeoffice'", "info")
        shot("status-chat-info")
        back()
        back()

        for _ in 0..<3 where !(room("Sommerfest").exists && room("Sommerfest").isHittable) { app.swipeUp() }
        room("Sommerfest").tap()
        any("chat-title").tap()
        let jonas = any("member:Jonas Richter")
        for _ in 0..<4 where !(jonas.exists && jonas.isHittable) { app.swipeUp() }
        until(jonas, "value == 'Beschäftigt · 📅 In einer Besprechung'", "member")
        XCTAssertEqual(any("member:self").value as? String ?? "", "")
        shot("status-mitglieder")
        back()
        back()

        app.buttons["new-message"].tap()
        until(any("contact:Jonas Richter"), "label CONTAINS 'In einer Besprechung'", "contact")
        shot("status-kontakte")
    }

    private func openPage() {
        app.buttons["settings"].tap()
        let row = app.buttons["settings:Status"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Status"].waitForExistence(timeout: 5))
        XCTAssertTrue(any("status-preset:Frei für Chats").waitForExistence(timeout: 10), "no suggestions")
    }

    private var save: XCUIElement { app.buttons["status-save"] }
    private var field: XCUIElement { app.textFields["status-text"] }
    private var end: XCUIElement { any("status-end") }
    private var offline: XCUIElement { app.switches["status-invisible"].firstMatch }

    private func reveal(_ e: XCUIElement) {
        for _ in 0..<4 where !(e.exists && e.isHittable) { app.swipeUp() }
    }

    private func saved(_ text: String) {
        XCTAssertTrue(save.isEnabled, "cannot save")
        save.tap()
        until(any(text), "exists == true", "toast")
        until(save, "isEnabled == false", "still changed")
    }

    func testPage() {
        demo("status", "status=online")
        launch()
        openPage()
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(end.exists)
        shot("status-seite-leer")
        // A suggestion fills in and does not save.
        any("status-preset:Bin gleich zurück").tap()
        XCTAssertEqual(field.value as? String, "Bin gleich zurück")
        XCTAssertTrue(app.buttons["Emoji ⏳ ändern"].exists)
        reveal(end)
        XCTAssertTrue("\(end.label) \(end.value ?? "")".contains("Nach 15 Minuten"), "end of the suggestion")
        shot("status-seite-vorschlag")
        saved("Status gespeichert")
        until(end, "label CONTAINS 'Um ' OR value CONTAINS 'Um '", "end not kept")
        end.tap()
        XCTAssertTrue(app.buttons["Am Ende der Woche"].waitForExistence(timeout: 5))
        sleep(1)
        shot("status-seite-ende")
        app.buttons["Am Ende der Woche"].tap()
        saved("Status gespeichert")
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("status-seite-dunkel")
        XCUIDevice.shared.appearance = .light
        back()
        until(app.buttons["settings:Status"], "label == 'Status, ⏳ Bin gleich zurück'", "row")
        shot("status-einstellungen")
        app.buttons["settings:Status"].tap()

        // Other text, at most 80 characters, and another emoji.
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.buttons["status-clear"].tap()
        XCTAssertFalse(app.buttons["status-clear"].exists)
        field.tap()
        field.typeText(String(repeating: "Lange Meldung ", count: 6))
        XCTAssertEqual((field.value as? String)?.count, 80)
        XCTAssertEqual(any("status-left").label, "Noch 0 Zeichen")
        shot("status-seite-lang")
        app.buttons["status-emoji"].tap()
        sleep(2)
        shot("status-emoji")
        app.typeText("🌻")
        XCTAssertTrue(app.buttons["Emoji 🌻 ändern"].waitForExistence(timeout: 5), "emoji not taken")
        app.buttons["status-clear"].tap()
        saved("Status gelöscht")

        // "Als offline anzeigen", also told on the page "Nicht stören".
        reveal(offline)
        offline.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        until(offline, "value == '1'", "not invisible")
        shot("status-offline")
        back()
        until(app.buttons["settings:Status"], "label == 'Status, Offline angezeigt'", "row invisible")
        app.buttons["settings:Nicht stören"].tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '„Als offline anzeigen“ endet damit.'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "no note")

        // With "Nicht stören" for an hour the message ends with it.
        app.buttons["dnd-1h"].tap()
        until(any("dnd-state"), "label CONTAINS 'ist an'", "dnd")
        back()
        app.buttons["settings:Status"].tap()
        XCTAssertTrue(any("status-preset:Frei für Chats").waitForExistence(timeout: 10))
        any("status-preset:Frei für Chats").tap()
        until(any("status-hint"), "label == 'Die Meldung wird gelöscht, wenn „Nicht stören“ endet.'", "hint")
        XCTAssertFalse(end.exists)
        saved("Status gespeichert")
        shot("status-nicht-stoeren")
        app.buttons["status-clear"].tap()
        saved("Status gelöscht")
        back()
        until(app.buttons["settings:Nicht stören"], "label BEGINSWITH 'Nicht stören, bis '", "dnd lost with the message")
        back()

        // Set by the working hours, then stuck on "Beschäftigt": both come with the next full list.
        demo("status", "status=dnd&messageId=availability")
        app.buttons["settings"].tap()
        until(app.buttons["settings:Nicht stören"], "label == 'Nicht stören, bis zur arbeitszeit'", "hours", timeout: 90)
        app.buttons["settings:Status"].tap()
        XCTAssertTrue(any("status-preset:Frei für Chats").waitForExistence(timeout: 10))
        any("status-preset:Frei für Chats").tap()
        until(any("status-hint"), "label == 'Speichern beendet „Nicht stören“ bis zum nächsten Feierabend.'", "hint of the hours")
        app.buttons["status-clear"].tap()
        demo("status", "status=busy")
        reveal(offline)
        until(app.buttons["status-reset"], "exists == true", "not stuck", timeout: 90)
        reveal(offline)
        shot("status-fest")
        app.buttons["status-reset"].tap()
        until(app.buttons["status-reset"], "exists == false", "still stuck")
    }

    /// Both ways (menu and swipe), below a message of the other and below an own one.
    func testMarkUnread() {
        launch()
        let line = any("unread-line")
        for (name, swipe) in [("Tobias Krüger", false), ("Paul Lange", true)] {
            let row = room(name)
            for _ in 0..<3 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertFalse(row.label.contains("Als ungelesen markiert"))
            if swipe {
                row.swipeRight(velocity: .slow)
                XCTAssertTrue(app.buttons["swipe-read"].waitForExistence(timeout: 5), "no swipe actions")
                XCTAssertTrue(app.buttons["swipe-favorite"].exists)
                XCTAssertEqual(app.buttons["swipe-read"].label, "Als ungelesen markieren")
                shot("ungelesen-wischen")
                app.buttons["swipe-read"].tap()
            } else {
                row.press(forDuration: 3)
                XCTAssertTrue(app.buttons["Als ungelesen markieren"].waitForExistence(timeout: 10), "no menu")
                sleep(1)
                shot("ungelesen-menue")
                app.buttons["Als ungelesen markieren"].tap()
            }
            until(row, "label CONTAINS 'Als ungelesen markiert'", "no circle")
            sleep(12) // the next list from the server
            XCTAssertTrue(row.label.contains("Als ungelesen markiert"), "circle gone with the list: \(row.label)")
            shot(swipe ? "ungelesen-eigene" : "ungelesen-fremde")
            row.tap()
            XCTAssertTrue(app.collectionViews["messages"].firstMatch.waitForExistence(timeout: 10))
            sleep(3)
            XCTAssertFalse(line.exists, "unread line")
            XCTAssertFalse(app.buttons["jump-to-bottom"].exists)
            back()
            until(row, "NOT (label CONTAINS 'Als ungelesen markiert')", "not read after opening")
        }

        // Unread, then read again by swiping; the favourite the same way, there and back.
        let row = room("Sophie Neumann")
        for text in ["Als ungelesen markieren", "Als gelesen markieren"] {
            row.swipeRight(velocity: .slow)
            XCTAssertTrue(app.buttons["swipe-read"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["swipe-read"].label, text)
            app.buttons["swipe-read"].tap()
            sleep(2)
        }
        XCTAssertFalse(row.label.contains("Als ungelesen markiert"))
        for text in ["Zu Favoriten hinzufügen", "Aus Favoriten entfernen"] {
            for _ in 0..<3 where !(row.exists && row.isHittable) { app.swipeDown() }
            row.swipeRight(velocity: .slow)
            XCTAssertTrue(app.buttons["swipe-favorite"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["swipe-favorite"].label, text)
            app.buttons["swipe-favorite"].tap()
            sleep(2)
            shot("favorit-\(text.prefix(3))")
            for _ in 0..<3 where !(row.exists && row.isHittable) { app.swipeUp() }
        }
    }

    /// Online is told when the app comes to the front, at once and only then.
    func testHeartbeats() {
        demo("status", "status=online")
        let before = heartbeats
        launch()
        sleep(5)
        XCTAssertEqual(heartbeats, before + 1, "start")
        XCUIDevice.shared.press(.home)
        sleep(8)
        XCTAssertEqual(heartbeats, before + 1, "in the background")
        app.activate()
        XCTAssertTrue(app.buttons["new-message"].waitForExistence(timeout: 10))
        sleep(5)
        XCTAssertEqual(heartbeats, before + 2, "back in front")
    }
}
