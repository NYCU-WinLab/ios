import UIKit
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
        // The newest conversation, first in the list at any text size.
        let row = app.staticTexts["聚餐"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("hi")
        let send = app.buttons["send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "the send button shows with text")
        sleep(1)
        let input = app.descendants(matching: .any)["input"].firstMatch
        XCTAssertTrue(input.exists, "the capsule is found")
        // Frames tell the capsule: the one-line field is as high as it (top and bottom). The send button's frame is
        // its touch area, larger than the circle and reaching past the capsule by the same amount on every side, which
        // also widens the capsule's own frame to the right; take that overflow off.
        let field = composer.frame, touch = send.frame
        let overflow = (touch.height - field.height) / 2
        let capsule = CGRect(x: input.frame.minX, y: field.minY,
                             width: input.frame.width - overflow, height: field.height)
        // The circle is what the member sees: its blue pixels in the touch area.
        guard let circle = Self.blue(in: send.screenshot().image, at: touch) else {
            return XCTFail("no blue circle in the send button")
        }
        let top = circle.minY - capsule.minY, bottom = capsule.maxY - circle.maxY, right = capsule.maxX - circle.maxX
        let gaps = "top \(top), bottom \(bottom), right \(right), capsule \(capsule), circle \(circle), touch \(touch)"
        XCTAssertGreaterThan(top, 1, gaps)
        XCTAssertLessThanOrEqual(abs(top - bottom), 0.5, "the same room above and below: \(gaps)")
        XCTAssertLessThanOrEqual(abs(bottom - right), 0.5, "the same room below and at the right: \(gaps)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = picture
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The bounds, in screen points, of the blue (Brand) pixels in a picture of `frame`; the white arrow inside does
    /// not matter, as only the outer edge counts.
    private static func blue(in image: UIImage, at frame: CGRect) -> CGRect? {
        guard let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Int(pixels[i]), b = Int(pixels[i + 2])
                // Half covered edge pixels count, so the edge lands where it is drawn.
                if b > 120, b - r > 60 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX else { return nil }
        let scale = CGFloat(width) / frame.width
        return CGRect(x: frame.minX + CGFloat(minX) / scale, y: frame.minY + CGFloat(minY) / scale,
                      width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
    }
}
