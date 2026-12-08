import XCTest

/// The media overview of a chat (docs/media.md) against the demo server. Skipped unless
/// `TALK_DEMO=1`. Pictures are attachments named after the scene; light and dark.
final class MediaOverviewTests: XCTestCase {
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

    private func send(_ method: String, _ path: String, _ body: Data, form: Bool = false) -> Data {
        var req = URLRequest(url: URL(string: "\(env["TALK_DEV_SERVER"] ?? "")\(path)")!)
        req.httpMethod = method
        req.setValue("Basic " + Data("mira:demo".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        req.setValue("true", forHTTPHeaderField: "OCS-APIRequest")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if form { req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type") }
        if method != "GET" { req.httpBody = body }
        var out = Data()
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: req) { data, response, _ in
            XCTAssertLessThan((response as? HTTPURLResponse)?.statusCode ?? 999, 300, path)
            out = data ?? Data()
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return out
    }

    /// A file of ours in the chat.
    private func share(_ name: String, _ data: Data, in token: String, caption: String = "") {
        let path = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        _ = send("PUT", "/remote.php/dav/files/mira/Talk/\(path)", data)
        let meta = caption.isEmpty ? "{}" : "{\"caption\":\"\(caption)\"}"
        let body = "shareType=10&shareWith=\(token)&path=Talk/\(path)&talkMetaData=\(meta.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)"
        _ = send("POST", "/ocs/v2.php/apps/files_sharing/api/v1/shares", Data(body.utf8), form: true)
    }

    private func picture(_ n: Int) -> Data {
        let size = CGSize(width: n % 3 == 0 ? 900 : 600, height: n % 3 == 1 ? 900 : 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { c in
            UIColor(hue: CGFloat(n % 12) / 12, saturation: 0.5, brightness: 0.85, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            ("\(n)" as NSString).draw(at: CGPoint(x: size.width / 2 - 90, y: size.height / 2 - 100),
                                     withAttributes: [.font: UIFont.boldSystemFont(ofSize: 160), .foregroundColor: UIColor.white])
        }
    }

    private func tab(_ name: String) {
        let t = app.buttons["media-tab:\(name)"]
        appears(t, "no tab \(name)")
        t.tap()
        sleep(2)
    }

    private func row(_ part: String) -> XCUIElement {
        app.buttons.matching(identifier: "media-row").matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func tile(_ part: String) -> XCUIElement {
        app.buttons.matching(identifier: "media-tile").matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func menu(_ e: XCUIElement, _ entry: String, _ name: String? = nil) {
        e.press(forDuration: 1.2)
        let b = app.buttons[entry].firstMatch
        appears(b, "no entry \(entry)", timeout: 5)
        sleep(1)
        if let name { shot(name) }
        b.tap()
        sleep(1)
    }

    func testTabs() {
        for n in 1...8 { share("Bild \(n).jpg", picture(n), in: "lena") }
        share("Garten.mp4", Data("kein Film".utf8), in: "lena")
        share("Einkauf.txt", Data("Brot, Milch, Äpfel".utf8), in: "lena", caption: "Bitte kurz ansehen")
        share("Protokoll.docx", Data("kein Dokument".utf8), in: "lena")
        post("voice", "token=lena&bot=long")
        post("incoming", "token=lena&text=Schau%20mal%3A%20https%3A%2F%2Fwww.example.org%2Fgarten%2Fplan%20passt%20das%3F")
        post("call", "token=lena")
        app.launch()
        open("Lena Hoffmann")
        appears(any("recording-keep"), "no private recording")
        any("recording-keep").tap()
        appears(app.staticTexts["Du findest die Aufnahme in der Chat-Info bei den Medien unter „Aufnahmen“."], "no hint", timeout: 5)
        shot("hinweis-behalten")

        any("chat-title").tap()
        appears(any("chat-info-name"), "no info page")
        appears(tile("Garten.mp4"), "no newest media")
        sleep(2)
        shot("chat-info", dark: true)
        any("notifications").tap()
        appears(app.buttons["Alle Nachrichten"], "no choices", timeout: 5)
        XCTAssertFalse(app.buttons["Nur Erwähnungen"].exists, "mentions offered in a 1:1 chat")
        app.buttons["Alle Nachrichten"].firstMatch.tap()
        sleep(1)

        any("media-all").tap()
        appears(app.buttons["media-tab:Aufnahmen"], "no recordings tab")
        appears(tile("Bild 1.jpg"), "no pictures")
        XCTAssertTrue(app.staticTexts["Heute"].exists, "no heading")
        sleep(2)
        shot("medien", dark: true)

        // Full screen: swipe through the pictures, down closes.
        tile("Bild 5.jpg").tap()
        let shown = app.images.matching(identifier: "viewer-image")
        appears(shown.matching(NSPredicate(format: "label == 'Bild 5.jpg'")).firstMatch, "viewer not open", timeout: 5)
        sleep(1)
        shot("vollbild")
        app.swipeLeft()
        sleep(2)
        let next = shown.matching(NSPredicate(format: "label == 'Bild 4.jpg'")).firstMatch
        XCTAssertTrue(next.exists && next.isHittable, "no next picture")
        next.doubleTap()
        sleep(1)
        shot("vollbild-zoom")
        next.doubleTap()
        sleep(1)
        app.swipeRight()
        sleep(1)
        shot("vollbild-zurueck")
        app.swipeDown()
        gone(any("viewer-close"), "viewer still open", timeout: 5)

        tab("Dateien")
        appears(row("Einkauf.txt"), "no file")
        XCTAssertTrue(row("Einkauf.txt").label.contains("Bitte kurz ansehen"), row("Einkauf.txt").label)
        XCTAssertFalse(row("Recording").exists, "files of a recording listed twice")
        shot("dateien", dark: true)
        row("Einkauf.txt").tap()
        sleep(8)
        shot("datei-offen")
        XCTAssertTrue(app.otherElements["QLPreviewControllerView"].exists
            || app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS 'Einkauf' OR label CONTAINS 'Einkauf'")).firstMatch.exists, "file not opened")
        let close = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"].firstMatch
        for _ in 0..<5 where close.exists { close.tap(); sleep(3) }
        XCTAssertTrue(row("Einkauf.txt").isHittable, "overview not back after the file")
        menu(row("Einkauf.txt"), "Teilen", "dateien-menue")
        sleep(10)
        shot("teilen")
        XCTAssertTrue(app.otherElements["ActivityListView"].exists || app.collectionViews.cells["Kopieren"].exists, "no share sheet")
        // The simulator's sheet cannot be closed reliably: from here on a fresh start.
        app.terminate()
        app.launch()
        open("Lena Hoffmann")
        any("chat-title").tap()
        appears(any("media-all"), "no info page")
        any("media-all").tap()
        tab("Dateien")
        menu(row("Protokoll.docx"), "Löschen")
        appears(app.staticTexts["Nachricht löschen?"], "no question", timeout: 5)
        app.buttons["Löschen"].firstMatch.tap()
        gone(row("Protokoll.docx"), "still listed")

        tab("Audio")
        appears(any("voice-bubble"), "no voice message")
        sleep(1)
        shot("audio", dark: true)
        appears(text("Hallo zusammen"), "no transcript")
        app.buttons["Abspielen"].firstMatch.tap()
        appears(app.buttons["Pause"].firstMatch, "does not play", timeout: 5)

        tab("Links")
        appears(row("example.org/garten/plan"), "no link")
        shot("links", dark: true)
        menu(row("example.org/garten/plan"), "Link kopieren", "links-menue")

        tab("Aufnahmen")
        appears(row("Nur du"), "no own recording")
        appears(row("Planung des Sommerfests"), "no summary line")
        shot("aufnahmen", dark: true)
        row("Nur du").tap()
        appears(any("call-page-share"), "no share button")
        appears(text("Jonas fragt nach dem Anhänger"), "no summary")
        sleep(1)
        shot("aufnahme-seite", dark: true)
        any("call-page-share").tap()
        gone(any("call-page-close"), "page still open")
        appears(row("Von dir geteilt"), "not shared")
        shot("aufnahme-geteilt")

        // Overview, info, chat: one step back each; then from an entry straight into the chat.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        appears(any("chat-info-name"), "not back on the info page", timeout: 5)
        any("media-all").tap()
        appears(tile("Bild 2.jpg"), "overview not open again")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        appears(any("chat-info-name"), "back gesture", timeout: 5)
        any("media-all").tap()
        appears(tile("Bild 1.jpg"), "overview not open a third time")
        menu(tile("Bild 1.jpg"), "Im Chat anzeigen", "medien-menue")
        appears(any("composer"), "chat not shown", timeout: 5)
        sleep(2)
        shot("im-chat")
        back()
    }

    /// From the chat list, with more than one page, in a group, and with nothing to show.
    func testPagesGroupAndEmpty() {
        for n in 1...120 { share("Foto \(n).jpg", picture(n), in: "garten") }
        app.launch()
        let garden = app.buttons["room:Gartenprojekt"].firstMatch
        appears(garden, "no group", timeout: 30)
        menu(garden, "Gruppeneinstellungen")
        appears(any("media-all"), "no media in the group settings")
        sleep(2)
        shot("gruppe")
        any("media-all").tap()
        appears(tile("Foto 120.jpg"), "no pictures")
        XCTAssertFalse(app.buttons["media-tab:Aufnahmen"].exists, "recordings tab without one")
        let first = app.buttons.matching(identifier: "media-tile").matching(NSPredicate(format: "label == 'Bild Foto 1.jpg'")).firstMatch
        for _ in 0..<20 where !(first.exists && first.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(first.exists, "the last page did not come")
        sleep(1)
        shot("medien-ende")
        menu(first, "Im Chat anzeigen")
        appears(any("composer"), "chat not shown", timeout: 10)
        sleep(2)
        shot("im-chat-alt")
        back()

        let tobias = app.buttons["room:Tobias Krüger"].firstMatch
        appears(tobias, "no Tobias")
        menu(tobias, "Chat-Info")
        any("media-all").tap()
        for (name, empty) in [("Medien", "Keine Bilder oder Videos"), ("Dateien", "Keine Dateien"),
                              ("Audio", "Keine Sprachnachrichten oder Audiodateien"), ("Links", "Keine Links")] {
            tab(name)
            appears(app.staticTexts[empty], empty, timeout: 5)
        }
        shot("leer")
    }

    /// The voice message behind a transcript goes: its texts come back, but are not new.
    func testReturnedTextsAreNotUnread() throws {
        post("voice", "token=paul&bot=long")
        app.launch()
        open("Paul Lange")
        appears(text("Treffen am Donnerstag"), "no transcript")
        let line = any("unread-line")
        appears(line, "no line", timeout: 5)
        XCTAssertEqual(line.label, "1 ungelesene Nachricht")
        XCUIDevice.shared.press(.home)
        sleep(2)
        post("incoming", "token=paul&text=Bis%20gleich")
        app.activate()
        appears(text("Bis gleich"), "no new message")
        let before = line.exists ? line.label : ""
        let list = try JSONSerialization.jsonObject(with: send("GET", "/ocs/v2.php/apps/spreed/api/v1/chat/paul?lookIntoFuture=0&limit=20", Data())) as? [String: Any]
        let messages = (list?["ocs"] as? [String: Any])?["data"] as? [[String: Any]] ?? []
        let voice = try XCTUnwrap(messages.first { $0["messageType"] as? String == "voice-message" }?["id"] as? Int)
        _ = send("POST", "/demo/delete", Data("token=paul&id=\(voice)".utf8), form: true)
        appears(text("Hallo zusammen"), "the texts did not come back")
        sleep(1)
        shot("zurueckgekehrt")
        XCTAssertEqual(line.exists ? line.label : "", before, "returned texts count as unread")
    }
}
