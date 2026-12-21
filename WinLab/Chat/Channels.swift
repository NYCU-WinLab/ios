import SwiftUI
import ZyxUI

/// The member's channels and direct messages, newest activity first, as on the portal's /chat.
@Observable
final class ChannelsModel {
    private(set) var channels: [Channel] = []
    private(set) var failed: String?
    private(set) var loaded = false

    func load(_ portal: Portal) async {
        do {
            let list = try await portal.run("list_channels", as: ChannelList.self)
            withAnimation(.snappy) { channels = list.channels }
            // The icon carries what the last push counted (#13): set it from every list read, a 0 too, so it
            // always equals the counts in the list and goes when they are read.
            UNUserNotificationCenterBadge.set(unread)
            failed = nil
        } catch { failed = error.localizedDescription }
        loaded = true
    }

    /// The unread count the app icon shows: what get_unread counts, channels set to none left out.
    var unread: Int { channels.reduce(0) { $0 + $1.shownUnread } }

    /// 頻道 as on the website: WinLab, where the lab's announcements are, first, then newest activity first.
    var rooms: [Channel] {
        channels.filter { !$0.isDM }.enumerated()
            .sorted { ($0.element.winlab == true ? 0 : 1, $0.offset) < ($1.element.winlab == true ? 0 : 1, $1.offset) }
            .map(\.element)
    }

    /// 私訊, newest activity first.
    var dms: [Channel] { channels.filter(\.isDM) }
}

struct ChannelsScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(Push.self) private var push
    @Environment(\.scenePhase) private var phase
    @State private var model = ChannelsModel()
    @State private var path: [Channel] = []
    @Binding var open: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !model.rooms.isEmpty {
                    Section("頻道") {
                        ForEach(model.rooms) { channel in
                            NavigationLink(value: channel) { ChannelRow(channel: channel) }
                        }
                    }
                }
                if !model.dms.isEmpty {
                    Section("私訊") {
                        ForEach(model.dms) { channel in
                            NavigationLink(value: channel) { ChannelRow(channel: channel) }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("channels")
            .overlay {
                if model.loaded && model.channels.isEmpty {
                    ContentUnavailableView(model.failed ?? "還沒有對話", systemImage: "bubble.left.and.bubble.right")
                }
            }
            .refreshable { await model.load(portal) }
            .navigationTitle("聊天")
            .navigationDestination(for: Channel.self) { channel in
                // A notification can swap one open conversation for another at the same place in the path:
                // a new id gives it a new model, not the last channel's.
                ConversationScreen(channel: channel).id(channel.id)
                    .environment(model)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image("Mascot")
                        .resizable().scaledToFit()
                        .frame(width: Metrics.headerMark, height: Metrics.headerMark)
                        .foregroundStyle(Color("Brand"))
                        .accessibilityLabel("WinLab")
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("登出", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            Task { await push.signOut() }
                        }
                    } label: { Image(systemName: "person.crop.circle") }
                        .accessibilityLabel("帳號")
                }
            }
        }
        .task { await model.load(portal) }
        .task {
            for await change in portal.changes() where change.hasPrefix("chat:") || change == "reconnected" {
                await model.load(portal)
            }
        }
        // Back in the app, or back from a conversation just read: read the counts again.
        .onChange(of: phase) { _, now in if now == .active { Task { await model.load(portal) } } }
        .onChange(of: path) { _, now in if now.isEmpty { Task { await model.load(portal) } } }
        // A notification or a call opened a channel: go there.
        .onChange(of: open) { _, id in show(id) }
        .onChange(of: model.channels) { _, _ in show(open) }
    }

    private func show(_ id: String?) {
        guard let id, let channel = model.channels.first(where: { $0.id == id }) else { return }
        path = [channel]
        open = nil
    }
}

struct ChannelRow: View {
    let channel: Channel

    var body: some View {
        HStack(spacing: Space.medium) {
            Circle()
                .fill(unread ? Color("Brand") : .clear)
                .frame(width: Metrics.unreadDot, height: Metrics.unreadDot)
                .accessibilityHidden(true)
            if channel.isDM {
                Avatar(person: channel.peer)
            } else {
                Image(systemName: channel.winlab == true ? "megaphone" : channel.kind == "private" ? "lock" : "number")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(width: Control.field, height: Control.field)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(channel.name)
                    .font(.body.weight(unread ? .semibold : .regular))
                    .lineLimit(1)
                if let at = channel.last_at {
                    Text(at, format: .relative(presentation: .named))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if channel.shownUnread > 0 {
                // As in Messages, in WinLab's primary colour: the count of messages not read.
                Text(channel.shownUnread, format: .number)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.small)
                    .padding(.vertical, Space.hairline)
                    .frame(minWidth: Metrics.unreadCount)
                    .background(Color("Brand"), in: .capsule)
                    .accessibilityLabel("\(channel.shownUnread) 則未讀")
            }
        }
        .padding(.vertical, Space.tight)
    }

    /// Bold name: messages not read, or an announcement not opened yet.
    private var unread: Bool { channel.shownUnread > 0 || (channel.announcements ?? 0) > 0 }
}
