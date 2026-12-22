import XCTest

extension XCTestCase {
    /// Answers iOS's one question for notifications with Allow, when it is there. A tap while the alert still animates
    /// in lands on what is under it (a row of the chat list opens, and the app never gets to notify), so it waits for
    /// the alert to stand still, and tries again while it stays.
    @MainActor
    func allowNotifications() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        guard allow.waitForExistence(timeout: 5) else { return }
        for _ in 0..<3 {
            var before = CGRect.null
            for _ in 0..<10 {
                sleep(1)
                guard allow.exists else { return }
                let now = allow.frame
                if now == before { break }
                before = now
            }
            allow.tap()
            if allow.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail("the question for notifications stays")
    }
}
