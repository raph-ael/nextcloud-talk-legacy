import XCTest

/// Transcripts in the bubble (docs/transcripts.md) and recorded calls (docs/calls.md "Nach dem
/// Anruf", "Anruf im Chat") against the demo server. Skipped unless `TALK_DEMO=1`. Pictures
/// are attachments named after the scene; light and dark.
final class CallCardTests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment
    private var list: XCUIElement { app.collectionViews["messages"].firstMatch }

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

    private func shot(_ name: String, dark: Bool = false) {
        for look in dark ? [XCUIDevice.Appearance.light, .dark] : [.light] {
            XCUIDevice.shared.appearance = look
            if dark { sleep(1) }
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = look == .dark ? "\(name)-dunkel" : name
            a.lifetime = .keepAlways
            add(a)
        }
        XCUIDevice.shared.appearance = .light
    }

    private func post(_ path: String, _ body: String) {
        var req = URLRequest(url: URL(string: "\(env["TALK_DEV_SERVER"] ?? "")/demo/\(path)")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(body.utf8)
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: req) { _, response, _ in
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode ?? 0, 201, path)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func appears(_ e: XCUIElement, _ message: String, timeout: TimeInterval = 15) {
        XCTAssertTrue(e.waitForExistence(timeout: timeout), message)
    }

    private func gone(_ e: XCUIElement, _ message: String, timeout: TimeInterval = 15) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, message)
    }

    private func open(_ room: String) {
        let row = app.buttons["room:\(room)"].firstMatch
        appears(row, "\(room) not listed", timeout: 30)
        row.tap()
        appears(list, "chat not open")
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        appears(app.buttons["new-message"], "no chat list")
    }

    func testTranscripts() {
        for bot in ["short", "long", "fail"] { post("voice", "token=lena&bot=\(bot)") }
        app.launch()
        open("Lena Hoffmann")
        appears(text("Bin gleich da"), "no short text")
        appears(text("Treffen am Donnerstag"), "no summary")
        appears(text("konnte nicht transkribiert"), "no failure")
        XCTAssertFalse(text("Zusammenfassung").exists, "the bot's message is shown")
        XCTAssertEqual(any("unread-line").label, "3 ungelesene Nachrichten")
        sleep(1)
        shot("transkripte", dark: true)

        // The whole text opens below the player, which stays where it is.
        let more = any("transcript-more")
        let summary = text("Treffen am Donnerstag")
        let top = summary.frame.minY
        more.tap()
        appears(text("Hallo zusammen"), "no whole text", timeout: 5)
        XCTAssertEqual(more.label, "Weniger")
        XCTAssertEqual(summary.frame.minY, top, accuracy: 3, "the bubble jumped")
        shot("transkript-ganz")
        more.tap()
        gone(text("Hallo zusammen"), "still whole", timeout: 5)

        summary.press(forDuration: 3)
        appears(app.buttons["menu:copy-transcript"], "no copy", timeout: 5)
        shot("transkript-menue")
        app.buttons["menu:copy-transcript"].tap()

        // Without a bot: the server's own speech recognition.
        post("voice", "token=lena&bot=none")
        let voices = app.descendants(matching: .any).matching(identifier: "voice-bubble")
        let last = voices.element(boundBy: voices.count - 1)
        sleep(4)
        if any("jump-to-bottom").exists { any("jump-to-bottom").tap(); sleep(1) }
        // The newest message is the lowest one.
        let lowest = voices.allElementsBoundByIndex.max { $0.frame.maxY < $1.frame.maxY } ?? last
        lowest.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.95)).press(forDuration: 3)
        let transcribe = app.buttons["menu:transcribe"]
        appears(transcribe, "no Transkribieren", timeout: 5)
        transcribe.tap()
        appears(text("Hallo zusammen"), "no text of the server", timeout: 30)
        sleep(1)
        shot("transkribiert")
    }

    func testPrivateRecordingIsShared() {
        post("call", "token=paul")
        app.launch()
        let row = app.buttons["room:Paul Lange"].firstMatch
        appears(row, "no chat", timeout: 30)
        let ready = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Aufnahme bereit'"), evaluatedWith: row)], timeout: 20)
        XCTAssertEqual(ready, .completed, row.label)
        shot("liste-aufnahme-bereit", dark: true)
        open("Paul Lange")
        appears(any("recording-card"), "no card")
        sleep(1)
        shot("aufnahme-privat", dark: true)
        any("recording-texts").tap()
        appears(any("text:Transkript"), "no page")
        shot("anruf-seite-privat")
        app.buttons["call-page-close"].tap()
        app.buttons["recording-share"].tap()
        gone(any("recording-card"), "card still there", timeout: 30)
        appears(any("call-card"), "no call card", timeout: 30)
        appears(any("call-card-summary"), "no summary on the card")
        sleep(2)
        shot("anruf-karte", dark: true)
        any("call-card-summary").tap()
        appears(any("text:Zusammenfassung"), "no page")
        any("copy:Zusammenfassung").tap()
        shot("anruf-seite", dark: true)
        XCTAssertEqual(any("copy:Zusammenfassung").label, "Kopiert")
        app.buttons["call-page-close"].tap()
        sleep(1)

        // Taking it back.
        any("call-card-summary").press(forDuration: 3)
        appears(app.buttons["menu:delete"], "no menu", timeout: 5)
        XCTAssertFalse(app.buttons["menu:copy"].exists)
        XCTAssertFalse(app.buttons["menu:reply"].exists)
        shot("anruf-karte-menue")
        app.buttons["menu:delete"].tap()
        appears(text("Was du von diesem Anruf"), "no question", timeout: 5)
        shot("anruf-karte-loeschen")
        app.buttons["Löschen"].firstMatch.tap()
        gone(any("call-card-summary"), "card still there", timeout: 20)
        sleep(1)
        shot("anruf-karte-geloescht")
    }

    func testGroupWithBotAndKeep() {
        post("call", "token=sommerfest&bot=1")
        post("call", "token=sommerfest&seconds=600")
        app.launch()
        open("Sommerfest")
        appears(any("recording-card"), "no card")
        appears(any("recordings-more"), "no second one")
        appears(any("call-card"), "no call card")
        sleep(2)
        shot("gruppe-mit-bot")
        any("recordings-more").tap()
        sleep(1)
        shot("gruppe-alle-aufnahmen")
        any("recordings-more").tap()
        app.buttons["recording-keep"].firstMatch.tap()
        appears(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Du findest die Aufnahme'")).firstMatch, "no toast", timeout: 8)
        shot("aufnahme-behalten")
        gone(any("recordings-more"), "still two")
        back()
        shot("liste-danach")
    }

    /// With the keyboard up, the cards leave room for the chat.
    func testKeyboardLeavesRoom() {
        post("call", "token=hilde")
        post("call", "token=hilde&seconds=600")
        app.launch()
        open("Hilde Lange")
        appears(any("recordings-more"), "no second one")
        // All of them first: with the keyboard up the link may be scrolled away.
        any("recordings-more").tap()
        XCTAssertEqual(app.buttons.matching(identifier: "recording-share").count, 2, "not both")
        any("composer").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "no keyboard")
        sleep(1)
        shot("tastatur-alle-\(Int(list.frame.height))")
        XCTAssertGreaterThan(list.frame.height, 120, "no room for a message")
    }
}
