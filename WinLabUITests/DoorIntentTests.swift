import XCTest

/// Opening the door outside the app: the action in Shortcuts asks first, then opens the door once and says so; the
/// Control Center button opens it with the tap alone and tells the result in a notification.
/// The mock's door only counts (GET /test/state): no test opens a real door.
@MainActor
final class DoorIntentTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    func testShortcutAsksThenOpensOnce() throws {
        signIn()
        let before = doorOpenings()
        shortcuts.launch()
        for name in ["Continue", "Not Now"] where shortcuts.buttons[name].waitForExistence(timeout: 5) {
            shortcuts.buttons[name].tap()
        }
        step("90-shortcuts", shortcuts)
        guard tap("WinLab", in: shortcuts) else { return XCTFail("WinLab is in Shortcuts") }
        step("91-shortcuts-app", shortcuts)
        guard tap("開實驗室的門", in: shortcuts) else { return XCTFail("the action is in Shortcuts") }

        // It asks first: nothing has opened yet.
        guard let host = self.host(showing: "要開實驗室的門嗎", among: [shortcuts, springboard]) else {
            step("92-ask", springboard)
            return XCTFail("it asks first")
        }
        step("92-ask", host)
        XCTAssertEqual(doorOpenings(), before, "nothing opens before the member says yes")
        guard ["Go", "Continue", "Open", "OK"].contains(where: { tap($0, in: host, timeout: 1) }) else {
            return XCTFail("the prompt has a yes")
        }

        // Opened once, and it says so.
        XCTAssertNotNil(self.host(showing: "門開了", among: [shortcuts, springboard]), "the result shows")
        step("93-opened", springboard)
        XCTAssertEqual(doorOpenings(), before + 1, "the door opens once")
    }

    func testControlOpensOnce() throws {
        signIn()
        let before = doorOpenings()
        XCUIDevice.shared.press(.home)
        openControlCenter()
        step("94-control-center", springboard)
        // An empty spot held down starts editing.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).press(forDuration: 1.5)
        sleep(1)
        step("95-control-edit", springboard)
        guard tap("Add a Control", in: springboard) else { return XCTFail("controls can be added") }
        sleep(2)
        step("96-control-gallery", springboard)
        // The gallery lists a control some seconds after its app was installed: search again until it does.
        let search = springboard.searchFields.firstMatch
        guard search.waitForExistence(timeout: 10) else { return XCTFail("the gallery can be searched") }
        let control = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "開實驗室的門")).firstMatch
        for _ in 0..<8 where !control.exists {
            if springboard.buttons["Clear text"].exists { springboard.buttons["Clear text"].tap() } else { search.tap() }
            search.typeText("WinLab")
            _ = control.waitForExistence(timeout: 8)
        }
        step("97-control-search", springboard)
        guard tap("開實驗室的門", in: springboard) else { return XCTFail("the control is in the gallery") }
        sleep(2)
        step("98-control-added", springboard)
        XCTAssertEqual(doorOpenings(), before, "adding the control opens nothing")

        // Closed and opened again, as a member would; then one tap.
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCUIDevice.shared.press(.home)
        sleep(1)
        openControlCenter()
        step("98-control-ready", springboard)
        guard tap("開實驗室的門", in: springboard) else { return XCTFail("the control is in Control Center") }
        XCTAssertNotNil(host(showing: "門開了", among: [springboard]), "a notification tells the result")
        step("99-control-opened", springboard)
        XCTAssertEqual(doorOpenings(), before + 1, "one tap opens the door once")
    }

    /// Down from the top right corner.
    private func openControlCenter() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.01))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.6)))
        sleep(2)
    }

    /// The app once, signed in to the mock portal: a debug build keeps both for its extensions.
    private func signIn() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
    }

    /// Taps the first thing whose label has these words, where it is.
    private func tap(_ words: String, in host: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
        let found = host.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND elementType != %d", words,
                                  XCUIElement.ElementType.application.rawValue)).firstMatch
        guard found.waitForExistence(timeout: timeout) else { return false }
        found.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    /// The app that shows the words, whichever presents the prompt.
    private func host(showing words: String, among apps: [XCUIApplication]) -> XCUIApplication? {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            for app in apps where app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists { return app }
            usleep(500_000)
        }
        return nil
    }

    private func doorOpenings() -> Int {
        let state = mock("/test/state")
        return (try? JSONSerialization.jsonObject(with: state) as? [String: Any])?["door"] as? Int ?? -1
    }

    private func mock(_ path: String) -> Data {
        let done = expectation(description: path)
        nonisolated(unsafe) var out = Data()
        URLSession.shared.dataTask(with: URL(string: portal + path)!) { data, _, _ in
            out = data ?? Data()
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return out
    }

    /// A screenshot, and the elements behind it for when a system screen changes.
    private func step(_ name: String, _ host: XCUIApplication) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let tree = XCTAttachment(string: host.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
