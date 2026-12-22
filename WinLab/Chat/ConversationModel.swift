import SwiftUI
import UIKit

/// One channel's timeline: the newest page first, older pages as the member scrolls up, newer messages as the change
/// stream says something happened. Sending shows the message at once and keeps it until the portal holds it.
@Observable
final class ConversationModel {
    let channel: Channel
    private(set) var messages: [Message] = []
    private(set) var pending: [Pending] = []
    private(set) var hasOlder = true
    private(set) var failed: String?
    /// The first page came back (or failed): the timeline shows only then, already at its newest message.
    private(set) var loaded = false
    /// Where the member left this conversation, as the distance from the end of the timeline to the bottom of the
    /// screen (nil: at the newest message). A plain stack has its full height at once, so the distance comes back
    /// exactly.
    var readingAt: CGFloat?
    /// The newest message is in sight: new messages are followed only then, so reading back never jumps.
    var atBottom = true
    /// The distance from the end while scrolling: read only when the scroll stops, so it redraws nothing.
    @ObservationIgnored var fromEnd: CGFloat = 0
    @ObservationIgnored private var loadingOlder = false
    private var lastRead = 0
    /// The member's choices on their way to the portal, by message: every page read meanwhile shows them.
    @ObservationIgnored private var votes: [String: [String]] = [:]
    /// Pages are asked for in order, and an answer older than the one shown is dropped.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var shown = 0

    /// A message on its way: shown under the timeline until the portal returns it, or with a retry when it failed.
    struct Pending: Identifiable {
        let id = UUID().uuidString
        let body: String
        let images: [UIImage]
        let replyTo: Message?
        var failed = false
    }

    init(channel: Channel) { self.channel = channel }

    /// The newest page, read again whole: also catches edits, deletions and reactions on what is on screen.
    func reload(_ portal: Portal) async {
        asked += 1
        let turn = asked
        do {
            let limit = max(50, min(messages.count, 200))
            let page = try await portal.run(
                "list_messages", ["channel_id": channel.id, "limit": limit],
                as: MessagePage.self)
            guard turn > shown else { return }
            shown = turn
            // A full page that starts after the kept messages end leaves a gap: forget the kept ones and start
            // again from this page, with older messages still to load.
            if let kept = messages.last?.seq, let first = page.messages.first?.seq,
               page.messages.count >= limit, first > kept + 1 {
                messages = []
                hasOlder = true
                readingAt = nil
            }
            let older = messages.filter { $0.seq < (page.messages.first?.seq ?? 0) }
            let merged = (older + page.messages).map(voted)
            // The first page appears as it is, with no animation: the timeline opens on it.
            if loaded {
                withAnimation(.snappy) { messages = merged }
            } else {
                messages = merged
            }
            if messages.count == page.messages.count { hasOlder = page.messages.count >= 50 }
            failed = nil
            loaded = true
            await markRead(portal)
        } catch {
            guard turn > shown else { return }
            failed = error.localizedDescription
            loaded = true
        }
    }

    private func voted(_ message: Message) -> Message {
        guard let choice = votes[message.id], let poll = message.poll else { return message }
        var message = message
        message.poll = poll.choosing(choice)
        return message
    }

    /// Reads the page before the first message, once at a time; returns the message that was first, for the
    /// timeline to stay on it.
    @discardableResult
    func loadOlder(_ portal: Portal) async -> String? {
        guard hasOlder, !loadingOlder, let first = messages.first else { return nil }
        loadingOlder = true
        defer { loadingOlder = false }
        guard let page = try? await portal.run(
            "list_messages", ["channel_id": channel.id, "before_seq": first.seq, "limit": 50], as: MessagePage.self)
        else { return nil }
        hasOlder = page.messages.count >= 50
        messages = page.messages + messages
        return first.id
    }

    private func markRead(_ portal: Portal) async {
        guard let last = messages.last?.seq, last > lastRead else { return }
        lastRead = last
        try? await portal.send("mark_channel_read", ["channel_id": channel.id, "seq": last])
    }

    func send(_ portal: Portal, body: String, images: [UIImage], replyTo: Message?) async {
        let item = Pending(body: body, images: images, replyTo: replyTo)
        withAnimation(.snappy) { pending.append(item) }
        await deliver(portal, item)
    }

    func retry(_ portal: Portal, _ id: String) async {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending[index].failed = false
        await deliver(portal, pending[index])
    }

    func discard(_ id: String) {
        withAnimation(.snappy) { pending.removeAll { $0.id == id } }
    }

    private func deliver(_ portal: Portal, _ item: Pending) async {
        do {
            var ids: [String] = []
            for (n, image) in item.images.enumerated() {
                guard let jpeg = image.scaledForUpload().jpegData(compressionQuality: 0.8) else { continue }
                struct Uploaded: Decodable { let attachment_id: String }
                let uploaded = try await portal.run(
                    "upload_chat_attachment",
                    ["channel_id": channel.id, "name": "photo-\(n + 1).jpg", "base64": jpeg.base64EncodedString()],
                    as: Uploaded.self)
                ids.append(uploaded.attachment_id)
            }
            var input: [String: Any] = [
                "channel_id": channel.id, "body": item.body, "attachment_ids": ids, "client_ref": item.id,
            ]
            if let reply = item.replyTo { input["thread_root_id"] = reply.thread_root_id ?? reply.id }
            try await portal.send("send_chat_message", input)
            await reload(portal)
            withAnimation(.snappy) { pending.removeAll { $0.id == item.id } }
        } catch {
            if let index = pending.firstIndex(where: { $0.id == item.id }) { pending[index].failed = true }
        }
    }

    /// Sets the member's whole choice in a poll. It shows at once; the portal then hears it, one request at a time
    /// with the newest choice last, and the page is read again for everyone's counts. A choice the portal refuses goes
    /// back to what it was.
    func vote(_ portal: Portal, _ message: Message, _ options: [String]) async {
        let sending = votes[message.id] != nil
        votes[message.id] = options
        withAnimation(.snappy) { messages = messages.map(voted) }
        guard !sending else { return }
        var kept = message.poll
        do {
            var sent: [String]?
            while let choice = votes[message.id], choice != sent {
                try await portal.send("vote_poll", ["message_id": message.id, "option_ids": choice])
                sent = choice
                kept = message.poll?.choosing(choice)
                if votes[message.id] == choice { await reload(portal) }
            }
            votes[message.id] = nil
        } catch {
            votes[message.id] = nil
            withAnimation(.snappy) {
                messages = messages.map { shown in
                    guard shown.id == message.id else { return shown }
                    var back = shown
                    back.poll = kept
                    return back
                }
            }
            failed = error.localizedDescription
        }
    }

    /// Puts the emoji on the message, or takes the member's own back.
    func react(_ portal: Portal, _ message: Message, _ emoji: String) async {
        let mine = message.reactions.contains { $0.emoji == emoji && $0.mine }
        try? await portal.send(mine ? "remove_message_reaction" : "add_message_reaction",
                               ["message_id": message.id, "emoji": emoji])
        await reload(portal)
    }
}

/// The conversations opened while the app runs, one model per channel: coming back shows the messages at once, where
/// the member left them, and reads the newest page again behind them.
@MainActor
final class Conversations {
    static let shared = Conversations()
    private var models: [String: ConversationModel] = [:]

    func model(for channel: Channel) -> ConversationModel {
        if let model = models[channel.id] { return model }
        let model = ConversationModel(channel: channel)
        models[channel.id] = model
        return model
    }

    /// Signing out forgets them.
    func clear() { models = [:] }
}

extension UIImage {
    /// At most 2048 points on the long side: the portal keeps 2048 px for the large variant anyway.
    func scaledForUpload() -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > 2048 else { return self }
        let scale = 2048 / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}

/// Pictures of messages, fetched once per run of the app (get_chat_attachment, the large variant).
@MainActor
final class Pictures {
    static let shared = Pictures()
    private var cache: [String: UIImage] = [:]
    private var loading: [String: Task<UIImage?, Never>] = [:]

    func image(_ id: String, portal: Portal) async -> UIImage? {
        if let image = cache[id] { return image }
        if let task = loading[id] { return await task.value }
        let task = Task<UIImage?, Never> {
            struct File: Decodable { let base64: String }
            guard let file = try? await portal.run("get_chat_attachment", ["attachment_id": id, "variant": "large"],
                                                   as: File.self),
                  let data = Data(base64Encoded: file.base64) else { return nil }
            return UIImage(data: data)
        }
        loading[id] = task
        let image = await task.value
        loading[id] = nil
        cache[id] = image
        return image
    }
}
