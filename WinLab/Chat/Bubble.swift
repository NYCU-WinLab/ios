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
        let shape = BubbleShape(side: side, tail: tail)
        content
            .font(.body)
            .foregroundStyle(side == .mine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .tint(side == .mine ? .white : Color("Brand"))
            .padding(.vertical, Metrics.bubbleVertical)
            .padding(.leading, Space.medium + (side == .theirs ? BubbleShape.tailRoom : 0))
            .padding(.trailing, Space.medium + (side == .mine ? BubbleShape.tailRoom : 0))
            .background(Self.fill(side), in: shape)
            .contentShape(shape)
    }

    static func fill(_ side: Side) -> Color {
        side == .mine ? Color("Brand") : Color(.systemGray5)
    }
}

/// A round bubble, with room on its own side for the tail; the tail curls out of its bottom corner when `tail`.
struct BubbleShape: Shape {
    let side: Side
    let tail: Bool
    /// The width the tail takes beside the bubble.
    static let tailRoom: CGFloat = 5
    private static let radius: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width - Self.tailRoom, height: rect.height)
        var path = Path(roundedRect: body, cornerRadius: min(Self.radius, rect.height / 2), style: .continuous)
        if tail {
            // The tail of Messages: out of the bottom corner and back under the bubble.
            let w = rect.width, h = rect.height
            var curl = Path()
            curl.move(to: CGPoint(x: w - Self.tailRoom - 12, y: h))
            curl.addCurve(to: CGPoint(x: w, y: h),
                          control1: CGPoint(x: w - Self.tailRoom - 4, y: h),
                          control2: CGPoint(x: w - 2, y: h + 0.5))
            curl.addCurve(to: CGPoint(x: w - Self.tailRoom, y: h - 14),
                          control1: CGPoint(x: w - Self.tailRoom - 1, y: h - 3),
                          control2: CGPoint(x: w - Self.tailRoom, y: h - 8))
            curl.addLine(to: CGPoint(x: w - Self.tailRoom - 12, y: h - 14))
            curl.closeSubpath()
            path = path.union(curl)
        }
        guard side == .theirs else { return path }
        return path.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -rect.width - 2 * rect.minX, y: 0))
    }
}

extension View {
    /// Puts a bubble on its side of the conversation, leaving room on the far side as Messages does.
    func chatSide(_ side: Side) -> some View {
        let edge: Alignment = side == .mine ? .trailing : .leading
        return frame(maxWidth: .infinity, alignment: edge)
            .padding(side == .mine ? .leading : .trailing, Metrics.farSide)
    }
}
