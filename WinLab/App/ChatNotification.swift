import Foundation
import UserNotifications

/// A chat notification's actions: Reply (a line of text sent as the member) and Mark as read. The portal marks its chat
/// pushes with this category and says which message each is about (`chat`: channel_id, seq, thread_root_id); an older
/// push without `chat` still gives the channel in its url.
enum ChatNotification {
    static let category = "chat-message"
    static let reply = "reply"
    static let read = "read"

    /// Registered at launch, before any notification can arrive.
    static func register() {
        let reply = UNTextInputNotificationAction(identifier: reply, title: "回覆", options: [],
                                                  textInputButtonTitle: "傳送", textInputPlaceholder: "")
        let read = UNNotificationAction(identifier: read, title: "標為已讀", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [reply, read], intentIdentifiers: [],
                                   options: []),
        ])
    }

    /// The message a notification is about.
    struct Message {
        let channel: String
        let seq: Int?
        let threadRoot: String?

        init?(_ info: [AnyHashable: Any]) {
            if let chat = info["chat"] as? [String: Any], let channel = chat["channel_id"] as? String {
                self.channel = channel
                seq = chat["seq"] as? Int
                threadRoot = chat["thread_root_id"] as? String
                return
            }
            // /chat/<channel id>[?m=<seq>]
            let url = info["url"] as? String ?? ""
            let parts = url.split(separator: "/").map(String.init)
            guard let index = parts.firstIndex(of: "chat"), index + 1 < parts.count else { return nil }
            channel = String(parts[index + 1].prefix(36))
            seq = nil
            threadRoot = nil
        }
    }

    /// Sends the reply as the member, then marks the conversation read up to the message: answering it is reading
    /// it. A reply to a message in a thread goes to that thread.
    static func send(_ text: String, to message: Message, portal: Portal) async throws {
        var input: [String: Any] = ["channel_id": message.channel, "body": text, "client_ref": UUID().uuidString]
        if let root = message.threadRoot { input["thread_root_id"] = root }
        try await portal.send("send_chat_message", input)
        try? await markRead(message, portal: portal)
    }

    static func markRead(_ message: Message, portal: Portal) async throws {
        var input: [String: Any] = ["channel_id": message.channel]
        if let seq = message.seq { input["seq"] = seq }
        try await portal.send("mark_channel_read", input)
        await clear(message.channel)
        Lab.reload()
    }

    /// The conversation's notifications leave the list once it is read.
    static func clear(_ channel: String) async {
        let center = UNUserNotificationCenter.current()
        let shown = await center.deliveredNotifications()
        let ids = shown.filter { Message($0.request.content.userInfo)?.channel == channel }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// A reply that did not go: says so, keeps the words in the notification, and offers Reply again. The text is
    /// never logged.
    static func failed(_ text: String, original: UNNotificationContent, reason: String) {
        let content = UNMutableNotificationContent()
        content.title = "回覆沒有傳出去"
        content.subtitle = reason
        content.body = text
        content.userInfo = original.userInfo
        content.threadIdentifier = original.threadIdentifier
        content.categoryIdentifier = category
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                                                     trigger: nil))
    }
}
