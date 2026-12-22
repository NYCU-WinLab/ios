import XCTest

/// 開實驗室的門 outside the app: the App Shortcut from Spotlight asks first, then opens the door once and says so.
/// The mock's door only counts (GET /test/state): no test opens a real door.
@MainActor
final class DoorIntentTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let spotlight = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    func testShortcutAsksThenOpensOnce() throws {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        let before = doorOpenings()

        // Spotlight: pull down on the Home Screen, search the shortcut's name.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
        // Spotlight is an app of its own, over the Home Screen.
        let search = spotlight.textFields["SpotlightSearchField"].exists
            ? spotlight.textFields["SpotlightSearchField"] : spotlight.descendants(matching: .any)
            .matching(NSPredicate(format: "elementType IN %@", [XCUIElement.ElementType.searchField.rawValue,
                                                                XCUIElement.ElementType.textField.rawValue])).firstMatch
        guard search.waitForExistence(timeout: 10) else { return dump("90-spotlight") }
        search.typeText("開實驗室的門")
        let result = spotlight.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND NOT elementType IN %@", "開實驗室的門",
                                  [XCUIElement.ElementType.searchField.rawValue,
                                   XCUIElement.ElementType.textField.rawValue])).firstMatch
        guard result.waitForExistence(timeout: 20) else { return dump("91-spotlight-result") }
        shot("91-spotlight-result")
        result.tap()

        // It asks first: nothing has opened yet.
        guard let host = self.host(of: "要開實驗室的門嗎") else { return dump("92-ask") }
        shot("92-ask")
        XCTAssertEqual(doorOpenings(), before, "nothing opens before the member says yes")
        guard let yes = ["Go", "前往", "Continue", "繼續", "Open", "Done"].lazy
            .map({ host.buttons[$0] }).first(where: { $0.exists })
        else { return dump("92-ask-buttons") }
        yes.tap()

        // Opened once, and it says so.
        if self.host(of: "門開了") == nil { dump("93-opened") }
        shot("93-opened")
        XCTAssertEqual(doorOpenings(), before + 1, "the door opens once")
    }

    /// The app that shows the words: Spotlight or SpringBoard, whichever presents the shortcut's prompt.
    private func host(of words: String) -> XCUIApplication? {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            for app in [spotlight, springboard] where app.descendants(matching: .any)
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

    private func dump(_ name: String) {
        shot(name)
        let tree = XCTAttachment(string: spotlight.debugDescription + "\n\n" + springboard.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("\(name) did not show")
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
