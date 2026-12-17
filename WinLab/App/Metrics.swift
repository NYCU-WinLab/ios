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
    /// The round buttons of a call.
    static let callButton: CGFloat = 64
    /// Answer and decline on the ringing screen.
    static let answerButton: CGFloat = 72
    /// The gap between answer and decline.
    static let answerGap: CGFloat = 96
    /// Your own camera in the corner of a call.
    static let selfViewWidth: CGFloat = 110
    static let selfViewHeight: CGFloat = 160
}

extension View {
    /// Grows what a small control answers to, around it, so a finger finds it
    /// (HIG: 44 pt) while the layout keeps its size.
    func tapTarget(_ grow: CGFloat = Space.small) -> some View {
        contentShape(.rect.inset(by: -grow))
    }
}
