import XCTest

/// The actions of a chat notification, from the banner with the app in the background: 回覆 sends the typed line to
/// that conversation as the member, and 標為已讀 marks it read up to the message. The mock portal keeps both
/// (GET /test/sent, GET /test/read).
@MainActor
final class NotificationActionTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"
    private let channel = "10000000-0000-4000-8000-000000000002"

    func testReplyAndMarkRead() throws {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)

        // 回覆: type a line in the notification and send it.
        let sentBefore = try list("/test/sent").count
        try expand(push: "回覆這一則")
        let reply = springboard.buttons["回覆"]
        guard reply.waitForExistence(timeout: 10) else { return dump("80-actions") }
        shot("80-actions")
        reply.tap()
        // The keyboard's first showing may explain slide-to-type over the field.
        let intro = springboard.buttons["Continue"]
        if intro.waitForExistence(timeout: 3) { intro.tap() }
        springboard.typeText("reply test")
        shot("81-reply")
        let send = springboard.buttons["傳送"]
        if send.waitForExistence(timeout: 3) { send.tap() } else { springboard.typeText("\n") }
        let sent = try wait("/test/sent", after: sentBefore)
        XCTAssertEqual(sent?["body"] as? String, "reply test")
        XCTAssertEqual(sent?["channel_id"] as? String, channel)

        // 標為已讀: the conversation is read up to the message.
        let readBefore = try list("/test/read").count
        try expand(push: "讀這一則")
        let read = springboard.buttons["標為已讀"]
        guard read.waitForExistence(timeout: 10) else { return dump("82-read") }
        read.tap()
        let marked = try wait("/test/read", after: readBefore)
        XCTAssertEqual(marked?["channel_id"] as? String, channel)
        XCTAssertNotNil(marked?["seq"] as? Int, "read up to the message, not the newest")
        // The app stays in the background: neither action opens it.
        XCTAssertNotEqual(app.state, .runningForeground)
    }

    /// Sends a push and opens its actions by holding the banner.
    private func expand(push text: String) throws {
        var request = URLRequest(url: URL(string: portal + "/test/push")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["channel": channel, "body": text])
        _ = try sync(request)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "\(text): the banner shows")
        // The service extension read the sender (chat.author): their name is on it. The picture needs the
        // communication entitlement of a signed build, so it is checked on a phone.
        XCTAssertTrue(banner.label.contains("王小明"), "\(text): the sender shows, not only the app: \(banner.label)")
        shot("79-banner")
        banner.press(forDuration: 1.2)
    }

    private func list(_ path: String) throws -> [[String: Any]] {
        let data = try sync(URLRequest(url: URL(string: portal + path)!))
        return try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
    }

    private func wait(_ path: String, after before: Int) throws -> [String: Any]? {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let all = try list(path)
            if all.count > before { return all[before] }
            sleep(1)
        }
        XCTFail("nothing reached \(path)")
        return nil
    }

    private func sync(_ request: URLRequest) throws -> Data {
        var out: Data?
        let done = expectation(description: request.url?.path ?? "")
        URLSession.shared.dataTask(with: request) { data, _, _ in out = data; done.fulfill() }.resume()
        wait(for: [done], timeout: 15)
        return try XCTUnwrap(out)
    }

    private func dump(_ name: String) {
        shot(name)
        let tree = XCTAttachment(string: springboard.debugDescription)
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
