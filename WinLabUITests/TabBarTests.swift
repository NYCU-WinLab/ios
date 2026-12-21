import XCTest

/// The tab bar shows symbols only (issue 19), yet VoiceOver still reads each tab's name.
@MainActor
final class TabBarTests: XCTestCase {
    private let app = XCUIApplication()
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    func testIconsOnly() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        for name in ["聊天", "今天", "雲端", "我"] {
            XCTAssertTrue(bar.buttons[name].exists, "VoiceOver reads \(name)")
        }
        XCTAssertFalse(bar.staticTexts["今天"].exists, "no title under the symbol")
        bar.buttons["今天"].tap()
        sleep(2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "50-tabs"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
