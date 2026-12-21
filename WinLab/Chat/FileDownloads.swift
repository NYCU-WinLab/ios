import Foundation
import Observation

/// Files from messages, downloaded with the member's own token from the portal's chat file route (the website's own
/// path, so the channel is checked on every request) into the app's caches, to preview with Quick Look. A file
/// downloaded once opens again without the network while the system keeps the caches. The address never leaves the
/// app: Quick Look gets a local copy, and its share button hands on the file, not a link.
@MainActor @Observable
final class FileDownloads {
    static let shared = FileDownloads()

    enum State: Equatable {
        case idle
        /// 0 to 1, or nil while the size is not known yet.
        case loading(Double?)
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    private var tasks: [String: URLSessionDownloadTask] = [:]

    func state(_ file: Attachment) -> State { states[file.id] ?? .idle }

    /// The local copy when there is one already.
    func local(_ file: Attachment) -> URL? {
        let url = Self.place(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Downloads the file, then hands its local copy to `open`. A file already downloaded opens at once; a tap while
    /// it downloads does nothing more.
    func open(_ file: Attachment, portal: Portal, then open: @escaping @MainActor (URL) -> Void) {
        if let url = local(file) { return open(url) }
        if tasks[file.id] != nil { return }
        states[file.id] = .loading(nil)
        Task {
            guard let token = try? await portal.auth.token() else {
                states[file.id] = .failed(PortalError.signedOut.message)
                return
            }
            var request = URLRequest(url: portal.base.appending(path: "chat/files/\(file.id)/full"))
            request.timeoutInterval = 60
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
            let target = Self.place(file)
            let task = URLSession.shared.downloadTask(with: request) { temporary, response, error in
                // The temporary file is gone once this returns: move it first, then go back to the main actor.
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                var failure: String?
                if error != nil {
                    failure = "連不上 Portal，再點一次重試"
                } else if status != 200 {
                    failure = Self.reason(status)
                } else if let temporary {
                    do {
                        try? FileManager.default.removeItem(at: target)
                        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                                withIntermediateDirectories: true)
                        try FileManager.default.moveItem(at: temporary, to: target)
                    } catch {
                        failure = "存不下這個檔案"
                    }
                }
                Task { @MainActor in
                    self.tasks[file.id] = nil
                    if let failure {
                        self.states[file.id] = .failed(failure)
                    } else {
                        self.states[file.id] = .idle
                        open(target)
                    }
                }
            }
            tasks[file.id] = task
            watch(task, file: file.id)
            task.resume()
        }
    }

    /// Follows the download's progress for its card.
    private func watch(_ task: URLSessionDownloadTask, file id: String) {
        Task {
            while tasks[id] === task {
                let progress = task.progress
                if progress.totalUnitCount > 0 { states[id] = .loading(progress.fractionCompleted) }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// What a refusal of the chat file route means to the member.
    nonisolated static func reason(_ status: Int) -> String {
        switch status {
        case 401: "請重新登入"
        case 403, 404: "找不到這個檔案，可能已刪除或你不在這個頻道"
        default: "Portal 回應 \(status)，再點一次重試"
        }
    }

    /// One folder per attachment (its id), the file under its own name, so Quick Look knows its kind.
    nonisolated static func place(_ file: Attachment) -> URL {
        let name = file.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return URL.cachesDirectory.appending(path: "files/\(file.id)/\(name.isEmpty ? "file" : name)")
    }
}
