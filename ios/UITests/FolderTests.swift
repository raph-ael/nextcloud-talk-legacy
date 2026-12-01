import XCTest

/// The row of folders above the chat list (docs/folders.md) against the demo server
/// (`cargo run -p talk-demo`, every login works, Mira's list): "Alle Chats", "Direktchats",
/// "Gruppen" and the two own folders "Familie & Freunde" and "Arbeit". Skipped unless
/// `TALK_DEMO=1`; the server URL comes in `TALK_DEV_SERVER`. Screenshots are attachments
/// named after the scene.
final class FolderTests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment

    override func setUpWithError() throws {
        try XCTSkipUnless(env["TALK_DEMO"] == "1", "needs the demo server (TALK_DEMO=1)")
        continueAfterFailure = false
        app = XCUIApplication()
        for key in ["TALK_DEV_SERVER", "TALK_DEV_USER", "TALK_DEV_PASS"] {
            if let v = env[key] { app.launchEnvironment[key] = v }
        }
        app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-notifications.asked.start", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 30), "no chat list")
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// A folder of the row, brought into view: the row scrolls sideways.
    private func folder(_ name: String) -> XCUIElement {
        let f = app.buttons["folder:\(name)"]
        let width = app.windows.firstMatch.frame.width
        func shown() -> Bool { f.frame.minX >= 0 && f.frame.maxX <= width }
        guard f.exists, !shown() else { return f }
        // Drag along the row at the height of its folders.
        let y = f.frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func drag(_ from: CGFloat, _ to: CGFloat) {
            origin.withOffset(CGVector(dx: width * from, dy: y))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: width * to, dy: y)))
            sleep(1)
        }
        for _ in 0..<3 where !shown() && f.frame.minX > 0 { drag(0.8, 0.3) }
        for _ in 0..<3 where !shown() && f.frame.minX < 0 { drag(0.3, 0.8) }
        return f
    }

    private func until(_ e: XCUIElement, _ format: String, timeout: TimeInterval = 15, _ message: String) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, message)
    }

    /// The folders of the row from the left.
    private func row() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder:'")).allElementsBoundByIndex
            .filter(\.exists)
            .sorted { $0.frame.minX < $1.frame.minX }
            .map { String($0.identifier.dropFirst("folder:".count)) }
    }

    /// Somebody writes in a chat of Mira's (`/demo/incoming`).
    private func incoming(_ token: String, _ text: String) {
        guard let server = env["TALK_DEV_SERVER"] else { XCTFail("no TALK_DEV_SERVER"); return }
        var req = URLRequest(url: URL(string: "\(server)/demo/incoming")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "token=\(token)&text=\(text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
        req.httpBody = Data(body.utf8)
        let done = expectation(description: "demo/incoming")
        URLSession.shared.dataTask(with: req) { _, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            XCTAssertTrue((200..<300).contains(status), "/demo/incoming: \(status)")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
    }

    /// Test points 1, 2, 3 (mention), 4, 8, 9 and the menu of a folder.
    func testFolderRow() {
        XCUIDevice.shared.appearance = .light
        let all = folder("Alle Chats")
        XCTAssertTrue(all.waitForExistence(timeout: 30), "no row of folders")
        XCTAssertTrue(all.isSelected, "Alle Chats not chosen at the start")
        XCTAssertEqual(row(), ["Alle Chats", "Direktchats", "Gruppen", "Familie & Freunde", "Arbeit"])
        XCTAssertTrue(all.label.hasPrefix("Alle Chats, Ordner, "), all.label)
        sleep(2)
        shot("01-leiste")

        // 1: the row stays put while the list scrolls (below the title, which shrinks first).
        app.swipeUp()
        sleep(1)
        let pinned = all.frame.minY
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(all.isHittable, "the row scrolled away")
        XCTAssertEqual(all.frame.minY, pinned, accuracy: 1, "the row moves with the list")
        let garden = app.buttons["room:Gartenprojekt"]
        XCTAssertTrue(!garden.exists || garden.frame.maxY <= all.frame.maxY, "the list did not scroll")
        shot("01b-gescrollt")
        // A tap on the chosen folder jumps up.
        all.tap()
        sleep(1)
        XCTAssertTrue(garden.waitForExistence(timeout: 3) && garden.frame.minY >= all.frame.maxY, "no jump to the top")

        // A folder shows only its chats; a tap on it again jumps up and changes nothing.
        folder("Gruppen").tap()
        until(folder("Gruppen"), "isSelected == true", "Gruppen not chosen")
        XCTAssertFalse(all.isSelected)
        XCTAssertTrue(app.buttons["room:Familie"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["room:Lena Hoffmann"].exists, "a 1:1 under Gruppen")
        shot("02-gruppen")
        folder("Direktchats").tap()
        until(folder("Direktchats"), "isSelected == true", "Direktchats not chosen")
        XCTAssertTrue(app.buttons["room:Lena Hoffmann"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["room:Familie"].exists, "a group under Direktchats")

        // 2: a message while another folder is chosen counts at "Alle Chats" and at every
        // folder with the chat, not at the others.
        folder("Arbeit").tap()
        until(folder("Arbeit"), "isSelected == true", "Arbeit not chosen")
        let work = folder("Arbeit").label
        let family = folder("Familie & Freunde")
        let allBefore = all.label
        let familyBefore = family.label
        incoming("familie", "Wer bringt den Kuchen?")
        until(all, "label != '\(allBefore)'", "Alle Chats does not count it")
        until(family, "label != '\(familyBefore)'", "Familie & Freunde does not count it")
        XCTAssertTrue(folder("Gruppen").label.contains("ungelesene"), folder("Gruppen").label)
        XCTAssertEqual(folder("Arbeit").label, work, "Arbeit counts a chat it does not hold")
        shot("03-zaehler")

        // 3: a mention shows "@" at the folder.
        incoming("familie", "@mira kommst du auch?")
        until(family, "label CONTAINS 'Erwähnung'", "no mention at the folder")
        until(all, "label CONTAINS 'Erwähnung'", "no mention at Alle Chats")
        sleep(1)
        shot("04-erwaehnung")

        // Menu of an own folder: "Alle als gelesen markieren" (9), "Ordner bearbeiten".
        family.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Alle als gelesen markieren"].waitForExistence(timeout: 5), "no folder menu")
        XCTAssertTrue(app.buttons["Ordner bearbeiten"].exists)
        XCTAssertFalse(app.buttons["Ordner-Einstellungen"].exists)
        shot("05-ordnermenue")
        app.buttons["Alle als gelesen markieren"].tap()
        until(family, "NOT (label CONTAINS 'ungelesene')", "still unread after reading the folder")
        XCTAssertFalse(family.label.contains("Erwähnung"))

        // Menu of a folder that fills itself: "Ordner-Einstellungen" opens the page.
        folder("Direktchats").press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Ordner-Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Ordner bearbeiten"].exists)
        app.buttons["Ordner-Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Chat-Ordner"].waitForExistence(timeout: 5), "page not opened")
        while !app.buttons["settings"].isHittable {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
        XCTAssertTrue(folder("Arbeit").isSelected, "the choice changed on the way")

        // 8: a search hides the row and looks in all chats, archived ones at the end.
        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("hof")
        XCTAssertTrue(app.buttons["room:Hofladen-Archiv"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["section:Archiviert"].exists, "no Archiviert")
        XCTAssertFalse(all.exists, "the row shows during a search")
        shot("06-suche")
        let cancel = app.buttons["Schließen"].exists ? app.buttons["Schließen"] : app.buttons["Abbrechen"]
        cancel.firstMatch.tap()
        XCTAssertTrue(all.waitForExistence(timeout: 5), "the row is not back")
        XCTAssertTrue(folder("Arbeit").isSelected)

        // 4: after a restart "Alle Chats" is chosen.
        app.terminate()
        app.launch()
        XCTAssertTrue(all.waitForExistence(timeout: 30))
        XCTAssertTrue(all.isSelected, "the choice was kept")
        XCTAssertFalse(folder("Arbeit").isSelected)

        // Dark, with many folders the row runs sideways.
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("07-dunkel")
        XCUIDevice.shared.appearance = .light
    }
}
