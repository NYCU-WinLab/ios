import XCTest

/// A tapped notification opens its conversation, with the app in the background and with the app closed, 3 times
/// each. scripts/mock-portal.py sends each push to this simulator (xcrun simctl push). The app must still be running
/// a moment after the tap: the system's completion handler for the tap has to run on the main thread.
@MainActor
final class NotificationTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"
    /// Channels of the mock portal, by id and name, one per round.
    private let channels = [
        ("10000000-0000-4000-8000-000000000002", "實驗討論"),
        ("10000000-0000-4000-8000-000000000006", "論文讀書會"),
        ("10000000-0000-4000-8000-000000000008", "便當"),
    ]

    func testTapOpensConversation() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = springboard.buttons["Allow"]
        // Let the alert settle first: a tap while it animates in lands on the list under it.
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))

        for (round, (id, name)) in channels.enumerated() {
            XCUIDevice.shared.press(.home)
            tap(channel: id, name: name, text: "背景通知 \(round + 1)")
        }
        for (round, (id, name)) in channels.enumerated() {
            app.terminate()
            tap(channel: id, name: name, text: "關閉通知 \(round + 1)")
        }
    }

    private func tap(channel: String, name: String, text: String) {
        send(channel: channel, text: text)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "\(text): the banner shows")
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "\(text): the app opens")
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 15), "\(text): \(name) opens")
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "\(text): the app is still running after the tap")
        XCTAssertTrue(app.navigationBars[name].exists, "\(text): \(name) stays open")
    }

    private func send(channel: String, text: String) {
        var request = URLRequest(url: URL(string: portal + "/test/push")!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["channel": channel, "body": text])
        let sent = expectation(description: "push \(text)")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let answer = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            XCTAssertEqual(answer?["ok"] as? Bool, true, "push \(text): \(answer?["error"] ?? "no answer")")
            sent.fulfill()
        }.resume()
        wait(for: [sent], timeout: 15)
    }
}
