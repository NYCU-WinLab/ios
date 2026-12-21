import SwiftUI
import UIKit
import ZyxUI

/// A member's or an agent's round picture, as the portal's Avatar shows it: their picture when they have one, else
/// the first letter of their name in the muted color on the muted fill, the same for everyone.
struct Avatar: View {
    @Environment(Portal.self) private var portal
    let person: Person?
    var size: CGFloat = Control.field
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(.fill.tertiary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(person?.initial ?? "?")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(.separator, lineWidth: 1 / 3) }
        .accessibilityHidden(true)
        .task(id: Avatars.key(person)) {
            image = await Avatars.shared.image(person, portal: portal)
        }
    }
}

/// The pictures of members and agents: get_member_avatar and get_agent_avatar (96 px), kept by id and version in
/// memory and on disk, so a list shows them at once and a new picture (a new version) is fetched once.
@MainActor
final class Avatars {
    static let shared = Avatars()
    private var memory: [String: UIImage] = [:]
    private var loading: [String: Task<UIImage?, Never>] = [:]
    private let folder = URL.cachesDirectory.appending(path: "avatars")

    /// kind-id-version, or nil for someone without a picture.
    static func key(_ person: Person?) -> String? {
        guard let person, let id = person.id, let version = person.avatar else { return nil }
        return "\(person.kind ?? "member")-\(id)-\(version)"
    }

    func image(_ person: Person?, portal: Portal) async -> UIImage? {
        guard let key = Self.key(person), let person, let id = person.id else { return nil }
        if let image = memory[key] { return image }
        if let task = loading[key] { return await task.value }
        let file = folder.appending(path: key)
        let task = Task<UIImage?, Never> {
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
            struct Picture: Decodable { let base64: String }
            let agent = person.kind == "agent"
            // null (no picture) and a failure both leave the initial.
            guard let picture = try? await portal.run(
                agent ? "get_agent_avatar" : "get_member_avatar",
                [agent ? "agent_id" : "user_id": id, "size": "small"], as: Picture?.self),
                let data = Data(base64Encoded: picture.base64), let image = UIImage(data: data)
            else { return nil }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file)
            return image
        }
        loading[key] = task
        let image = await task.value
        loading[key] = nil
        if let image { memory[key] = image }
        return image
    }
}
