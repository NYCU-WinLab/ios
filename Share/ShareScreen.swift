import SwiftUI
import WinLabUI

/// Share, then WinLab: pick a conversation (the most recent first, or search), add words if wanted, and send. The
/// files go up with the member's own token and the message is sent as them, as in the app's own composer.
struct ShareScreen: View {
    let providers: [NSItemProvider]
    let done: () -> Void
    let cancel: () -> Void
    let openApp: () -> Void

    @State private var portal = Portal(auth: Auth())
    @State private var channels: [Channel]?
    @State private var shared = SharedItems()
    @State private var failed: String?
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Group {
                if !portal.auth.signedIn {
                    signedOut
                } else if let channels {
                    List(shown(channels)) { channel in
                        NavigationLink(value: channel) { ShareRow(channel: channel) }
                    }
                    .listStyle(.plain)
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
                    .navigationDestination(for: Channel.self) { channel in
                        ShareCompose(channel: channel, shared: shared, done: done)
                    }
                } else if let failed {
                    ContentUnavailableView(failed, systemImage: "wifi.exclamationmark")
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("傳到 WinLab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消", action: cancel) }
            }
        }
        .environment(portal)
        .task {
            guard portal.auth.signedIn else { return }
            // Read what was shared while the list loads (a task on the main actor, as the providers are).
            let loaded = Task { await Shared.load(providers) }
            do {
                let list = try await portal.run("list_channels", as: ChannelList.self)
                channels = list.channels.sorted { ($0.last_at ?? .distantPast) > ($1.last_at ?? .distantPast) }
            } catch {
                failed = error.localizedDescription
            }
            shared.items = await loaded.value
        }
    }

    private var signedOut: some View {
        VStack(spacing: Space.large) {
            Text("請先在 WinLab 登入").font(.headline)
            Button("打開 WinLab", action: openApp).buttonStyle(.glassProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The search matches a channel's name, or the name of the person in a direct conversation.
    private func shown(_ channels: [Channel]) -> [Channel] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return channels }
        return channels.filter {
            $0.name.localizedCaseInsensitiveContains(words)
                || ($0.peer?.display_name.localizedCaseInsensitiveContains(words) ?? false)
        }
    }
}

/// One conversation in the list: the person's picture or the channel's mark, and its name.
struct ShareRow: View {
    let channel: Channel

    var body: some View {
        HStack(spacing: Space.medium) {
            if channel.isDM {
                PersonAvatar(person: channel.peer)
            } else {
                Image(systemName: channel.winlab == true ? "megaphone" : channel.kind == "private" ? "lock" : "number")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(width: Control.field, height: Control.field)
                    .accessibilityHidden(true)
            }
            Text(channel.name).lineLimit(1)
        }
    }
}

/// What will be sent to one conversation: the pictures and files, and the words (the shared text or link, which the
/// member may change). A failure keeps everything and says why.
struct ShareCompose: View {
    @Environment(Portal.self) private var portal
    let channel: Channel
    /// Observed, not copied: a pushed page keeps the value it was made with, and the items often arrive after it.
    let shared: SharedItems
    let done: () -> Void

    private var items: [Shared]? { shared.items }

    @State private var text = ""
    @State private var sending = false
    @State private var filled = false
    @State private var failed: String?

    private var files: [Shared] { (items ?? []).filter { if case .file = $0 { true } else { false } } }

    var body: some View {
        Form {
            if items == nil {
                Section {
                    HStack(spacing: Space.small) {
                        ProgressView()
                        Text("正在讀取分享的內容").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("正在讀取分享的內容")
                }
            } else if !files.isEmpty {
                Section {
                    ScrollView(.horizontal) {
                        HStack(spacing: Space.small) {
                            ForEach(files) { item in
                                if case .file(let name, _, let picture) = item { SharedThumb(name: name, picture: picture) }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            Section("訊息") {
                TextField("", text: $text, axis: .vertical)
                    .lineLimit(1...8)
                    .accessibilityLabel("訊息")
            }
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if sending { ProgressView() } else {
                    Button("傳送") { Task { await send() } }
                        .disabled(items == nil
                            || files.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear(perform: fill)
        .onChange(of: items == nil) { fill() }
        .alert(failed ?? "", isPresented: Binding(get: { failed != nil }, set: { _ in failed = nil })) {
            Button("好") {}
        }
    }

    /// The shared text or link goes in the field once read, before anything the member typed meanwhile.
    private func fill() {
        guard let items, !filled else { return }
        filled = true
        let words = items.compactMap { if case .words(let words) = $0 { words } else { nil } }.joined(separator: "\n")
        guard !words.isEmpty else { return }
        text = text.isEmpty ? words : words + "\n" + text
    }

    private func send() async {
        guard items != nil else { return }
        sending = true
        defer { sending = false }
        do {
            var ids: [String] = []
            for case .file(let name, let data, _) in files {
                guard data.count <= Shared.largest else { throw PortalError("\(name) 超過 10 MB") }
                struct Uploaded: Decodable { let attachment_id: String }
                let uploaded = try await portal.run(
                    "upload_chat_attachment",
                    ["channel_id": channel.id, "name": name, "base64": data.base64EncodedString()], as: Uploaded.self)
                ids.append(uploaded.attachment_id)
            }
            try await portal.send("send_chat_message", [
                "channel_id": channel.id, "body": text.trimmingCharacters(in: .whitespacesAndNewlines),
                "attachment_ids": ids, "client_ref": UUID().uuidString,
            ])
            done()
        } catch {
            failed = error.localizedDescription
        }
    }
}

/// A picture, or a document's symbol and name, waiting to be sent.
struct SharedThumb: View {
    let name: String
    let picture: UIImage?

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                VStack(spacing: Space.hairline) {
                    Image(systemName: "doc").font(.title2)
                    Text(name).font(.caption2).lineLimit(2).multilineTextAlignment(.center)
                }
                .padding(Space.small)
                .foregroundStyle(.secondary)
                .background(.fill.tertiary)
            }
        }
        .frame(width: ShareMetrics.thumbnail, height: ShareMetrics.thumbnail)
        .clipShape(.rect(cornerRadius: Corner.inner))
        .accessibilityLabel(picture == nil ? name : "圖片 \(name)")
    }
}

/// What was shared, nil until every item is read.
@Observable
final class SharedItems {
    var items: [Shared]?
}

enum ShareMetrics {
    /// A picture or file waiting to be sent.
    static let thumbnail: CGFloat = 72
}
