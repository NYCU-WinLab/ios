import SwiftUI
import ZyxUI

/// Layout sizes the ZyxUI tokens do not cover, in one place (iPhone only).
enum Metrics {
    /// The bar at the side of a reply quote.
    static let quoteBar: CGFloat = 3
    /// A photo thumbnail waiting in the composer or a pending row.
    static let thumbnail: CGFloat = 64
    /// The smallest tap target (HIG: 44 pt).
    static let tap: CGFloat = 44
    /// The lab's mark at the top of the chat list.
    static let headerMark: CGFloat = 28
    /// The lab's mark on the sign-in screen.
    static let signInMark: CGFloat = 120
    /// A member's picture beside their messages in a channel.
    static let messageAvatar: CGFloat = 32
    /// A member's picture beside the last bubble of their run in a channel, as in a group in Messages.
    static let runAvatar: CGFloat = 28
    /// The room a bubble leaves on the far side of the screen.
    static let farSide: CGFloat = 56
    /// Above and below the words of a bubble.
    static let bubbleVertical: CGFloat = 7
    /// Cards in the bubble column: as wide as a bubble may be.
    static let cardWidth: CGFloat = 300
    /// One card row: its picture or symbol, and its height while it loads.
    static let cardThumb: CGFloat = 40
    static let cardRow: CGFloat = 60
    /// The map of a map link.
    static let mapHeight: CGFloat = 140
    /// The input row of Messages: the round + and the one-line capsule share this height.
    static let inputHeight: CGFloat = 36
    /// The widest a bubble's words run, so long messages wrap at a readable line on a wide screen.
    static let bubbleText: CGFloat = 520
    /// The smallest width of a conversation's unread count.
    static let unreadCount: CGFloat = 22
    /// The send button inside the capsule.
    static let sendButton: CGFloat = 28
    /// The capsule grows to this many lines, then scrolls.
    static let composerLines = 6
    /// The picture of the conversation at the top, over its name.
    static let headerAvatar: CGFloat = 56
    /// How far the name's pill rises over the bottom of the header picture.
    static let headerOverlap: CGFloat = 10
    /// How far the header's picture sits below the middle of the bar.
    static let headerDrop: CGFloat = 16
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
    /// The member's picture at the top of the Me tab.
    static let profileAvatar: CGFloat = 56
    /// Between a tab's large title and its first section, the same on every tab. Moves to WinLabUI's tokens
    /// (NYCU-WinLab/ui#183) once the app uses that package.
    static let belowTitle: CGFloat = Space.small
    /// A tab's symbol: icons only, large enough to fill the tab.
    static let tabIcon: CGFloat = 26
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

    /// Grows what a small control answers to, around it, so a finger finds it
    /// (HIG: 44 pt) while the layout keeps its size.
    func tapTarget(_ grow: CGFloat = Space.small) -> some View {
        contentShape(.rect.inset(by: -grow))
    }
}
