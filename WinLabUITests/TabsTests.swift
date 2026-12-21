import XCTest

/// The four tabs against scripts/mock-portal.py (made-up people only), with screenshots kept as attachments:
/// Today (the door asks first, the rating gate, an order), Cloud (a project folder, search, a file in Quick Look)
/// and the Me tab. The mock's door only counts: no test opens a real door.
@MainActor
final class TabsTests: XCTestCase {
    private let app = XCUIApplication()
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    override func setUp() {
        continueAfterFailure = true
    }

    /// A fresh mock (nothing ordered, the door never opened) and the app on the Chat tab.
    private func start(_ more: [String] = []) {
        mock("POST", "/test/reset")
        // Debug builds keep launch values: every run names each one, empty to clear it.
        var given = ["-portal": portal, "-debugAccessToken": "mock", "-doorProgress": "", "-doorConfirm": ""]
        for pair in stride(from: 0, to: more.count - 1, by: 2) { given[more[pair]] = more[pair + 1] }
        app.launchArguments = given.flatMap { [$0.key, $0.value] }
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        // Let the alert settle first: a tap while it animates in lands on the list under it.
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10), "the app opens on 聊天")
    }

    func testToday() {
        start()
        tab("今天")
        XCTAssertTrue(app.staticTexts["實驗室週會"].waitForExistence(timeout: 10), "today's meetings")
        XCTAssertTrue(app.staticTexts["好味便當"].exists, "today's lunch order")
        sleep(1)
        shot("20-today")

        // The door opens only when held until the button is full: a tap or a short hold sends nothing.
        let door = app.descendants(matching: .any)["door"].firstMatch
        door.tap()
        XCTAssertTrue(app.staticTexts["按住開門"].waitForExistence(timeout: 3) || door.label == "按住開門",
                      "a tap says to hold")
        door.press(forDuration: 0.4)
        sleep(1)
        XCTAssertEqual(doorOpenings(), 0, "letting go early opens nothing")
        door.press(forDuration: 1.6)
        sleep(1)
        XCTAssertEqual(doorOpenings(), 1, "a full hold opens it once")
        shot("21-door-opened")
        door.press(forDuration: 1.6)
        sleep(1)
        XCTAssertEqual(doorOpenings(), 1, "the button rests after a try")

        // Order: the last bento is rated first, then a dish with its options.
        app.buttons["order"].tap()
        XCTAssertTrue(app.staticTexts["先評分上次的便當"].waitForExistence(timeout: 5), "the rating gate")
        sleep(1)
        shot("22-order-rate")
        app.buttons["5 顆星"].firstMatch.tap()
        let dish = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "雞腿飯")).firstMatch
        XCTAssertTrue(dish.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: dish)
        waitForExpectations(timeout: 5)
        sleep(1)
        shot("23-menu")
        dish.tap()
        // An option's button reads its label and any extra price ("加蛋, +10").
        option("正常").tap()
        option("加蛋").tap()
        sleep(1)
        shot("24-dish")
        app.buttons["place-order"].tap()
        XCTAssertTrue(app.staticTexts["正常、加蛋"].waitForExistence(timeout: 10), "my order shows on 今天")
        sleep(1)
        shot("25-ordered")
    }

    /// The button half full, for the picture; and the way VoiceOver and Reduce Motion take: a question first.
    func testDoorOtherWays() {
        start(["-doorProgress", "0.5"])
        tab("今天")
        XCTAssertTrue(app.staticTexts["實驗室週會"].waitForExistence(timeout: 10))
        sleep(1)
        shot("21-door-half")
        app.terminate()
        start(["-doorConfirm", "1"])
        tab("今天")
        let door = app.descendants(matching: .any)["door"].firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 10))
        door.tap()
        XCTAssertTrue(app.alerts.buttons["開門"].waitForExistence(timeout: 5), "the question comes first")
        shot("21-door-ask")
        app.alerts.buttons["取消"].tap()
        XCTAssertEqual(doorOpenings(), 0, "取消 opens nothing")
        door.tap()
        app.alerts.buttons["開門"].tap()
        sleep(1)
        XCTAssertEqual(doorOpenings(), 1, "the question's button opens it once")
    }

    func testCloud() {
        start()
        tab("雲端")
        XCTAssertTrue(app.staticTexts["5G 專題"].waitForExistence(timeout: 10), "project folders")
        XCTAssertTrue(app.staticTexts["週報.pdf"].exists, "my files")
        sleep(1)
        shot("30-cloud")
        app.staticTexts["5G 專題"].tap()
        XCTAssertTrue(app.staticTexts["計畫書.pdf"].waitForExistence(timeout: 10), "a project folder opens")
        shot("31-project")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 3) { app.swipeDown() }
        search.tap()
        search.typeText("pdf")
        XCTAssertTrue(app.staticTexts["初稿.pdf"].waitForExistence(timeout: 10), "search reaches inside folders")
        sleep(1)
        shot("32-search")
        app.staticTexts["初稿.pdf"].tap()
        // Quick Look shows the downloaded file with its share button.
        XCTAssertTrue(app.staticTexts["WinLab test file"].waitForExistence(timeout: 15)
            || app.otherElements["QLPreviewControllerView"].waitForExistence(timeout: 5), "the file opens")
        sleep(2)
        shot("33-file")
    }

    func testMe() {
        start()
        tab("我")
        XCTAssertTrue(app.staticTexts["測試帳號"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["登出"].exists)
        sleep(1)
        shot("40-me")
    }

    /// A conversation keeps the Messages look: no tab bar under the composer, and back brings it again.
    func testConversationHidesTabs() {
        start()
        let today = app.tabBars.buttons["今天"]
        XCTAssertTrue(today.waitForExistence(timeout: 5) && today.isHittable, "the tab bar shows on the list")
        shot("10-chat-tabs")
        app.staticTexts["實驗討論"].tap()
        XCTAssertTrue(app.staticTexts["這是最新的一則訊息"].waitForExistence(timeout: 10), "the conversation opens")
        sleep(1)
        shot("11-conversation")
        XCTAssertFalse(today.exists && today.isHittable, "no tab bar in a conversation")
        // The conversation draws its own back button (with the unread count).
        let back = app.buttons["back"]
        if back.exists { back.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.staticTexts["論文讀書會"].waitForExistence(timeout: 5), "back to the list")
        sleep(1)
        shot("12-back")
        XCTAssertTrue(today.isHittable, "the tab bar comes back on the list")
    }

    private func option(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    private func tab(_ name: String) {
        let button = app.tabBars.buttons[name]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "tab \(name)")
        button.tap()
    }

    private func doorOpenings() -> Int {
        let state = mock("GET", "/test/state")
        return (try? JSONSerialization.jsonObject(with: state) as? [String: Any])?["door"] as? Int ?? -1
    }

    @discardableResult
    private func mock(_ method: String, _ path: String) -> Data {
        var request = URLRequest(url: URL(string: portal + path)!)
        request.httpMethod = method
        if method == "POST" { request.httpBody = Data("{}".utf8) }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out = Data()
        URLSession.shared.dataTask(with: request) { data, _, _ in
            out = data ?? Data()
            done.signal()
        }.resume()
        done.wait()
        return out
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
