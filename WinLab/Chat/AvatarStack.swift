import SwiftUI
import WinLabUI

/// Several people in the space of one, as the web's `AvatarStack`: round pictures overlap, and past `limit` the rest
/// are a +n. VoiceOver reads every name. Nothing when there is nobody.
struct AvatarStack: View {
    let people: [Person]
    var limit = 4
    var size: CGFloat = ChatSize.runAvatar

    var body: some View {
        if !people.isEmpty {
            let shown = people.prefix(limit)
            let rest = people.count - shown.count
            HStack(spacing: -Metrics.stackOverlap) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                    PersonAvatar(person: person, size: size)
                        .mask { cutout(covered: rest > 0 || index < shown.count - 1) }
                }
                if rest > 0 { Avatar(image: nil, initial: "+\(rest)", size: size) }
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(people.map(\.display_name).joined(separator: "、"))
        }
    }

    /// Leaves a gap around the next picture, so the stack sits on any background (a row, a bubble, a sheet).
    private func cutout(covered: Bool) -> some View {
        Rectangle()
            .overlay(alignment: .leading) {
                if covered {
                    Circle()
                        .frame(width: size + Metrics.stackGap * 2, height: size + Metrics.stackGap * 2)
                        .offset(x: size - Metrics.stackOverlap - Metrics.stackGap)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
    }
}
