import Intents
import UserNotifications

/// Makes a chat push a communication notification: the sender's picture and name on it, as Messages shows them,
/// grouped per conversation. The portal marks such pushes with mutable-content and says who sent the message
/// (`chat.author`, portal#816). Anything else, or anything that fails or runs out of time, is shown as it came.
/// The message text is never logged.
nonisolated final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    /// What to deliver as it came, and the handler, taken once: by the finished work or by the expiry, whichever
    /// comes first.
    private let lock = NSLock()
    private var original: UNNotificationContent?
    private var deliver: ((UNNotificationContent) -> Void)?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void)
    {
        // Immutable, though the SDK does not mark it Sendable.
        nonisolated(unsafe) let content = request.content
        lock.withLock {
            original = content
            deliver = contentHandler
        }
        Task { @MainActor in
            let shown = await Sender.communication(content) ?? content
            self.finish(shown)
        }
    }

    /// iOS ends the extension after about 30 seconds: the notification goes as it came.
    override func serviceExtensionTimeWillExpire() {
        if let original = lock.withLock({ original }) { finish(original) }
    }

    private func finish(_ content: UNNotificationContent) {
        let handler = lock.withLock { () -> ((UNNotificationContent) -> Void)? in
            defer { deliver = nil }
            return deliver
        }
        handler?(content)
    }
}

@MainActor
enum Sender {
    /// The notification updated from an incoming INSendMessageIntent, or nil when it has no chat sender.
    static func communication(_ content: UNNotificationContent) async -> UNNotificationContent? {
        guard let chat = content.userInfo["chat"] as? [String: Any],
              let channel = chat["channel_id"] as? String,
              let author = chat["author"] as? [String: Any],
              let id = author["id"] as? String,
              let name = author["display_name"] as? String
        else { return nil }
        let agent = author["kind"] as? String == "agent"
        let picture = author["avatar"] is String ? await avatar(id, agent: agent) : nil
        let sender = INPerson(personHandle: INPersonHandle(value: id, type: .unknown), nameComponents: nil,
                              displayName: name, image: picture.map { INImage(imageData: $0) },
                              contactIdentifier: nil, customIdentifier: id)
        // A channel is a group: its name over the sender's; a direct message is the sender alone.
        let group = (chat["channel_kind"] as? String) == "dm" ? nil : (chat["channel_name"] as? String)
        let intent = INSendMessageIntent(
            recipients: group == nil ? nil : [], outgoingMessageType: .outgoingMessageText, content: content.body,
            speakableGroupName: group.map { INSpeakableString(spokenPhrase: $0) },
            conversationIdentifier: channel, serviceName: nil, sender: sender, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        try? await interaction.donate()
        if let updated = try? content.updating(from: intent) { return updated }
        // Without the communication entitlement (a simulator build signed to run locally) iOS refuses the update:
        // the sender's name still leads, as the portal's own title does.
        let plain = content.mutableCopy() as! UNMutableNotificationContent
        plain.title = group.map { "\(name)，#\($0)" } ?? name
        return plain
    }

    /// The sender's small picture (get_member_avatar or get_agent_avatar), with the member's own token.
    private static func avatar(_ id: String, agent: Bool) async -> Data? {
        let portal = Portal(auth: Auth())
        guard portal.auth.signedIn else { return nil }
        struct Picture: Decodable { let base64: String }
        let picture = try? await portal.run(agent ? "get_agent_avatar" : "get_member_avatar",
                                            [agent ? "agent_id" : "user_id": id, "size": "small"],
                                            as: Picture?.self)
        return picture.flatMap { Data(base64Encoded: $0.base64) }
    }
}
