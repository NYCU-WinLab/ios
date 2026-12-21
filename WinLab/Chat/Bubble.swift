import SwiftUI
import ZyxUI

// Bubbles as in Apple's Messages (issue 13, point 8): round, received on the left on a neutral fill, sent on the
// right in WinLab's primary colour where Messages is green, and a tail on the last bubble of a run.

/// Who wrote a bubble: the member reading, on the right, or anyone else, on the left.
nonisolated enum Side { case mine, theirs }

struct Bubble<Content: View>: View {
    let side: Side
    /// The last bubble of a run carries the tail.
    var tail = true
    @ViewBuilder let content: Content

    var body: some View {
        let round = RoundedRectangle(cornerRadius: BubbleShape.radius, style: .continuous)
        content
            .font(.body)
            .foregroundStyle(side == .mine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .tint(side == .mine ? .white : Color("Brand"))
            .padding(.vertical, Metrics.bubbleVertical)
            .padding(.horizontal, Space.medium)
            .background(Self.fill(side), in: round)
            .contentShape(round)
            // The tail sits in its own room beside the bubble, drawn as a second shape: no path arithmetic per frame.
            .padding(side == .mine ? .trailing : .leading, BubbleShape.tailRoom)
            .background(alignment: side == .mine ? .bottomTrailing : .bottomLeading) {
                if tail {
                    BubbleShape(side: side)
                        .fill(Self.fill(side))
                        .frame(width: Metrics.tailWidth, height: Metrics.tailHeight)
                }
            }
    }

    static func fill(_ side: Side) -> Color {
        side == .mine ? Color("Brand") : Color(.systemGray5)
    }
}

/// The tail of Messages, in a box of `Metrics.tailWidth` by `Metrics.tailHeight` at the bubble's bottom corner: out of the corner and back
/// under the bubble.
nonisolated struct BubbleShape: Shape {
    let side: Side
    /// The width the tail takes beside the bubble.
    static let tailRoom: CGFloat = 5
    static let radius: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, room = Self.tailRoom
        var curl = Path()
        curl.move(to: CGPoint(x: 0, y: 0))
        curl.addLine(to: CGPoint(x: w - room, y: 0))
        curl.addCurve(to: CGPoint(x: w, y: h),
                      control1: CGPoint(x: w - room, y: h - 7),
                      control2: CGPoint(x: w - room + 1, y: h - 2))
        curl.addCurve(to: CGPoint(x: 0, y: h),
                      control1: CGPoint(x: w - 6, y: h + 0.5),
                      control2: CGPoint(x: w - room - 6, y: h))
        curl.closeSubpath()
        let placed = curl.offsetBy(dx: rect.minX, dy: rect.minY)
        guard side == .theirs else { return placed }
        return placed.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -rect.width - 2 * rect.minX, y: 0))
    }
}

extension View {
    /// Puts a bubble on its side of the conversation, leaving room on the far side as Messages does.
    func chatSide(_ side: Side) -> some View {
        let edge: Alignment = side == .mine ? .trailing : .leading
        // The column is capped at a readable measure, so long messages wrap there on a wide screen; the bubble keeps
        // its own width inside it.
        return frame(maxWidth: Metrics.bubbleText, alignment: edge)
            .frame(maxWidth: .infinity, alignment: edge)
            .padding(side == .mine ? .leading : .trailing, Metrics.farSide)
    }
}
