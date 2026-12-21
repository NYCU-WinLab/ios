import Intents
import UserNotifications

/// Makes a chat push a communication notification: the sender's picture and name on it, as Messages shows them,
/// grouped per conversation. The portal marks such pushes with mutable-content and says who sent the message
/// (`chat.author`, portal#816). Anything else, or anything that fails or runs out of time, is shown as it came.
/// The message text is never logged.
final class NotificationService: UNNotificationServiceExtension {
    private var original: UNNotificationContent?
    private var deliver: ((UNNotificationContent) -> Void)?
    private var work: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void)
    {
        original = request.content
        deliver = contentHandler
        let content = request.content
        work = Task { @MainActor in
            let shown = await Sender.communication(content) ?? content
            finish(shown)
        }
    }

    /// iOS ends the extension after about 30 seconds: the notification goes as it came.
    override func serviceExtensionTimeWillExpire() {
        work?.cancel()
        if let original { finish(original) }
    }

    private func finish(_ content: UNNotificationContent) {
        deliver?(content)
        deliver = nil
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
        return try? content.updating(from: intent)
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
