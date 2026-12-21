import Foundation
import UIKit
import UniformTypeIdentifiers

/// One thing shared into the sheet: a file (a photo, a document) or words (text, a link).
nonisolated enum Shared: Identifiable, Sendable {
    case file(name: String, data: Data, picture: UIImage?)
    case words(String)

    var id: String {
        switch self {
        case .file(let name, let data, _): "\(name)-\(data.count)"
        case .words(let text): text
        }
    }

    /// The portal takes a chat file up to 10 MB through the app's token (upload_chat_attachment).
    static let largest = 10 * 1024 * 1024

    /// What the providers hold, in their order. Links and text become words for the message; pictures and files are
    /// read as they are, and a picture over the limit is sent as a JPEG of at most 2048 px.
    @MainActor
    static func load(_ providers: [NSItemProvider]) async -> [Shared] {
        #if DEBUG
        if let given = DebugLaunch.value("shareDelay"), let seconds = Double(given) {
            try? await Task.sleep(for: .seconds(seconds))
        }
        #endif
        var out: [Shared] = []
        for provider in providers {
            if let item = await one(provider) { out.append(item) }
        }
        return out
    }

    @MainActor
    private static func one(_ provider: NSItemProvider) async -> Shared? {
        let types = provider.registeredTypeIdentifiers.compactMap(UTType.init)
        // A web page: its address, not the page.
        if types.contains(where: { $0.conforms(to: .url) && !$0.conforms(to: .fileURL) }),
           let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !url.isFileURL
        {
            return .words(url.absoluteString)
        }
        if let type = types.first(where: { $0.conforms(to: .image) || $0.conforms(to: .movie) || $0.conforms(to: .data) }),
           !(type.conforms(to: .plainText) && types.count == 1),
           let (name, data) = await file(provider, type)
        {
            let picture = type.conforms(to: .image) ? UIImage(data: data) : nil
            if let picture, data.count > largest, let jpeg = picture.scaledToShare().jpegData(compressionQuality: 0.8) {
                let base = (name as NSString).deletingPathExtension
                return .file(name: base + ".jpg", data: jpeg, picture: picture)
            }
            return .file(name: name, data: data, picture: picture)
        }
        if types.contains(where: { $0.conforms(to: .plainText) }),
           let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String
        {
            return .words(text)
        }
        return nil
    }

    /// The file behind a provider, with the name it had (photo names come from Photos, IMG_0001.HEIC).
    @MainActor
    private static func file(_ provider: NSItemProvider, _ type: UTType) async -> (String, Data)? {
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                // The file is gone once this returns: read it here, on the provider's queue.
                guard let url, let data = try? Data(contentsOf: url) else { return continuation.resume(returning: nil) }
                let name = suggested.map { name in
                    (name as NSString).pathExtension.isEmpty ? name + "." + url.pathExtension : name
                } ?? url.lastPathComponent
                continuation.resume(returning: (name, data))
            }
        }
    }
}

nonisolated extension UIImage {
    /// At most 2048 px on the longest side, as the chat sends photos.
    func scaledToShare() -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > 2048 else { return self }
        let scale = 2048 / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
