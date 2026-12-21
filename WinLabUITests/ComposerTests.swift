import XCTest

/// The send button sits centred in the input capsule: the same room above, below (on one line) and at the right,
/// at the default text size and at a large one (issue 13: Loki saw it off centre more than once). Light and dark come
/// from scripts/ui-test.sh, which runs every test in both.
@MainActor
final class ComposerTests: XCTestCase {
    private let app = XCUIApplication()
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    override func setUp() {
        continueAfterFailure = false
    }

    func testSendButtonCentredAtDefaultSize() {
        check(size: nil, picture: "16-send")
    }

    func testSendButtonCentredAtLargeSize() {
        check(size: "UICTContentSizeCategoryAccessibilityL", picture: "17-send-large")
    }

    private func check(size: String?, picture: String) {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
            + (size.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? [])
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let row = app.staticTexts["王小明"].firstMatch
        if row.waitForExistence(timeout: 10) {
            row.tap()
        } else {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "王小明")).firstMatch.tap()
        }
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("hi")
        let send = app.buttons["send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "the send button shows with text")
        sleep(1)
        let input = app.descendants(matching: .any)["input"].firstMatch
        XCTAssertTrue(input.exists, "the capsule is found")
        let box = input.frame, button = send.frame
        let top = button.minY - box.minY, bottom = box.maxY - button.maxY, right = box.maxX - button.maxX
        let gaps = "top \(top), bottom \(bottom), right \(right), capsule \(box), button \(button)"
        XCTAssertGreaterThan(top, 0, gaps)
        XCTAssertLessThanOrEqual(abs(top - bottom), 0.5, "the same room above and below: \(gaps)")
        XCTAssertLessThanOrEqual(abs(bottom - right), 0.5, "the same room below and at the right: \(gaps)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = picture
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
