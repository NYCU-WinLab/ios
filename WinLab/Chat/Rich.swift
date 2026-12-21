import MapKit
import SwiftUI
import UIKit
import ZyxUI

// The kinds of message the website draws beyond words (app/chat/[id]/messages.tsx): polls, tasks, announcements,
// cards of portal objects (refs), maps of map links, files and replies. Each sits in the bubble column at full
// bubble width. A kind the app does not know is a card that opens the message on the website, never a bare title.

/// The address of a message on the website.
func webAddress(_ portal: Portal, channel: String, seq: Int) -> URL {
    var parts = URLComponents(url: portal.base.appending(path: "chat/\(channel)"), resolvingAgainstBaseURL: false)!
    parts.queryItems = [URLQueryItem(name: "m", value: String(seq))]
    return parts.url!
}

/// The frame every card shares: a rounded box with a hairline, as wide as the bubble column.
struct CardFrame<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: Corner.bubble, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.bubble, style: .continuous).strokeBorder(.separator))
            .frame(maxWidth: Metrics.cardWidth)
    }
}

// MARK: Poll

/// A poll as on the website: the question, each option with its bar and count, the member's choice ticked, closed
/// polls only show results. A tap votes (one option, or toggles one of several).
struct PollCard: View {
    let question: String
    let poll: Poll
    let vote: (([String]) -> Void)?

    var body: some View {
        CardFrame {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Image(systemName: "chart.bar.fill").foregroundStyle(Color("Brand"))
                    MessageText(text: question).font(.body.weight(.semibold))
                }
                ForEach(poll.options) { option in
                    Button { choose(option) } label: { row(option) }
                        .buttonStyle(.plain)
                        .disabled(poll.closed || vote == nil)
                        .accessibilityLabel("\(option.text) \(option.count) 票\(option.mine ? " 已選" : "")")
                }
                Text(footer).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(Space.large)
        }
        .accessibilityIdentifier("poll")
    }

    private func row(_ option: Poll.Option) -> some View {
        let share = poll.voters == 0 ? 0 : Double(option.count) / Double(poll.voters)
        return HStack(spacing: Space.small) {
            Image(systemName: option.mine ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(option.mine ? AnyShapeStyle(Color("Brand")) : AnyShapeStyle(.tertiary))
            Text(option.text).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(option.count)").monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, Space.medium)
        .padding(.vertical, Space.small)
        .background(alignment: .leading) {
            GeometryReader { box in
                Rectangle().fill(Color("Brand").opacity(option.mine ? 0.22 : 0.1))
                    .frame(width: box.size.width * share)
            }
        }
        .background(.fill.quaternary)
        .clipShape(.rect(cornerRadius: Corner.inner, style: .continuous))
        .contentShape(.rect)
    }

    private var footer: String {
        let people = "\(poll.voters) 人投票"
        if poll.closed { return "\(people)，已結束" }
        let kind = poll.multiple ? "可複選" : "單選"
        guard let end = poll.closes_at else { return "\(people)，\(kind)" }
        return "\(people)，\(kind)，\(end.chatTime) 截止"
    }

    private func choose(_ option: Poll.Option) {
        guard let vote, !poll.closed else { return }
        let chosen = poll.options.filter(\.mine).map(\.id)
        if poll.multiple {
            vote(option.mine ? chosen.filter { $0 != option.id } : chosen + [option.id])
        } else {
            vote(option.mine ? [] : [option.id])
        }
    }
}

// MARK: Task

/// A task as on the website: its status, subject, due day and who it is for. The status changes on the website.
struct TaskCard: View {
    let title: String
    let task: MessageTask
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            CardFrame {
                VStack(alignment: .leading, spacing: Space.small) {
                    HStack(spacing: Space.small) {
                        Label(Self.label[task.status] ?? task.status, systemImage: Self.symbol[task.status] ?? "circle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Self.tone(task.status))
                        Spacer()
                        if let due = task.due_on { Text("\(Self.day(due)) 前").font(.footnote).foregroundStyle(.secondary) }
                    }
                    Text(title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    if !task.assignees.isEmpty {
                        Text(task.assignees.map(\.display_name).joined(separator: "、"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(Space.large)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("task")
    }

    static let label = ["open": "待辦", "doing": "進行中", "blocked": "卡住", "done": "完成", "cancelled": "取消"]
    static let symbol = ["open": "circle", "doing": "circle.lefthalf.filled", "blocked": "exclamationmark.circle",
                         "done": "checkmark.circle.fill", "cancelled": "xmark.circle"]

    static func tone(_ status: String) -> Color {
        switch status {
        case "doing": Color("Brand")
        case "blocked": .orange
        case "done": .green
        default: .secondary
        }
    }

    static func day(_ text: String) -> String {
        let parts = text.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return text }
        return "\(m)/\(d)"
    }
}

// MARK: Announcement

/// A lab announcement: marked as one, its title, then its words; unread ones carry a dot.
struct AnnouncementCard: View {
    let title: String?
    let words: String
    let unread: Bool

    var body: some View {
        CardFrame {
            VStack(alignment: .leading, spacing: Space.small) {
                HStack(spacing: Space.small) {
                    Label("公告", systemImage: "megaphone.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color("Brand"))
                    if unread {
                        Circle().fill(.red).frame(width: Space.small, height: Space.small).accessibilityLabel("未讀")
                    }
                }
                if let title { Text(title).font(.headline) }
                if !words.isEmpty { MessageText(text: words) }
            }
            .padding(Space.large)
        }
        .accessibilityIdentifier("announcement")
    }
}

// MARK: Object cards

/// What get_card says a card shows.
struct CardView: Decodable, Hashable {
    let title: String
    let detail: String?
    let thumb: String?
    let look: String?
    /// A photo card's photos, this one first.
    let tiles: [String]?
    let open: Bool?
    let starts: Date?
    let ends: Date?
    let cancelled: Bool?
    let likes: Int?
    let running: Bool?
}

struct CardRead: Decodable {
    let href: String
    let card: CardView
}

/// The cards read in this run of the app, so a card keeps its size when its row comes back into view.
@MainActor
final class Cards {
    static let shared = Cards()
    enum State { case shown(CardRead), hidden, failed }
    private var read: [String: State] = [:]

    func card(_ portal: Portal, message: String, ref: Ref) async -> State {
        let key = "\(message):\(ref.kind):\(ref.id)"
        if let known = read[key] { return known }
        let state: State
        do {
            state = .shown(try await portal.run("get_card", ["message_id": message, "kind": ref.kind, "id": ref.id],
                                                as: CardRead.self))
        } catch let error as PortalError where error.refused {
            state = .hidden
        } catch {
            return .failed
        }
        read[key] = state
        return state
    }

    func cached(message: String, ref: Ref) -> State? { read["\(message):\(ref.kind):\(ref.id)"] }
}

/// The pictures of cards at the portal's own paths, read with the member's token and kept for this run of the app.
@MainActor
final class CardPictures {
    static let shared = CardPictures()
    private var memory: [String: UIImage] = [:]
    private var loading: [String: Task<UIImage?, Never>] = [:]

    func cached(_ path: String) -> UIImage? { memory[path] }

    func image(_ path: String, portal: Portal) async -> UIImage? {
        if let image = memory[path] { return image }
        if let task = loading[path] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let data = await portal.picture(path) else { return nil }
            return UIImage(data: data)
        }
        loading[path] = task
        let image = await task.value
        loading[path] = nil
        if let image { memory[path] = image }
        return image
    }
}

/// A portal object in a message (refs), as the reader may see it: its words and what its kind adds, one they may not
/// see says only what it is, one that could not be read is a link to the website.
struct ObjectCard: View {
    @Environment(Portal.self) private var portal
    @Environment(\.openURL) private var openURL
    let message: String
    let ref: Ref
    let fallback: URL
    @State private var state: Cards.State?

    var body: some View {
        Group {
            switch state {
            case .shown(let read): shown(read)
            case .hidden: hidden
            case .failed: link(fallback, title: "開啟\(Self.name(ref.kind))", detail: nil)
            case nil: CardFrame { Color.clear.frame(height: Metrics.cardRow) }.redacted(reason: .placeholder)
            }
        }
        .task(id: ref) {
            if let known = Cards.shared.cached(message: message, ref: ref) { state = known; return }
            state = await Cards.shared.card(portal, message: message, ref: ref)
        }
        .accessibilityIdentifier("card-\(ref.kind)")
    }

    private func shown(_ read: CardRead) -> some View {
        let card = read.card
        let url = URL(string: read.href, relativeTo: portal.base)?.absoluteURL ?? fallback
        var detail = card.detail
        var badge: String?
        switch card.look {
        case "bento": badge = card.open == true ? "點餐中" : "已截止"
        case "meeting":
            if card.cancelled == true { badge = "已取消" }
            else if let starts = card.starts { detail = [starts.chatTime, detail].compactMap { $0 }.joined(separator: "\n") }
        case "photo": if let likes = card.likes, likes > 0 { badge = "\(likes) 個讚" }
        case "music": badge = card.running == true ? "播放中" : "暫停"
        default: break
        }
        return link(url, title: card.title, detail: detail, badge: badge, thumb: Self.thumb(card))
    }

    /// Where a card's picture is: a photo card's first photo, else the card's thumb.
    static func thumb(_ card: CardView) -> String? {
        if card.look == "photo", let first = card.tiles?.first { return "/gallery/media/\(first)/thumb" }
        return card.thumb
    }

    private var hidden: some View {
        CardFrame {
            Label("你看不到\(Self.one(ref.kind))", systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
                .padding(Space.large)
        }
    }

    private func link(_ url: URL, title: String, detail: String?, badge: String? = nil, thumb: String? = nil)
        -> some View {
        Button { openURL(url) } label: {
            CardFrame {
                HStack(spacing: Space.medium) {
                    if let thumb, thumb.hasPrefix("/") {
                        CardPicture(path: thumb, symbol: Self.symbol(ref.kind))
                    } else if let thumb, thumb.hasPrefix("https://"), let image = URL(string: thumb) {
                        AsyncImage(url: image) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                            .frame(width: Metrics.cardThumb, height: Metrics.cardThumb)
                            .background(.fill.tertiary)
                            .clipShape(.rect(cornerRadius: Corner.inner))
                    } else {
                        Image(systemName: Self.symbol(ref.kind))
                            .font(.title3)
                            .foregroundStyle(Color("Brand"))
                            .frame(width: Metrics.cardThumb, height: Metrics.cardThumb)
                            .background(Color("Brand").opacity(0.12), in: .rect(cornerRadius: Corner.inner))
                    }
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        HStack(spacing: Space.small) {
                            Text(title).font(.body.weight(.semibold)).lineLimit(1)
                            if let badge {
                                Text(badge).font(.caption2.weight(.semibold))
                                    .padding(.horizontal, Space.small).padding(.vertical, Space.hairline)
                                    .background(.fill.tertiary, in: .capsule)
                            }
                        }
                        if let detail, !detail.isEmpty {
                            Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                }
                .padding(Space.medium)
                .frame(minHeight: Metrics.cardRow)
            }
        }
        .buttonStyle(.plain)
    }

    static func name(_ kind: String) -> String { names[kind]?.0 ?? "卡片" }
    static func one(_ kind: String) -> String { names[kind]?.1 ?? "這張卡片" }
    private static let names = [
        "photo": ("照片", "這張照片"), "bento": ("便當單", "這張便當單"), "meeting": ("會議", "這場會議"),
        "file": ("雲端檔案", "這個檔案"), "music": ("現在播放", "現在播放的歌"), "wiki": ("Wiki 頁", "這頁 Wiki"),
        "approve": ("簽核文件", "這份文件"), "trip": ("出差", "這趟出差"), "playlist": ("歌單", "這個歌單"),
    ]

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "photo": "photo"
        case "bento": "takeoutbag.and.cup.and.straw"
        case "meeting": "calendar"
        case "file": "doc"
        case "music": "music.note"
        case "wiki": "book.closed"
        case "approve": "signature"
        case "trip": "airplane"
        case "playlist": "music.note.list"
        default: "square.grid.2x2"
        }
    }
}

/// A card's picture at a portal path; the kind's symbol until it comes, and when it cannot be read.
private struct CardPicture: View {
    @Environment(Portal.self) private var portal
    let path: String
    let symbol: String
    @State private var image: UIImage?
    @State private var tried = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .accessibilityIdentifier("card-picture")
            } else if tried {
                Color("Brand").opacity(0.12).overlay {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Color("Brand"))
                }
            } else {
                Color.clear
            }
        }
        .frame(width: Metrics.cardThumb, height: Metrics.cardThumb)
        .background(.fill.tertiary)
        .clipShape(.rect(cornerRadius: Corner.inner))
        .task(id: path) {
            image = CardPictures.shared.cached(path)
            if image == nil { image = await CardPictures.shared.image(path, portal: portal) }
            tried = true
        }
    }
}

// MARK: Maps

/// A Google or Apple Maps link in a message, drawn as a map of its place, as the website's MessageMaps.
struct MapCard: View {
    @Environment(Portal.self) private var portal
    @Environment(\.openURL) private var openURL
    let link: URL
    @State private var place: MapPlace?
    @State private var looked = false

    var body: some View {
        Button { openURL(link) } label: {
            CardFrame {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        if let spot = place?.spot {
                            Map(initialPosition: .region(MKCoordinateRegion(
                                center: spot, latitudinalMeters: 600, longitudinalMeters: 600))) {
                                Marker(place?.label ?? "", coordinate: spot).tint(Color("Brand"))
                            }
                            .allowsHitTesting(false)
                        } else {
                            Rectangle().fill(.fill.tertiary)
                                .overlay { Image(systemName: "map").font(.largeTitle).foregroundStyle(.tertiary) }
                        }
                    }
                    .frame(height: Metrics.mapHeight)
                    Label(place?.label ?? Self.app(link), systemImage: "mappin.and.ellipse")
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .padding(Space.medium)
                }
                .clipShape(.rect(cornerRadius: Corner.bubble, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map")
        .task(id: link) {
            guard !looked else { return }
            looked = true
            place = await MapPlaces.shared.place(portal, link)
        }
    }

    static func app(_ url: URL) -> String { url.host()?.contains("apple") == true ? "Apple 地圖" : "Google 地圖" }

    /// The map links of a text, at most 3 (the website's MAX_MAPS).
    static func links(_ text: String) -> [URL] {
        guard text.contains("map") || text.contains("goo.gl") else { return [] }
        if let known = found[text] { return known }
        let urls = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        let maps = Array(urls.filter(isMap).prefix(3))
        found[text] = maps
        return maps
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static var found: [String: [URL]] = [:]

    static func isMap(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        let path = url.path()
        if host == "maps.app.goo.gl" || host == "maps.apple.com" || host == "maps.apple" { return true }
        if host == "goo.gl" { return path.hasPrefix("/maps") }
        if host.hasPrefix("maps.google.") { return true }
        return (host.hasPrefix("www.google.") || host.hasPrefix("google.")) && path.hasPrefix("/maps")
    }
}

struct MapPlace: Hashable {
    let label: String?
    let spot: CLLocationCoordinate2D?

    static func == (a: MapPlace, b: MapPlace) -> Bool { a.label == b.label }
    func hash(into hasher: inout Hasher) { hasher.combine(label) }
}

/// Places of map links, asked of the portal once a run (get_map_place), then found on the map by name when the
/// answer is a name or address.
@MainActor
final class MapPlaces {
    static let shared = MapPlaces()
    private var known: [URL: MapPlace] = [:]

    func place(_ portal: Portal, _ link: URL) async -> MapPlace? {
        if let place = known[link] { return place }
        struct Found: Decodable { let query: String; let name: String? }
        struct Answer: Decodable { let place: Found? }
        guard let found = try? await portal.run("get_map_place", ["url": link.absoluteString], as: Answer.self).place
        else { return nil }
        var spot = Self.pair(found.query)
        if spot == nil {
            let search = MKLocalSearch.Request()
            search.naturalLanguageQuery = found.name ?? found.query
            spot = try? await MKLocalSearch(request: search).start().mapItems.first?.location.coordinate
        }
        let place = MapPlace(label: found.name ?? (spot == nil ? found.query : nil), spot: spot)
        known[link] = place
        return place
    }

    /// "24.787,120.997" as a point.
    static func pair(_ text: String) -> CLLocationCoordinate2D? {
        let parts = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let lat = parts[0], let lng = parts[1], abs(lat) <= 90, abs(lng) <= 180 else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
}

// MARK: Files

/// A file that is not a picture: its name and kind. A tap downloads it (the progress on the card) and previews it;
/// a failure says why under the name, and another tap tries again.
struct FileCard: View {
    let file: Attachment
    let state: FileDownloads.State
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            CardFrame {
                HStack(spacing: Space.medium) {
                    Image(systemName: file.content_type == "application/pdf" ? "doc.richtext" : "doc")
                        .font(.title3).foregroundStyle(Color("Brand"))
                        .frame(width: Metrics.cardThumb, height: Metrics.cardThumb)
                        .background(Color("Brand").opacity(0.12), in: .rect(cornerRadius: Corner.inner))
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(file.name).font(.callout.weight(.semibold)).lineLimit(2)
                        if case .failed(let reason) = state {
                            Text(reason).font(.caption).foregroundStyle(.red)
                                .accessibilityIdentifier("file-error")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    switch state {
                    case .loading(let done):
                        Group {
                            if let done { ProgressView(value: done) } else { ProgressView() }
                        }
                        .progressViewStyle(.circular)
                        .accessibilityIdentifier("file-progress")
                    case .failed:
                        Image(systemName: "arrow.clockwise.circle").foregroundStyle(.secondary)
                    case .idle:
                        Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                    }
                }
                .padding(Space.medium)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("file")
    }
}
