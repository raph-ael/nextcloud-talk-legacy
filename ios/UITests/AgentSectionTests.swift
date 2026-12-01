import XCTest

/// The folder "KI-Agenten" (docs/folders.md "KI-Agenten") against the demo server
/// (`cargo run -p talk-demo`, every login works): who wears the status emoji 🤖 has their
/// chat in a folder of its own, between "Gruppen" and the own folders, and no longer under
/// "Direktchats". Skipped unless `TALK_DEMO=1`; the server URL comes in `TALK_DEV_SERVER`.
/// Screenshots are attachments named after the scene.
final class AgentSectionTests: XCTestCase {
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
    }

    override func tearDown() {
        // Lena is a person again, whatever happened.
        if env["TALK_DEMO"] == "1" { mark(agent: false) }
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
    private var lena: XCUIElement { app.buttons["room:Lena Hoffmann"] }

    private func until(_ e: XCUIElement, _ format: String, timeout: TimeInterval = 20, _ message: String) {
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: format), evaluatedWith: e)], timeout: timeout)
        XCTAssertEqual(ok, .completed, message)
    }

    /// Lena sets or clears the status emoji, as an agent does.
    private func mark(agent: Bool) {
        guard let server = env["TALK_DEV_SERVER"] else { XCTFail("no TALK_DEV_SERVER"); return }
        var req = URLRequest(url: URL(string: "\(server)/demo/agent")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("user=lena&on=\(agent ? 1 : 0)".utf8)
        let done = expectation(description: "demo/agent")
        URLSession.shared.dataTask(with: req) { _, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            XCTAssertTrue((200..<300).contains(status), "/demo/agent: \(status)")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
    }

    /// The folders of the row from the left.
    private func row() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder:'")).allElementsBoundByIndex
            .filter(\.exists)
            .sorted { $0.frame.minX < $1.frame.minX }
            .map { String($0.identifier.dropFirst("folder:".count)) }
    }

    func testAgentsHaveTheirOwnFolder() {
        XCUIDevice.shared.appearance = .light
        mark(agent: true)
        app.launch()

        // The list tells it with its first full fetch.
        let agents = folder("KI-Agenten")
        XCTAssertTrue(agents.waitForExistence(timeout: 40), "no folder KI-Agenten")
        XCTAssertEqual(row(), ["Alle Chats", "Direktchats", "Gruppen", "KI-Agenten", "Familie & Freunde", "Arbeit"])
        XCTAssertTrue(agents.label.hasPrefix("KI-Agenten, Ordner"), agents.label)

        // Lena is in it, in "Alle Chats" and still in her own folder, but not a Direktchat.
        agents.tap()
        until(agents, "isSelected == true", "KI-Agenten not chosen")
        until(lena, "exists == true", "Lena is not under KI-Agenten")
        XCTAssertFalse(app.buttons["room:Tobias Krüger"].exists, "a person under KI-Agenten")
        sleep(1)
        shot("01-ki-agenten")
        folder("Direktchats").tap()
        until(folder("Direktchats"), "isSelected == true", "Direktchats not chosen")
        until(app.buttons["room:Tobias Krüger"], "exists == true", "Direktchats empty")
        XCTAssertFalse(lena.exists, "the agent is still under Direktchats")
        folder("Familie & Freunde").tap()
        until(lena, "exists == true", "Lena left her own folder")
        shot("02-eigener-ordner")

        // Without the status the folder is gone after the next start.
        mark(agent: false)
        app.terminate()
        app.launch()
        XCTAssertTrue(folder("Alle Chats").waitForExistence(timeout: 40))
        until(agents, "exists == false", timeout: 40, "the folder stays without an agent")
        XCTAssertEqual(row(), ["Alle Chats", "Direktchats", "Gruppen", "Familie & Freunde", "Arbeit"])
        folder("Direktchats").tap()
        until(lena, "exists == true", "Lena is not back under Direktchats")
        shot("03-ohne-agent")
    }
}
