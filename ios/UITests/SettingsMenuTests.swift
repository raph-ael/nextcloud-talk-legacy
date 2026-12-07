import XCTest

/// Settings, "Darstellung" and the chat menu (docs/settings.md) against the demo server
/// (`cargo run -p talk-demo`, every login works). Skipped unless `TALK_DEMO=1`; the server
/// URL comes in `TALK_DEV_SERVER`. Screenshots are attachments named after the scene.
final class SettingsMenuTests: XCTestCase {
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

    private func row(_ name: String) -> XCUIElement {
        let r = app.buttons["room:\(name)"].firstMatch
        // From the top (favorites move up), then down the list.
        if !(r.exists && r.isHittable) {
            for _ in 0..<3 { app.swipeDown() }
            sleep(1)
        }
        for _ in 0..<6 where !(r.exists && r.isHittable) {
            app.swipeUp()
            sleep(1)
        }
        XCTAssertTrue(r.waitForExistence(timeout: 5), "\(name) not listed")
        return r
    }

    private func menu(_ name: String) {
        // Long enough for a busy Mac: there a shorter one arrives as a tap.
        row(name).press(forDuration: 3)
        XCTAssertTrue(app.buttons["Benachrichtigungen"].waitForExistence(timeout: 5), "no chat menu for \(name)")
    }

    /// An entry of the open "Zu Ordner hinzufügen" submenu (the row has folders of that name).
    private func catItem(_ title: String) -> XCUIElement {
        app.collectionViews.containing(.button, identifier: "plus").firstMatch.buttons[title]
    }

    /// Taps outside an open context menu.
    private func closeMenu() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        sleep(1)
    }

    private func openAppearance() {
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        app.buttons["settings:Darstellung"].tap()
        XCTAssertTrue(app.navigationBars["Darstellung"].waitForExistence(timeout: 5))
    }

    private func backToList() {
        while !app.buttons["settings"].isHittable {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
    }

    func testSettingsAndAppearance() {
        XCUIDevice.shared.appearance = .light
        // Start page: profile, rows in order, "Abmelden" with its confirmation.
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        for title in ["Darstellung", "Benachrichtigungen", "Über Wolkenfunk"] {
            XCTAssertTrue(app.buttons["settings:\(title)"].exists, title)
        }
        XCTAssertTrue(app.staticTexts["Mira Lange"].waitForExistence(timeout: 5))
        sleep(2)
        shot("einstellungen")
        app.buttons["settings-logout"].tap()
        XCTAssertTrue(app.buttons["Abmelden"].firstMatch.waitForExistence(timeout: 3))
        app.alerts["Abmelden?"].buttons["Abbrechen"].tap()
        sleep(1)

        // Darstellung: design and accent apply at once.
        app.buttons["settings:Darstellung"].tap()
        XCTAssertTrue(app.staticTexts["Wie gefällt dir die neue Farbe?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Blau, ausgewählt"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'accent:'")).count, 10)
        shot("darstellung-hell")
        app.buttons["Dunkel"].tap()
        app.buttons["accent:gruen"].tap()
        XCTAssertTrue(app.buttons["Grün, ausgewählt"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Blau, ausgewählt"].exists)
        sleep(1)
        shot("darstellung-dunkel-gruen")

        // Kept after a restart.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 30))
        sleep(2)
        shot("chats-dunkel-gruen")
        openAppearance()
        XCTAssertTrue(app.buttons["Grün, ausgewählt"].exists, "accent not kept")
        XCTAssertTrue(app.buttons["Dunkel"].isSelected, "design not kept")

        // A sheet follows too: "Hell" over a dark system, then "System" while it is open.
        XCUIDevice.shared.appearance = .dark
        app.buttons["Hell"].tap()
        app.buttons["accent:violett"].tap()
        backToList()
        app.buttons["new-message"].tap()
        sleep(2)
        shot("sheet-hell-violett")
        app.swipeDown(velocity: .fast)
        sleep(1)
        openAppearance()
        app.buttons["System"].tap()
        backToList()
        app.buttons["new-message"].tap()
        sleep(2)
        shot("sheet-system-dunkel")
        XCUIDevice.shared.appearance = .light
        sleep(2)
        shot("sheet-system-hell")
        app.swipeDown(velocity: .fast)
        sleep(1)

        // Benachrichtigungen: opens the system page.
        app.buttons["settings"].tap()
        app.buttons["settings:Benachrichtigungen"].tap()
        XCTAssertTrue(app.staticTexts["Für einzelne Chats: Chat in der Liste lange gedrückt halten."].waitForExistence(timeout: 5))
        shot("benachrichtigungen")
        app.buttons["settings-system"].tap()
        let prefs = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(prefs.wait(for: .runningForeground, timeout: 10), "system settings not opened")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let back = app.navigationBars.buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        sleep(1)
        back.tap()
        XCTAssertTrue(app.buttons["settings:Über Wolkenfunk"].waitForExistence(timeout: 5))

        // Über Wolkenfunk.
        app.buttons["settings:Über Wolkenfunk"].tap()
        XCTAssertTrue(app.staticTexts["Lizenz: AGPL-3.0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).count > 0)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kern '")).count > 0)
        XCTAssertTrue(app.buttons["Webseite"].exists && app.buttons["Quellcode"].exists)
        shot("ueber")

        // Back to the defaults for later runs.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["settings:Darstellung"].tap()
        app.buttons["accent:blau"].tap()
        XCTAssertTrue(app.buttons["Blau, ausgewählt"].waitForExistence(timeout: 3))
        backToList()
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

    private func until(_ e: XCUIElement, _ format: String, timeout: TimeInterval = 10, _ message: String) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, message)
    }

    private func openFolders() {
        openAppearance()
        let entry = app.buttons["settings:Chat-Ordner"]
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(app.navigationBars["Chat-Ordner"].waitForExistence(timeout: 5), "no page Chat-Ordner")
    }

    /// A line of the page "Chat-Ordner", scrolled into view.
    private func line(_ id: String) -> XCUIElement {
        let e = app.descendants(matching: .any)[id].firstMatch
        for _ in 0..<3 where !(e.exists && e.isHittable) {
            app.swipeUp()
            sleep(1)
        }
        for _ in 0..<3 where !(e.exists && e.isHittable) {
            app.swipeDown()
            sleep(1)
        }
        return e
    }

    /// The folders of the row from the left.
    private func folderRow() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder:'")).allElementsBoundByIndex
            .filter(\.exists)
            .sorted { $0.frame.minX < $1.frame.minX }
            .map { String($0.identifier.dropFirst("folder:".count)) }
    }

    /// The page "Chat-Ordner" (docs/folders.md), test points 5, 7 and 10: suggestions off and
    /// on, an own folder created, emptied from the chat menu, renamed, moved and deleted.
    func testFolderPage() {
        XCUIDevice.shared.appearance = .light
        openFolders()
        XCTAssertTrue(app.staticTexts["Ordne deine Chats in Ordner und wechsle über der Chatliste zwischen ihnen."].exists)
        for name in ["Alle Chats", "Direktchats", "Gruppen", "Familie & Freunde", "Arbeit"] {
            XCTAssertTrue(app.descendants(matching: .any)["folder-row:\(name)"].exists, name)
        }
        XCTAssertTrue(app.descendants(matching: .any)["folder-row:Familie & Freunde"].label.contains("4 Chats"))
        // "KI-Agenten" is on without an agent too: missing from the row, listed here.
        XCTAssertTrue(line("folder-row:KI-Agenten").exists, "KI-Agenten")
        XCTAssertTrue(line("folder-suggestion:Ungelesen").exists, "Ungelesen")
        XCTAssertTrue(line("folder-create").exists)
        sleep(1)
        shot("chat-ordner")

        // 7: suggestions off and on.
        line("folder-remove:Direktchats").tap()
        sleep(1)
        XCTAssertTrue(line("folder-suggestion:Direktchats").exists)
        line("folder-add:Ungelesen").tap()
        sleep(1)
        XCTAssertTrue(line("folder-row:Ungelesen").exists)
        shot("chat-ordner-vorschlaege")

        // 5: create "Test Ordner" with Lesekreis.
        line("folder-create").tap()
        let name = app.textFields["folder-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Test Ordner")
        shot("ordner-erstellen-name")
        app.buttons["folder-next"].tap()
        let pick = app.buttons["pick:Lesekreis"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "no chat to pick")
        XCTAssertTrue(app.buttons["pick:Lena Hoffmann"].exists)
        XCTAssertFalse(app.buttons["pick:Hofladen-Archiv"].exists, "an archived chat offered")
        pick.tap()
        until(pick, "label CONTAINS ', ausgewählt'", "no tick")
        shot("chats-auswaehlen")
        app.buttons["pick-done"].tap()
        sleep(2)
        let created = line("folder-row:Test Ordner")
        XCTAssertTrue(created.waitForExistence(timeout: 10), "folder not created")
        XCTAssertTrue(created.label.contains("1 Chat"), created.label)

        // In the row: Direktchats gone, Ungelesen there, the new folder last.
        backToList()
        XCTAssertTrue(folder("Test Ordner").waitForExistence(timeout: 5))
        XCTAssertEqual(folderRow(), ["Alle Chats", "Ungelesen", "Gruppen", "Familie & Freunde", "Arbeit", "Test Ordner"])

        // 10: "Ungelesen": a chat read on the phone leaves it once we are back.
        folder("Ungelesen").tap()
        until(folder("Ungelesen"), "isSelected == true", "Ungelesen not chosen")
        let website = app.buttons["room:Team Website"]
        XCTAssertTrue(website.waitForExistence(timeout: 5), "Team Website not unread")
        XCTAssertFalse(app.buttons["room:Lesekreis"].exists, "a read chat under Ungelesen")
        website.tap()
        XCTAssertTrue(app.collectionViews["messages"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        until(website, "exists == false", "the read chat stays under Ungelesen")

        // "Aus Ordner entfernen", then the empty folder.
        folder("Test Ordner").tap()
        until(folder("Test Ordner"), "isSelected == true", "Test Ordner not chosen")
        menu("Lesekreis")
        XCTAssertTrue(app.buttons["Aus Ordner entfernen"].exists, "no Aus Ordner entfernen")
        shot("chatmenue-aus-ordner")
        app.buttons["Aus Ordner entfernen"].tap()
        XCTAssertTrue(app.staticTexts["Keine Chats in diesem Ordner"].waitForExistence(timeout: 10), "folder not empty")
        sleep(1)
        shot("leerer-ordner")
        XCTAssertFalse(app.buttons["room:Familie"].exists, "a chat outside the folder")

        // "Ordner bearbeiten" from the empty folder: rename.
        app.buttons["empty-folder-edit"].tap()
        let field = app.textFields["folder-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "edit page not opened")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Test Umbenannt\n")
        sleep(2)
        shot("ordner-bearbeiten")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(2)
        let renamed = line("folder-row:Test Umbenannt")
        XCTAssertTrue(renamed.waitForExistence(timeout: 10), "not renamed")
        XCTAssertTrue(renamed.label.contains("0 Chats"), renamed.label)

        // Move it one place up: before "Arbeit".
        app.buttons["folders-sort"].tap()
        let handle = app.buttons["Test Umbenannt neu anordnen"]
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "no reorder handle")
        handle.press(forDuration: 0.6, thenDragTo: app.buttons["Arbeit neu anordnen"])
        sleep(3)
        shot("ordner-verschoben")
        app.buttons["folders-sort"].tap()
        backToList()
        XCTAssertEqual(folderRow(), ["Alle Chats", "Ungelesen", "Gruppen", "Familie & Freunde", "Test Umbenannt", "Arbeit"])

        // Delete it; the chats stay.
        openFolders()
        line("folder-row:Test Umbenannt").tap()
        app.buttons["folder-delete"].tap()
        let alert = app.alerts["Diesen Chat-Ordner löschen? Die Chats bleiben erhalten."]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "no confirmation")
        shot("ordner-loeschen")
        alert.buttons["Löschen"].tap()
        until(renamed, "exists == false", "not deleted")

        // Back to the defaults.
        line("folder-add:Direktchats").tap()
        sleep(1)
        line("folder-remove:Ungelesen").tap()
        sleep(1)
        XCTAssertTrue(line("folder-suggestion:Ungelesen").exists)
        backToList()
        XCTAssertEqual(folderRow(), ["Alle Chats", "Direktchats", "Gruppen", "Familie & Freunde", "Arbeit"])
        XCTAssertTrue(folder("Alle Chats").isSelected, "a deleted folder stays chosen")
    }

    /// "Sortierung" orders every folder by name (docs/folders.md); titles are plain text.
    func testSort() {
        let lena = app.buttons["room:Lena Hoffmann"]
        let hilde = app.buttons["room:Hilde Lange"]
        let family = folder("Familie & Freunde")
        XCTAssertTrue(family.waitForExistence(timeout: 5), "no folder Familie & Freunde")
        family.tap()
        XCTAssertTrue(lena.waitForExistence(timeout: 5) && hilde.exists)
        XCTAssertFalse(app.buttons["room:Gartenprojekt"].exists, "a chat outside the folder")

        // By activity Lena wrote last; by name Hilde comes first.
        XCTAssertLessThan(lena.frame.minY, hilde.frame.minY)
        func choose(_ label: String) {
            openAppearance()
            let option = app.buttons[label]
            for _ in 0..<4 where !(option.exists && option.isHittable) { app.swipeUp() }
            option.tap()
            sleep(1)   // the core shows the change with the next `RoomsChanged`
            XCTAssertTrue(option.isSelected, "\(label) not chosen")
            shot("sortierung-\(label)")
            backToList()
        }
        choose("Name (A–Z)")
        XCTAssertTrue(hilde.waitForExistence(timeout: 5))
        XCTAssertLessThan(hilde.frame.minY, lena.frame.minY, "not sorted by name")
        shot("nach-name")
        choose("Letzte Aktivität")
        XCTAssertTrue(lena.waitForExistence(timeout: 5))
        XCTAssertLessThan(lena.frame.minY, hilde.frame.minY, "not back to activity")

        // "Alle Chats": "Favoriten" and "Chats" are plain titles, no buttons.
        folder("Alle Chats").tap()
        for _ in 0..<3 { app.swipeDown() }
        XCTAssertTrue(app.staticTexts["section:Favoriten"].waitForExistence(timeout: 5), "no title Favoriten")
        XCTAssertFalse(app.buttons["section:Favoriten"].exists, "a title can be tapped")
    }

    func testChatMenu() {
        XCUIDevice.shared.appearance = .light
        // Muted chat: crossed-out bell in the row label.
        XCTAssertTrue(row("Sommerfest").label.contains("stummgeschaltet"), "Sommerfest not shown muted")

        // Gartenprojekt: unread favorite group, every entry.
        menu("Gartenprojekt")
        for title in ["Als gelesen markieren", "Aus Favoriten entfernen", "Zu Ordner hinzufügen", "Benachrichtigungen", "Gruppeneinstellungen"] {
            XCTAssertTrue(app.buttons[title].exists, title)
        }
        sleep(1)
        shot("chatmenue")
        app.buttons["Als gelesen markieren"].tap()
        sleep(2)
        menu("Gartenprojekt")
        XCTAssertFalse(app.buttons["Als gelesen markieren"].exists, "still unread")
        closeMenu()

        // Favorite on and off again.
        menu("Lesekreis")
        app.buttons["Zu Favoriten hinzufügen"].tap()
        sleep(2)
        menu("Lesekreis")
        XCTAssertTrue(app.buttons["Aus Favoriten entfernen"].exists, "not a favorite")
        app.buttons["Aus Favoriten entfernen"].tap()
        sleep(2)
        menu("Lesekreis")
        XCTAssertTrue(app.buttons["Zu Favoriten hinzufügen"].exists, "still a favorite")

        // Zu Ordner hinzufügen: a tick closes the menu; it shows on the next opening.
        XCTAssertFalse(app.buttons["Aus Ordner entfernen"].exists, "Aus Ordner entfernen under Alle Chats")
        app.buttons["Zu Ordner hinzufügen"].tap()
        XCTAssertTrue(app.buttons["Ordner erstellen …"].waitForExistence(timeout: 3))
        XCTAssertTrue(catItem("Familie & Freunde").exists && catItem("Arbeit").exists)
        XCTAssertFalse(catItem("Arbeit").isSelected)
        shot("chatmenue-ordner")
        catItem("Arbeit").tap()
        sleep(2)
        XCTAssertFalse(app.buttons["Ordner erstellen …"].exists, "menu still open after a tick")
        XCTAssertTrue(app.buttons["settings"].isHittable)
        menu("Lesekreis")
        app.buttons["Zu Ordner hinzufügen"].tap()
        XCTAssertTrue(catItem("Arbeit").waitForExistence(timeout: 3))
        XCTAssertTrue(catItem("Arbeit").isSelected, "not in Arbeit")
        catItem("Arbeit").tap()
        sleep(1)
        closeMenu()

        // Ordner erstellen …
        menu("Lesekreis")
        app.buttons["Zu Ordner hinzufügen"].tap()
        app.buttons["Ordner erstellen …"].tap()
        let field = app.alerts["Ordner erstellen"].textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Test Bücher")
        shot("ordner-erstellen")
        app.buttons["Erstellen"].tap()
        let books = folder("Test Bücher")
        XCTAssertTrue(books.waitForExistence(timeout: 10), "folder not created")
        books.tap()
        XCTAssertTrue(app.buttons["room:Lesekreis"].waitForExistence(timeout: 5), "Lesekreis not in the new folder")
        // Cleaned up: delete it again.
        books.press(forDuration: 1.2)
        app.buttons["Ordner bearbeiten"].tap()
        app.buttons["folder-delete"].tap()
        app.alerts.firstMatch.buttons["Löschen"].tap()
        sleep(1)
        backToList()
        until(books, "exists == false", "folder not deleted")

        // Benachrichtigungen: radio, without "Nur Erwähnungen" in one-to-one chats.
        menu("Sommerfest")
        app.buttons["Benachrichtigungen"].tap()
        XCTAssertTrue(app.buttons["Aus"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Aus"].isSelected)
        XCTAssertTrue(app.buttons["Nur Erwähnungen"].exists)
        shot("chatmenue-benachrichtigungen")
        app.buttons["Alle Nachrichten"].tap()
        sleep(2)
        XCTAssertFalse(row("Sommerfest").label.contains("stummgeschaltet"), "still muted")
        menu("Sommerfest")
        app.buttons["Benachrichtigungen"].tap()
        app.buttons["Aus"].tap()
        sleep(2)
        XCTAssertTrue(row("Sommerfest").label.contains("stummgeschaltet"), "not muted again")
        menu("Tobias Krüger")
        XCTAssertFalse(app.buttons["Gruppeneinstellungen"].exists)
        app.buttons["Benachrichtigungen"].tap()
        XCTAssertTrue(app.buttons["Alle Nachrichten"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Nur Erwähnungen"].exists, "mentions offered in a one-to-one chat")
        closeMenu()

        // Gruppeneinstellungen: pushed on the list, back leads to the list.
        menu("Familie")
        app.buttons["Gruppeneinstellungen"].tap()
        XCTAssertTrue(app.buttons["notifications"].waitForExistence(timeout: 5), "no group settings")
        sleep(1)
        shot("gruppeneinstellungen")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
    }
}
