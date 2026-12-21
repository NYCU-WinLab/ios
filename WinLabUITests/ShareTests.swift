import XCTest

/// The share sheet, the way a member uses it: a photo in Photos, Share, WinLab, a conversation, a line of text, send.
/// The mock portal keeps what arrived (GET /test/sent), so the test checks the photo and the words reached it.
@MainActor
final class ShareTests: XCTestCase {
    private let app = XCUIApplication()
    private let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
    private let portal = ProcessInfo.processInfo.environment["MOCK_PORTAL"] ?? "http://127.0.0.1:8765"

    /// Photos left open would cover the next test's app.
    override func tearDown() {
        try? hold(false)
        photos.terminate()
        super.tearDown()
    }

    func testShareAPhotoFromPhotos() throws {
        // The app once, signed in to the mock portal: a debug build keeps both in the app group for its extensions.
        let before = try sentNow().count
        // The mock portal holds the reading of the photo, so the composer opens before it is there (issue 30).
        try hold(true)
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock", "-shareHold", "1"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))

        photos.launch()
        // A first launch of Photos shows what is new, a few seconds after the grid: go past it.
        let whatsNew = photos.buttons["Continue"]
        if whatsNew.waitForExistence(timeout: 10) { whatsNew.tap() }
        // A photo of the library grid (the simulator's sample photos).
        // The grid reports its cells as not hittable: tap the newest photo (the last, nearest the bottom) where it is.
        let grid = photos.images.matching(identifier: "PXGGridLayout-Info")
        XCTAssertTrue(grid.firstMatch.waitForExistence(timeout: 20), "Photos shows its sample photos")
        grid.element(boundBy: grid.count - 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let share = photos.buttons["Share"]
        guard share.waitForExistence(timeout: 10) else { return dump("71-photos") }
        share.tap()
        let winlab = photos.descendants(matching: .any).matching(identifier: "WinLab").firstMatch
        guard winlab.waitForExistence(timeout: 10) else { return dump("72-share-sheet") }
        shot("70-share-sheet")
        winlab.tap()

        // The extension: recent conversations first, then the composer with the photo.
        let channel = photos.descendants(matching: .any).matching(identifier: "實驗討論").firstMatch
        // A tap on a share sheet that is still settling is sometimes lost: once more.
        if !channel.waitForExistence(timeout: 15), winlab.exists { winlab.tap() }
        guard channel.waitForExistence(timeout: 15) else { return dump("73-share-list") }
        shot("74-share-list")
        channel.tap()
        let field = photos.textFields["訊息"].exists ? photos.textFields["訊息"] : photos.textViews["訊息"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the composer shows")
        field.tap()
        field.typeText("share test")
        // While the photo is still being read, the composer says so and 傳送 waits: words alone never go first.
        XCTAssertTrue(photos.descendants(matching: .any)["正在讀取分享的內容"].exists, "the composer shows it is reading")
        XCTAssertFalse(photos.buttons["傳送"].isEnabled, "傳送 waits for the photo")
        shot("76-share-reading")
        try hold(false)
        let thumb = photos.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "圖片")).firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 25), "the photo shows once read")
        XCTAssertTrue(photos.buttons["傳送"].isEnabled)
        shot("75-share-compose")
        photos.buttons["傳送"].tap()

        // The sheet closes, and the mock portal has the photo and the words in that conversation.
        let sent = try waitForSent(after: before)
        XCTAssertEqual(sent?["body"] as? String, "share test")
        let files = sent?["files"] as? [[String: Any]] ?? []
        XCTAssertEqual(files.count, 1, "one photo uploaded")
        XCTAssertGreaterThan(files.first?["bytes"] as? Int ?? 0, 0)
    }

    /// Holds or lets go the share sheet's reading of what was shared.
    private func hold(_ on: Bool) throws {
        var request = URLRequest(url: URL(string: portal + "/test/share-hold")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["hold": on])
        let done = expectation(description: "hold \(on)")
        URLSession.shared.dataTask(with: request) { _, _, _ in done.fulfill() }.resume()
        wait(for: [done], timeout: 10)
    }

    /// Every message the mock portal received so far (the light and the dark run share one mock).
    private func sentNow() throws -> [[String: Any]] {
        let data = try Data(contentsOf: URL(string: portal + "/test/sent")!)
        return try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
    }

    /// The first message after the `before` already there.
    private func waitForSent(after before: Int) throws -> [String: Any]? {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let sent = try sentNow()
            if sent.count > before { return sent[before] }
            sleep(1)
        }
        XCTFail("nothing reached the mock portal")
        return nil
    }

    /// A step that did not show: the screen and the element tree, to see what Photos or the sheet showed instead.
    private func dump(_ name: String) {
        shot(name)
        let tree = XCTAttachment(string: photos.debugDescription)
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
