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
    /// Who is in the call now.
    let in_call: [Person]?

    var live: Bool { ended_at == nil && (state == "active" || state == "ringing") }
}

struct Voter: Decodable, Hashable {
    let id: String?
    let display_name: String
}

/// A poll in a message (body is its question), as list_messages and vote_poll give it.
struct Poll: Decodable, Hashable {
    struct Option: Decodable, Hashable, Identifiable {
        let id: String
        let text: String
        let count: Int
        let mine: Bool
        let people: [Voter]?
    }

    let multiple: Bool
    let closes_at: Date?
    let closed: Bool
    let voters: Int
    let options: [Option]

    /// The poll with these as the member's whole choice: only their own vote moves.
    func choosing(_ ids: [String]) -> Poll {
        let had = options.contains(where: \.mine)
        return Poll(multiple: multiple, closes_at: closes_at, closed: closed,
                    voters: voters + (ids.isEmpty ? 0 : 1) - (had ? 1 : 0),
                    options: options.map { option in
                        let mine = ids.contains(option.id)
                        return Option(id: option.id, text: option.text,
                                      count: option.count + (mine ? 1 : 0) - (option.mine ? 1 : 0), mine: mine,
                                      people: option.people)
                    })
    }
}

/// A task in its message: whoever sent it or is assigned changes it on the website.
struct MessageTask: Decodable, Hashable {
    let status: String
    let due_on: String?
    let assignees: [Voter]
}

/// A lab announcement in the WinLab channel.
struct Notice: Decodable, Hashable {
    let id: String
    let unread: Bool
}

/// The replies to a message, on the website's thread.
struct Replies: Decodable, Hashable {
    let count: Int
}

/// A portal object a message points at, drawn as a card (get_card reads it).
struct Ref: Decodable, Hashable {
    let kind: String
    let id: String
}

struct Message: Decodable, Identifiable, Hashable {
    let id: String
    let seq: Int
    let thread_root_id: String?
    let thread_title: String?
    let author: Person?
    let system: String?
    let body: String
    let deleted: Bool
    let at: Date
    let edited_at: Date?
    let reply_to: ReplyTo?
    let attachments: [Attachment]
    let call: CallCard?
    let reactions: [Reaction]
    var poll: Poll?
    let task: MessageTask?
    let announcement: Notice?
    let replies: Replies?
    let refs: [Ref]?

    /// Fields a newer portal adds are optional: an older app still reads the page.
    enum CodingKeys: String, CodingKey {
        case id, seq, thread_root_id, thread_title, author, system, body, deleted, at, edited_at, reply_to, attachments,
             call, reactions, poll, task, announcement, replies, refs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        seq = try c.decode(Int.self, forKey: .seq)
        thread_root_id = try c.decodeIfPresent(String.self, forKey: .thread_root_id)
        thread_title = try? c.decodeIfPresent(String.self, forKey: .thread_title)
        author = try c.decodeIfPresent(Person.self, forKey: .author)
        system = try c.decodeIfPresent(String.self, forKey: .system)
        body = try c.decode(String.self, forKey: .body)
        deleted = try c.decode(Bool.self, forKey: .deleted)
        at = try c.decode(Date.self, forKey: .at)
        edited_at = try? c.decodeIfPresent(Date.self, forKey: .edited_at)
        reply_to = try c.decodeIfPresent(ReplyTo.self, forKey: .reply_to)
        attachments = (try? c.decodeIfPresent([Attachment].self, forKey: .attachments)) ?? []
        call = try? c.decodeIfPresent(CallCard.self, forKey: .call)
        reactions = (try? c.decodeIfPresent([Reaction].self, forKey: .reactions)) ?? []
        poll = try? c.decodeIfPresent(Poll.self, forKey: .poll)
        task = try? c.decodeIfPresent(MessageTask.self, forKey: .task)
        announcement = try? c.decodeIfPresent(Notice.self, forKey: .announcement)
        replies = try? c.decodeIfPresent(Replies.self, forKey: .replies)
        refs = try? c.decodeIfPresent([Ref].self, forKey: .refs)
    }
}

struct MessagePage: Decodable {
    let channel_id: String
    let last_seq: Int
    let last_read_seq: Int
    let messages: [Message]
}

/// One of the lab's members (list_members): the one source of who has a picture, for the places whose own action
/// gives an id or an email only.
struct Member: Decodable {
    let id: String
    let name: String
    let username: String?
    let email: String?
    let avatar: String?

    var person: Person { Person(id: id, kind: "member", display_name: name, note: nil, avatar: avatar) }
}

struct Me: Decodable {
    let id: String
    let name: String
    let email: String?
    let username: String?
}
