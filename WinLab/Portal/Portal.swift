import Foundation

/// A failure to show: the portal's own refusal ("只有發起的人能結束群組通話") or what went wrong, in words.
struct PortalError: LocalizedError, Equatable {
    let message: String
    /// The HTTP status when the portal answered.
    var status = 0
    init(_ message: String, status: Int = 0) {
        self.message = message
        self.status = status
    }
    var errorDescription: String? { message }
    /// The portal said no (a Refusal, 400), rather than failing to answer.
    var refused: Bool { status == 400 }
    static let signedOut = PortalError("請重新登入")
}

/// Portal's HTTP API: every action the website and MCP have, run as the signed-in member (`POST /api/actions/<name>`),
/// and the change stream (`GET /api/events`). The app adds no endpoint of its own.
@Observable
final class Portal {
    let auth: Auth
    /// portal.winlab.tw; a debug build may point at a sandbox (`-portal http://localhost:3307`).
    let base: URL
    /// The signed-in member (whoami), to tell their own messages apart.
    private(set) var me: Me?
    /// The lab's members with the version of their pictures (list_members); empty until a screen asks.
    private(set) var members: [Member] = []
    /// The last change MainTabs heard on its one stream, numbered so the same name twice still counts: screens
    /// outside chat watch this instead of opening a stream each.
    var lastChange: (number: Int, name: String) = (0, "")

    init(auth: Auth) {
        self.auth = auth
        #if DEBUG
        if let custom = DebugLaunch.value("portal"), let url = URL(string: custom) {
            base = url
            return
        }
        #endif
        base = URL(string: "https://portal.winlab.tw")!
    }

    func loadMe() async {
        if me == nil { me = try? await run("whoami", as: Me.self) }
    }

    /// Reads the members again, so a picture changed on the website shows. A failure keeps the ones read before.
    func loadMembers() async {
        if let read = try? await run("list_members", as: [Member].self) { members = read }
    }

    /// Runs one action and decodes its result.
    func run<Output: Decodable>(_ name: String, _ input: [String: Any] = [:], as: Output.Type = Output.self)
        async throws -> Output
    {
        var request = URLRequest(url: base.appending(path: "api/actions/\(name)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(try await auth.token())", forHTTPHeaderField: "authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: input)
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw PortalError("連不上 Portal") }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if status == 401 { throw PortalError.signedOut }
            let said = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw PortalError(said ?? "Portal 回應 \(status)", status: status)
        }
        do { return try JSONDecoder.portal.decode(Output.self, from: data) }
        catch { throw PortalError("看不懂 Portal 的回應（\(name)）") }
    }

    /// A picture the portal serves at one of its own paths ("/gallery/media/<id>/thumb", a bento menu image), read
    /// with the member's token as the website reads it with its session; nil when it is not a picture they may see.
    func picture(_ path: String) async -> Data? {
        guard path.hasPrefix("/"), let url = URL(string: path, relativeTo: base)?.absoluteURL,
              let token = try? await auth.token() else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.value(forHTTPHeaderField: "content-type")?.hasPrefix("image/") == true
        else { return nil }
        return data
    }

    /// Runs an action whose result the caller does not read.
    func send(_ name: String, _ input: [String: Any] = [:]) async throws {
        _ = try await run(name, input, as: Ignored.self)
    }

    /// The names of the changes anywhere in the portal the member may see, as they happen ("chat:send_chat_message").
    /// Reconnects by itself after a deploy or a lost network; ends when the task is cancelled.
    func changes() -> AsyncStream<String> {
        AsyncStream { continuation in
            let task = Task {
                var wait: Duration = .seconds(1)
                while !Task.isCancelled {
                    do {
                        var request = URLRequest(url: base.appending(path: "api/events"))
                        request.timeoutInterval = 60
                        request.setValue("Bearer \(try await auth.token())", forHTTPHeaderField: "authorization")
                        let (bytes, response) = try await URLSession.shared.bytes(for: request)
                        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw PortalError("stream") }
                        // Reconnected: whatever happened meanwhile is unknown, so everything reads again.
                        continuation.yield("reconnected")
                        wait = .seconds(1)
                        for try await line in bytes.lines where line.hasPrefix("data: ") {
                            continuation.yield(String(line.dropFirst(6)))
                        }
                    } catch {
                        if error as? PortalError == .signedOut { break }
                    }
                    try? await Task.sleep(for: wait)
                    wait = min(wait * 2, .seconds(30))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private struct Ignored: Decodable {
    init(from decoder: Decoder) throws {}
}

extension JSONDecoder {
    static let portal: JSONDecoder = {
        let decoder = JSONDecoder()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = precise.date(from: text) ?? plain.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: text))
        }
        return decoder
    }()
}
