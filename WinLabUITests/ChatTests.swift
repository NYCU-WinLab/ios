import XCTest

/// The chat screens against scripts/mock-portal.py (made-up people only), with screenshots kept as attachments:
/// the list in sections with pictures, a conversation that opens at its newest message, its place kept on the way
/// back, and the composer growing with its text.
@MainActor
final class ChatTests: XCTestCase {
    private let app = XCUIApplication()
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    override func setUp() {
        continueAfterFailure = true
    }

    func testSignIn() {
        // An empty token clears the one an earlier test left (debug builds keep it for launches from a notification).
        app.launchArguments = ["-portal", portal, "-debugAccessToken", ""]
        app.launch()
        XCTAssertTrue(app.buttons["登入"].waitForExistence(timeout: 10))
        shot("0-sign-in")
    }

    func testChat() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        // The app asks once for notifications: answer it so the alert does not cover the screens.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }

        // The list: 頻道 then 私訊, with pictures.
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
        sleep(2)
        shot("1-list")

        // Open WinLab: the newest message shows from the first frame the timeline has.
        app.staticTexts["WinLab"].firstMatch.tap()
        // The frames right after the tap: the timeline must never show its top first and scroll down.
        for frame in 0..<4 { shot("2\(frame)-opening") }
        let newest = app.staticTexts["這是最新的一則訊息"]
        XCTAssertTrue(newest.waitForExistence(timeout: 10))
        XCTAssertTrue(newest.isHittable, "the conversation opens at its newest message")
        shot("2-conversation")
        sleep(1)
        shot("3-conversation-settled")

        // Read back, leave and come back: the same place, not the bottom.
        let marked = app.scrollViews["timeline"]
        let timeline = marked.exists ? marked : app.scrollViews.firstMatch
        let middle = app.staticTexts["這是中間的一則訊息"]
        for _ in 0..<8 where !(middle.exists && middle.isHittable) { timeline.swipeDown() }
        XCTAssertTrue(middle.isHittable, "scrolled back to the middle")
        shot("4-read-back")
        sleep(1)
        let saved = timeline.value as? String ?? ""
        XCTAssertFalse(saved.hasPrefix("newest"), "the place read back to is kept: \(saved)")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 5))
        app.staticTexts["WinLab"].firstMatch.tap()
        XCTAssertTrue(middle.waitForExistence(timeout: 5))
        XCTAssertTrue(middle.isHittable, "coming back keeps the place")
        XCTAssertFalse(newest.exists && newest.isHittable, "coming back does not jump to the newest")
        shot("5-come-back")

        // The composer: one line, then growing with the text.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["王小明"].firstMatch.tap()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        shot("6-dm")
        composer.tap()
        composer.typeText("one\ntwo\nthree")
        shot("7-composer-lines")
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
