import SwiftUI
import ZyxUI

// Bubbles as in Apple's Messages (issue 13, point 8): round, received on the left on a neutral fill, sent on the
// right in WinLab's primary colour where Messages is green, as plain rounded rectangles (Loki asked for no tail).

/// Who wrote a bubble: the member reading, on the right, or anyone else, on the left.
nonisolated enum Side { case mine, theirs }

struct Bubble<Content: View>: View {
    let side: Side
    @ViewBuilder let content: Content

    var body: some View {
        let round = RoundedRectangle(cornerRadius: BubbleShape.radius, style: .continuous)
        content
            .font(.body)
            .foregroundStyle(side == .mine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .tint(side == .mine ? .white : Color("Brand"))
            .padding(.vertical, MessageSpacing.bubbleVertical)
            .padding(.horizontal, MessageSpacing.bubbleHorizontal)
            .background(Self.fill(side), in: round)
            .contentShape(round)
    }

    static func fill(_ side: Side) -> Color {
        side == .mine ? Color("Brand") : Color(.systemGray5)
    }
}

/// A bubble's corners.
enum BubbleShape {
    static let radius: CGFloat = 18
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
