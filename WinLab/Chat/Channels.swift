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
            failed = nil
        } catch { failed = error.localizedDescription }
        loaded = true
    }

    /// The unread count the app icon shows: what get_unread counts, channels set to none left out.
    var unread: Int { channels.filter { $0.notify != "none" }.reduce(0) { $0 + $1.unread } }
}

struct ChannelsScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(Push.self) private var push
    @State private var model = ChannelsModel()
    @State private var path: [Channel] = []
    @Binding var open: String?

    var body: some View {
        NavigationStack(path: $path) {
            List(model.channels) { channel in
                NavigationLink(value: channel) { ChannelRow(channel: channel) }
            }
            .listStyle(.plain)
            .overlay {
                if model.loaded && model.channels.isEmpty {
                    ContentUnavailableView(model.failed ?? "還沒有對話", systemImage: "bubble.left.and.bubble.right")
                }
            }
            .refreshable { await model.load(portal) }
            .navigationTitle("聊天")
            .navigationDestination(for: Channel.self) { channel in
                ConversationScreen(channel: channel)
            }
            .toolbar {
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
        .onChange(of: model.unread) { _, count in UNUserNotificationCenterBadge.set(count) }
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
            if channel.isDM {
                Initial(person: channel.peer)
            } else {
                Image(systemName: channel.kind == "private" ? "lock.fill" : "number")
                    .font(.headline)
                    .frame(width: Control.field, height: Control.field)
                    .background(.fill.tertiary, in: .circle)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(channel.name)
                    .font(.body.weight(channel.unread > 0 ? .semibold : .regular))
                    .lineLimit(1)
                if let at = channel.last_at {
                    Text(at, format: .relative(presentation: .named))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if channel.unread > 0 && channel.notify != "none" {
                Text(channel.unread, format: .number)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.small)
                    .padding(.vertical, Space.hairline)
                    .background(channel.mentions > 0 || channel.isDM ? Color.red : Color.secondary, in: .capsule)
                    .accessibilityLabel("\(channel.unread) 則未讀")
            }
        }
        .padding(.vertical, Space.tight)
    }
}
