import XCTest

/// The lab widget: added on the Home Screen from the gallery, it reads the mock portal, follows an order the member
/// makes and opens Today; and a picture of every size, the Lock Screen's among them, which XCUITest cannot edit.
@MainActor
final class WidgetTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    override func setUp() async throws {
        continueAfterFailure = false
        _ = post("/test/reset")
    }

    override func tearDown() async throws {
        _ = post("/test/reset")
        XCUIDevice.shared.press(.home)
    }

    func testEverySize() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock", "-widgetGallery", "1"]
        app.launch()
        XCTAssertTrue(words("雞腿飯", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(words("今天 15:30", in: app).exists)
        sleep(1)
        step("60-widget-sizes", app)
    }

    func testHomeScreenWidget() {
        signIn()
        XCUIDevice.shared.press(.home)
        sleep(1)
        add()
        // Read from the portal, not the gallery's sample: nothing ordered yet.
        XCTAssertTrue(words("點餐到 23:59", in: springboard).waitForExistence(timeout: 30), "today's open order")
        XCTAssertTrue(words("今天 15:30", in: springboard).exists, "the next lab meeting")
        XCTAssertTrue(words("則未讀", in: springboard).exists, "the unread count")
        step("64-widget-home", springboard)

        // The member orders; the app reads it, and the widget follows.
        _ = post("/api/actions/rate_bento_dish")
        _ = post("/api/actions/add_bento_order_item",
                 ["orderId": "70000000-0000-4000-8000-000000000001",
                  "items": [["menuItemId": "71000000-0000-4000-8000-000000000001"]]])
        words("點餐到 23:59", in: springboard).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["雞腿飯"].waitForExistence(timeout: 20), "the widget opens Today")
        step("65-widget-today", app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(words("雞腿飯", in: springboard).waitForExistence(timeout: 30), "the widget shows the order")
        step("66-widget-ordered", springboard)
    }

    /// Hold an empty spot, Edit, Add Widget, WinLab, Add Widget, Done.
    private func add() {
        let result = words("WinLab", in: springboard, type: .cell)
        // As with controls, the gallery may not list a just-installed app at first: leave it and open it again.
        for _ in 0..<4 where !result.exists {
            XCUIDevice.shared.press(.home)
            sleep(1)
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
            step("61-home-editing", springboard)
            guard tap(springboard.buttons["Edit"]), tap(springboard.buttons["Add Widget"]) else { continue }
            let search = springboard.searchFields.firstMatch
            guard search.waitForExistence(timeout: 10) else { continue }
            sleep(3)
            step("61-widget-list", springboard)
            search.tap()
            search.typeText("WinLab")
            _ = result.waitForExistence(timeout: 10)
            step("62-widget-search", springboard)
        }
        XCTAssertTrue(tap(result), "WinLab is in the widget gallery")
        sleep(2)
        step("63-widget-gallery", springboard)
        let add = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Add Widget")).firstMatch
        XCTAssertTrue(tap(add), "the widget can be added")
        sleep(1)
        if springboard.buttons["Done"].exists { springboard.buttons["Done"].tap() }
        XCUIDevice.shared.press(.home)
    }

    private func signIn() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
    }

    private func tap(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 8) else { return false }
        element.tap()
        return true
    }

    private func words(_ words: String, in host: XCUIApplication, type: XCUIElement.ElementType = .any) -> XCUIElement {
        host.descendants(matching: type).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func post(_ path: String, _ body: [String: Any] = [:]) -> Data {
        var request = URLRequest(url: URL(string: portal + path)!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let done = expectation(description: path)
        nonisolated(unsafe) var out = Data()
        URLSession.shared.dataTask(with: request) { data, _, _ in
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
