import SwiftUI
import ZyxUI

// The bubbles of zyx-tw/app's Chat module (ChatBubble.swift), cut to what a chat between members needs: the same
// shapes, runs and room, so WinLab and Kilo's apps read as one family (DESIGN.md).

/// Who wrote a bubble: the member reading, on the right, or anyone else, on the left.
enum Side { case mine, theirs }

/// Where a bubble sits in a run of bubbles from one person, which shapes its corners.
enum Run {
    case alone, first, middle, last

    init(before: Bool, after: Bool) {
        self = switch (before, after) {
        case (false, false): .alone
        case (false, true): .first
        case (true, true): .middle
        case (true, false): .last
        }
    }
}

struct Bubble<Content: View>: View {
    let side: Side
    var run: Run = .alone
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.medium)
            .background(Self.fill(side), in: Self.shape(side, run: run))
            .contentShape(Self.shape(side, run: run))
    }

    static func fill(_ side: Side) -> AnyShapeStyle {
        side == .mine ? AnyShapeStyle(Color.blue.opacity(0.16)) : AnyShapeStyle(.fill.tertiary)
    }

    /// A bubble alone has `Corner.bubble` all round; in a run, the corners facing the neighbouring bubble on its own
    /// side are `Corner.inner`, as in Messages.
    static func shape(_ side: Side, run: Run = .alone) -> UnevenRoundedRectangle {
        let big = Corner.bubble, small = Corner.inner
        let top = run == .middle || run == .last ? small : big
        let bottom = run == .middle || run == .first ? small : big
        return side == .mine
            ? UnevenRoundedRectangle(topLeadingRadius: big, bottomLeadingRadius: big, bottomTrailingRadius: bottom,
                                     topTrailingRadius: top, style: .continuous)
            : UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: big,
                                     topTrailingRadius: big, style: .continuous)
    }
}

extension View {
    /// Puts a bubble on its side of the conversation, leaving `Space.wide` on the far side.
    func chatSide(_ side: Side) -> some View {
        let edge: Alignment = side == .mine ? .trailing : .leading
        return frame(maxWidth: .infinity, alignment: edge)
            .padding(side == .mine ? .leading : .trailing, Space.wide)
    }
}

/// A person's round mark: the first letter of their name on a tint picked from their id, so a person keeps one color.
struct Initial: View {
    let person: Person?
    var size: CGFloat = Control.field

    var body: some View {
        let palette: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .indigo, .brown]
        let index = abs((person?.id ?? "").unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }) % palette.count
        Text(person?.initial ?? "?")
            .font(size > Control.field ? .title2 : .headline)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(palette[index].gradient, in: .circle)
            .accessibilityHidden(true)
    }
}
