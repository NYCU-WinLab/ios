import MapKit
import SwiftUI
import UIKit
import WinLabUI

// The kinds of message the website draws beyond words (app/chat/[id]/messages.tsx), fed into WinLabUI's cards:
// polls, tasks, announcements, cards of portal objects (refs), maps of map links, files and replies. A kind the app
// does not know is a card that opens the message on the website, never a bare title.

/// The address of a message on the website.
func webAddress(_ portal: Portal, channel: String, seq: Int) -> URL {
    var parts = URLComponents(url: portal.base.appending(path: "chat/\(channel)"), resolvingAgainstBaseURL: false)!
    parts.queryItems = [URLQueryItem(name: "m", value: String(seq))]
    return parts.url!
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
            case .hidden: QuietCard("你看不到\(Self.one(ref.kind))")
            case .failed: link(fallback, title: "開啟\(Self.name(ref.kind))", detail: nil)
            case nil: QuietCard(nil)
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

    /// Only a https thumbnail shows; anything else keeps the kind's symbol.
    private func link(_ url: URL, title: String, detail: String?, badge: String? = nil, thumb: String? = nil)
        -> some View {
        LinkCard(title: title, detail: detail, badge: badge, open: { openURL(url) }) {
            if let thumb, thumb.hasPrefix("/") {
                CardPicture(path: thumb, symbol: Self.symbol(ref.kind))
            } else if let thumb, thumb.hasPrefix("https://"), let image = URL(string: thumb) {
                AsyncImage(url: image) { phase in
                    CardThumbnail(image: nil, systemImage: Self.symbol(ref.kind), loading: phase.error == nil)
                        .overlay { phase.image?.resizable().scaledToFill().clipShape(.rect(cornerRadius: Corner.inner)) }
                }
            } else {
                CardSymbol(systemImage: Self.symbol(ref.kind))
            }
        }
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
        CardThumbnail(image: image, systemImage: symbol, loading: !tried)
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
                                Marker(place?.label ?? "", coordinate: spot).tint(Color.brand)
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
                .clipShape(.rect(cornerRadius: Corner.card, style: .continuous))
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
