import SwiftUI
import WinLabUI

/// Layout sizes of the app's own screens (iPhone only). The chat's sizes are WinLabUI's `ChatSize` and `Control`.
enum Metrics {
    /// The lab's mark at the top of the chat list.
    static let headerMark: CGFloat = 28
    /// The lab's mark on the sign-in screen.
    static let signInMark: CGFloat = 120
    /// The map of a map link.
    static let mapHeight: CGFloat = 140
    /// The photo library sheet that opens in place of the keyboard.
    static let pickerHeight: CGFloat = 340
    /// How near the end of the timeline still counts as reading the newest message.
    static let followSlack: CGFloat = 64
    /// The round buttons of a call.
    static let callButton: CGFloat = 64
    /// Answer and decline on the ringing screen.
    static let answerButton: CGFloat = 72
    /// The gap between answer and decline.
    static let answerGap: CGFloat = 96
    /// Your own camera in the corner of a call.
    static let selfViewWidth: CGFloat = 110
    static let selfViewHeight: CGFloat = 160
    /// Someone's picture in a call without their camera on.
    static let callAvatar: CGFloat = 96
    /// How far the pictures of a stack overlap, and the gap cut around each.
    static let stackOverlap: CGFloat = 8
    static let stackGap: CGFloat = 2
    /// The member's picture at the top of the Me tab.
    static let profileAvatar: CGFloat = 56
    /// Between a tab's large title and its first section, the same on every tab. Moves to WinLabUI's tokens
    /// (NYCU-WinLab/ui#183) once the app uses that package.
    static let belowTitle: CGFloat = Space.small
    /// A tab's symbol: icons only, about 25 points wide on screen, the size the system bar uses.
    static let tabIcon: CGFloat = 19
    /// How long the door button is held before the door opens, and how long it rests after a try.
    static let doorHold: Double = 1
    static let doorRest: Duration = .seconds(5)
    /// The door button on the Today tab.
    static let doorButton: CGFloat = 56
}

extension View {
    /// The room under a tab's large title (Metrics.belowTitle), on top of what the list already leaves.
    func belowLargeTitle() -> some View {
        contentMargins(.top, Metrics.belowTitle, for: .scrollContent)
    }
}
