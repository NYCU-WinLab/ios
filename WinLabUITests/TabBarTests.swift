import XCTest

/// Ways to draw the icon-only tab bar (issue 19), side by side: each style with 今天 chosen, cropped to the bar.
@MainActor
final class TabBarTests: XCTestCase {
    private let app = XCUIApplication()
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    func testStyles() {
        for style in ["a", "b", "c"] {
            app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock", "-tabStyle", style]
            app.launch()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 3) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
            let bar = app.tabBars.firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 10))
            XCTAssertTrue(bar.buttons["今天"].exists, "VoiceOver still reads the tab's name (\(style))")
            bar.buttons["今天"].tap()
            sleep(2)
            shot("5\(["a": 0, "b": 1, "c": 2][style]!)-tabs-\(style)")
            app.terminate()
        }
        app.launchArguments = ["-tabStyle", ""]
        app.launch()
        app.terminate()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
