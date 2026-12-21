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
    /// Cards in the bubble column: as wide as a bubble may be.
    static let cardWidth: CGFloat = 300
    /// One card row: its picture or symbol, and its height while it loads.
    static let cardThumb: CGFloat = 40
    static let cardRow: CGFloat = 60
    /// The map of a map link.
    static let mapHeight: CGFloat = 140
    /// The input row of Messages: the round + and the one-line capsule share this height.
    static let inputHeight: CGFloat = Control.field
    /// The widest a bubble's words run, so long messages wrap at a readable line on a wide screen.
    static let bubbleText: CGFloat = 520
    /// The smallest width of a conversation's unread count.
    static let unreadCount: CGFloat = 22
    /// The room between the send button and the capsule's edge, above, below and at the right: the button is the
    /// one-line height less this twice.
    static let sendInset: CGFloat = 5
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

/// How a message's words are set: one place for every bubble (until WinLabUI's tokens, NYCU-WinLab/ui#183, take it
/// over). The values are the ones Loki approved in zyx-tw/app's chat (ChatBubble, ChatMetrics.blockGap, MarkdownText)
/// for the same body size; issue 13, after he found build 6's bubbles too tight.
enum MessageSpacing {
    /// Inside a bubble, at the side and above and below its words.
    static let bubbleHorizontal: CGFloat = Space.large
    static let bubbleVertical: CGFloat = Space.medium
    /// Between 2 lines of one paragraph.
    static let lineSpacing: CGFloat = 6
    /// Between 2 blocks (paragraphs, a paragraph and a list, a quote, code): the room between 2 lines and about 0.7
    /// of a line more, at the reader's text size, so each paragraph reads as one.
    /// Kilo's Markdown words use this (8, its MarkdownText line spacing) where ours use 6: measured side by side,
    /// 6 here left paragraphs 2.5 pt closer than Kilo's, so the gap takes Kilo's Markdown value.
    static var blockGap: CGFloat {
        8 + (UIFont.preferredFont(forTextStyle: .body).pointSize * 1.25 * 0.7).rounded()
    }
    /// Between 2 items of one list: one list reads as one block.
    static let itemGap: CGFloat = Space.small
    /// A list item's marker column, the room after it, and each level of nesting.
    static let marker: CGFloat = 14
    static let markerGap: CGFloat = Space.small
    static let nest: CGFloat = Space.edge
    /// Between 2 bubbles of one run, and the extra room before a new run (24 in all, as Kilo between speakers).
    static let inRun: CGFloat = Space.tight
    static let newRun: CGFloat = Space.edge
}
