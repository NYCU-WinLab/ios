import Foundation

// The parts of Portal's chat actions the app shows, as list_channels and list_messages return them
// (portal contract/actions.json). Fields the app does not read are left out.

struct Person: Decodable, Hashable {
    let id: String?
    let kind: String?
    let display_name: String
    let note: String?
    /// The version of their picture (null without one), as the website links /avatars/<id>?v=<avatar>.
    let avatar: String?

    /// The first letter, for the round mark where a picture would be.
    var initial: String { String(display_name.prefix(1)) }
}

struct Channel: Decodable, Identifiable, Hashable {
    let id: String
    let kind: String
    let name: String
    let peer: Person?
    let topic: String?
    let unread: Int
    let mentions: Int
    let last_seq: Int
    let last_read_seq: Int
    let notify: String
    let last_at: Date?
    /// The channel of the whole lab, where announcements are: first among the channels, as on the website.
    let winlab: Bool?
    /// Lab announcements not read yet (the WinLab channel only).
    let announcements: Int?

    var isDM: Bool { kind == "dm" }
    /// Asks for the reader (a direct message, a mention, an announcement): the count is filled, else quiet.
    var alert: Bool { isDM || mentions + (announcements ?? 0) > 0 }
    /// The number the list shows, which adds up to the app icon's: none for a channel set to no notifications.
    var shownUnread: Int { notify == "none" ? 0 : unread }
}

struct ChannelList: Decodable {
    let channels: [Channel]
}

struct Attachment: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let kind: String
    let content_type: String
    let width: Double?
    let height: Double?

    var isImage: Bool { kind == "image" }
}

struct Reaction: Decodable, Hashable {
    let emoji: String
    let count: Int
    let mine: Bool
}

struct ReplyTo: Decodable, Hashable {
    let id: String
    let seq: Int
    let author: String?
    let text: String
    let deleted: Bool
}

struct CallCard: Decodable, Hashable {
    let id: String
    let channel_id: String
    let state: String
    let ended_at: Date?
    let minutes: Double?

    var live: Bool { ended_at == nil && (state == "active" || state == "ringing") }
}

struct Message: Decodable, Identifiable, Hashable {
    let id: String
    let seq: Int
    let thread_root_id: String?
    let author: Person?
    let system: String?
    let body: String
    let deleted: Bool
    let at: Date
    let reply_to: ReplyTo?
    let attachments: [Attachment]
    let call: CallCard?
    let reactions: [Reaction]
}

struct MessagePage: Decodable {
    let channel_id: String
    let last_seq: Int
    let last_read_seq: Int
    let messages: [Message]
}

struct Me: Decodable {
    let id: String
    let name: String
}
