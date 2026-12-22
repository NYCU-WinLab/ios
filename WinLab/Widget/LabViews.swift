import SwiftUI
import WidgetKit
import WinLabUI

/// What a widget has to show.
nonisolated enum LabState: Equatable, Sendable {
    case ready(Lab)
    case signedOut
    /// The portal did not answer, and it never had before.
    case failed
}

/// The widgets' views. They take the family as a value, so WidgetGallery can draw every one inside the app.
/// The Lock Screen ones show counts and times only: a locked phone names no person and no dish.
struct LabView: View {
    let state: LabState
    let family: WidgetFamily

    var body: some View {
        switch (state, family) {
        case (.ready(let lab), .accessoryCircular): UnreadCircle(lab: lab)
        case (.ready(let lab), .accessoryRectangular): MeetingLines(lab: lab)
        case (.ready(let lab), .accessoryInline): Label(lab.unreadWords, systemImage: "bubble.left.fill")
        case (.ready(let lab), _): LabRows(lab: lab, wide: family == .systemMedium)
        case (_, .accessoryCircular), (_, .accessoryInline): Image(systemName: "bubble.left")
        case (.signedOut, _): Text("請先登入").font(.subheadline).foregroundStyle(.secondary)
        case (.failed, _): Text("連不上 Portal").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    static func url(_ family: WidgetFamily) -> URL {
        switch family {
        case .accessoryCircular, .accessoryInline: URL(string: "winlab://chat")!
        default: URL(string: "winlab://today")!
        }
    }
}

private struct LabRows: View {
    let lab: Lab
    /// Medium: room for the restaurant and the presenter, and a link on every row.
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("bubble.left.fill", lab.unreadWords, nil, LabView.url(.accessoryCircular))
            Spacer(minLength: Space.tight)
            row("fork.knife", lab.bentoWords, lab.bento?.restaurant, LabView.url(.systemMedium))
            Spacer(minLength: Space.tight)
            row("calendar", lab.meetingWords, lab.meeting?.presenter, LabView.url(.systemMedium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private func row(_ symbol: String, _ words: String, _ detail: String?, _ url: URL) -> some View {
        let line = HStack(spacing: Space.small) {
            Image(systemName: symbol)
                .foregroundStyle(Color.brand)
                .widgetAccentable()
                .frame(width: Control.icon)
                .accessibilityHidden(true)
            Text(words).fontWeight(.medium).foregroundStyle(Color.primary).lineLimit(wide ? 1 : 2).minimumScaleFactor(0.8).privacySensitive()
            if wide, let detail {
                Spacer(minLength: Space.small)
                Text(detail).foregroundStyle(Color.secondary).lineLimit(1).privacySensitive()
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        if wide { Link(destination: url) { line } } else { line }
    }
}

private struct UnreadCircle: View {
    let lab: Lab

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "bubble.left.fill").font(.caption)
            Text("\(lab.unread)").font(.title3.weight(.semibold)).minimumScaleFactor(0.6).lineLimit(1)
        }
        .padding(Space.tight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AccessoryWidgetBackground() }
        .clipShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lab.unreadWords)
    }
}

private struct MeetingLines: View {
    let lab: Lab

    var body: some View {
        VStack(alignment: .leading, spacing: Space.hairline) {
            Label("實驗室會議", systemImage: "calendar").font(.headline).widgetAccentable()
            Text(lab.meetingWords)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
/// Every widget at its size, for the UI tests' pictures (`-widgetGallery 1`): the Lock Screen cannot be edited there.
struct WidgetGallery: View {
    static var asked: Bool { UserDefaults.standard.bool(forKey: "widgetGallery") }
    private static let small = CGSize(width: 170, height: 170)
    private static let medium = CGSize(width: 364, height: 170)
    private static let circle = CGSize(width: 76, height: 76)
    private static let lines = CGSize(width: 172, height: 76)

    var body: some View {
        VStack(spacing: Space.large) {
            card(.systemMedium, Self.medium)
            HStack(spacing: Space.large) {
                card(.systemSmall, Self.small)
                card(.systemSmall, Self.small).redacted(reason: .privacy)
            }
            HStack(spacing: Space.large) {
                LabView(state: .ready(.sample), family: .accessoryCircular).frame(width: Self.circle.width, height: Self.circle.height)
                LabView(state: .ready(.sample), family: .accessoryRectangular).frame(width: Self.lines.width, height: Self.lines.height)
            }
            LabView(state: .ready(.sample), family: .accessoryInline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGray5))
    }

    private func card(_ family: WidgetFamily, _ size: CGSize) -> some View {
        LabView(state: .ready(.sample), family: family)
            .padding(Space.large)
            .frame(width: size.width, height: size.height)
            .background(Color(.systemBackground), in: .rect(cornerRadius: Corner.card))
    }
}
#endif
