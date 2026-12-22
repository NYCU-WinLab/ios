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
        // Let the alert settle first: a tap while it animates in lands on the list under it.
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }

        // The list: 頻道 then 私訊, with pictures.
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 10))
        sleep(2)
        shot("1-list")

        // Open WinLab: the newest message shows from the first frame the timeline has.
        open("WinLab")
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
        back()
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 5))
        open("WinLab")
        XCTAssertTrue(middle.waitForExistence(timeout: 5))
        let after = (app.scrollViews["timeline"].exists ? app.scrollViews["timeline"] : app.scrollViews.firstMatch).value as? String ?? ""
        XCTAssertTrue(middle.isHittable, "coming back keeps the place: saved \(saved), now \(after)")
        XCTAssertFalse(newest.exists && newest.isHittable, "coming back does not jump to the newest")
        shot("5-come-back")

        // The composer: one line, then growing with the text.
        back()
        open("王小明")
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["send"].exists, "no send button without text")
        shot("6-dm")
        composer.tap()
        // The keyboard and the list move together: the newest message stays in sight above the input.
        sleep(1)
        let last = app.staticTexts.matching(NSPredicate(format: "label == %@", "這是最新的一則訊息")).firstMatch
        XCTAssertTrue(last.isHittable, "the newest message stays above the keyboard")
        shot("6-keyboard")
        composer.typeText("one\ntwo\nthree")
        XCTAssertTrue(app.buttons["send"].exists, "the send button shows with text")
        shot("7-composer-lines")

        // An edge swipe still goes back, with the back button that carries the unread count.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["實驗討論"].waitForExistence(timeout: 5), "the edge swipe goes back")
    }

    /// Every kind of message the website draws, in a made-up channel (issue 13, point 7), and the photo sheet.
    func testRich() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        // Let the alert settle first: a tap while it animates in lands on the list under it.
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.staticTexts["聚餐"].firstMatch.waitForExistence(timeout: 10))
        open("聚餐")
        XCTAssertTrue(app.staticTexts["這是聚餐頻道最新的一則訊息"].waitForExistence(timeout: 10))
        sleep(2)
        shot("8-rich-bottom")
        let any = app.descendants(matching: .any)
        for kind in ["card-photo", "poll", "file", "task"] {
            XCTAssertTrue(any[kind].firstMatch.exists, "\(kind) is drawn")
        }
        // A photo card draws its first photo, read from the portal with the member's token.
        XCTAssertTrue(any["card-picture"].firstMatch.waitForExistence(timeout: 5), "the photo card shows its picture")
        let marked = app.scrollViews["timeline"]
        let timeline = marked.exists ? marked : app.scrollViews.firstMatch
        timeline.swipeDown()
        sleep(1)
        shot("9-rich-middle")
        for kind in ["map", "card-bento", "card-meeting", "card-wiki"] {
            XCTAssertTrue(any[kind].firstMatch.exists, "\(kind) is drawn")
        }
        // Up to the first message: how far a swipe goes depends on how fast the simulator is.
        let first = app.staticTexts["週五要聚餐嗎？"].firstMatch
        let names = app.staticTexts.matching(identifier: "sender").matching(NSPredicate(format: "label == %@", "王小明"))
        for _ in 0..<6 where !(first.isHittable && names.firstMatch.isHittable) {
            timeline.swipeDown()
            sleep(1)
        }
        // One name over a run of one person's messages, not one per message.
        let inSight = (0..<names.count).filter { names.element(boundBy: $0).isHittable }.count
        XCTAssertEqual(inSight, 1, "the sender's name shows once over the run")
        shot("10-rich-top")
        // A vote shows while the portal has not answered yet (the mock keeps the choice across runs, so either way
        // round), and stays once it has.
        let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "燒肉 ")).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "the poll's options are buttons")
        let chosen = option.label.hasSuffix("已選")
        let flipped = NSPredicate(format: chosen ? "NOT (label ENDSWITH %@)" : "label ENDSWITH %@", "已選")
        let before = voting(hold: true)
        option.tap()
        wait(for: [XCTNSPredicateExpectation(predicate: flipped, object: option)], timeout: 10)
        XCTAssertEqual(voting(hold: true), before, "the portal has not answered yet")
        let choice = option.label
        XCTAssertNotEqual(voting(hold: false, until: before), before, "the portal hears the vote")
        sleep(2)
        XCTAssertEqual(option.label, choice, "the vote stays once the page is read again")
        shot("11-voted")

        // A vote the portal refuses goes back.
        _ = voting(refuse: true)
        option.tap()
        sleep(2)
        XCTAssertEqual(option.label, choice, "a refused vote goes back")
        _ = voting()

        // The + opens the photo library as a sheet in place of the keyboard.
        app.buttons["plus"].tap()
        sleep(6)
        shot("12-photos")
    }

    /// The list shows each conversation's unread count, and a conversation read shows none when the member is back.
    func testUnread() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        // Let the alert settle first: a tap while it animates in lands on the list under it.
        if allow.waitForExistence(timeout: 5) { sleep(1); allow.tap(); _ = allow.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.staticTexts["實驗討論"].firstMatch.waitForExistence(timeout: 10))
        let counted = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "則未讀"))
        XCTAssertGreaterThan(counted.count, 0, "the list shows unread counts")
        shot("13-unread")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "實驗討論")).firstMatch
        open("實驗討論")
        XCTAssertTrue(app.descendants(matching: .any)["composer"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        back()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertFalse(row.label.contains("則未讀"), "a conversation read shows no count: \(row.label)")
        shot("14-read")
    }

    /// A file card downloads the file with the member's token and previews it in Quick Look, whose share button saves
    /// it to Files; a second tap opens the copy at once; a file the portal refuses says why on its card.
    func testFilePreview() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["聚餐"].firstMatch.waitForExistence(timeout: 10))
        open("聚餐")
        let menu = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "聚餐菜單")).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the file card shows")
        sleep(1)
        menu.tap()
        // Quick Look's close button: a cross on iOS 26 (Close), Done before it.
        let done = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "關閉", "Done", "完成"])).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Quick Look opens the downloaded file")
        let share = app.buttons.matching(NSPredicate(format: "label IN %@", ["Share", "分享"])).firstMatch
        XCTAssertTrue(share.exists, "Quick Look offers its share button (Save to Files)")
        sleep(1)
        shot("18-file-preview")
        close(done)
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        // Let Quick Look's closing animation end first.
        sleep(2)
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5), "a downloaded file opens again at once")
        close(done)
        let gone = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "舊名單")).firstMatch
        XCTAssertTrue(gone.waitForExistence(timeout: 5))
        sleep(1)
        gone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let reason = app.staticTexts.matching(identifier: "file-error").firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 10), "a refused file says why")
        XCTAssertTrue(reason.label.contains("找不到這個檔案"), reason.label)
        shot("19-file-refused")
    }

    /// Closes Quick Look. Its close button shows at once, but a tap on it does nothing until the preview has loaded,
    /// which on a busy CI simulator can take 20 seconds; the file card stays in the tree under the preview, and the
    /// button leaves the tree for a moment when Quick Look rebuilds its bar. So tap again until the button stays gone
    /// for 2 seconds, for up to a minute.
    private func close(_ done: XCUIElement) {
        for _ in 0..<12 {
            if done.waitForExistence(timeout: 2) { done.tap() }
            var gone = 0
            for _ in 0..<3 {
                sleep(1)
                gone = done.exists ? 0 : gone + 1
                if gone == 2 { return }
            }
        }
        XCTFail("Quick Look closes")
    }

    /// Long messages (zyx-tw/app's ParagraphSample word for word, then paragraphs and a numbered list) for how a
    /// bubble sets its words, against the Kilo app's picture of the same text.
    func testLongMessages() {
        app.launchArguments = ["-portal", portal, "-debugAccessToken", "mock"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.staticTexts["實驗討論"].firstMatch.waitForExistence(timeout: 10))
        app.swipeUp()
        open("測試學長")
        XCTAssertTrue(app.descendants(matching: .any)["composer"].firstMatch.waitForExistence(timeout: 10))
        sleep(2)
        shot("15-long")
        app.swipeDown()
        sleep(2)
        shot("15-long-top")
    }

    /// How the mock portal answers votes from now on; returns the choice it holds. With `until`, waits for another.
    private func voting(hold: Bool = false, refuse: Bool = false, until old: [String]? = nil) -> [String] {
        var held: [String] = []
        for _ in 0..<20 {
            var request = URLRequest(url: URL(string: portal + "/test/voting")!)
            request.httpMethod = "POST"
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["hold": hold, "refuse": refuse])
            let done = expectation(description: "voting")
            nonisolated(unsafe) var out = Data()
            URLSession.shared.dataTask(with: request) { data, _, _ in
                out = data ?? Data()
                done.fulfill()
            }.resume()
            wait(for: [done], timeout: 10)
            held = (try? JSONSerialization.jsonObject(with: out) as? [String: [String]])?["open"] ?? []
            if old == nil || held != old { break }
            usleep(500_000)
        }
        return held
    }

    /// Opens a conversation from the list by its name, as text or as the row's button.
    private func open(_ name: String) {
        let text = app.staticTexts[name].firstMatch
        if text.waitForExistence(timeout: 5) { text.tap(); return }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch.tap()
    }

    private func back() {
        let button = app.buttons["back"]
        if button.exists { button.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
