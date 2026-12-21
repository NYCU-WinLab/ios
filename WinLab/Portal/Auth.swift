import Foundation
import Security

/// Sign-in at the lab's Keycloak with the public client `portal-app` (NYCU-WinLab/pki): authorization code with PKCE in
/// the system's web sheet, so a passkey and a saved password work as in Safari. The offline refresh token stays in
/// the keychain; an access token lives 5 minutes and is fetched again when it runs out. The app's extensions (the share
/// sheet) use the same refresh token through the shared keychain group, so they act as the signed-in member too.
@Observable
final class Auth {
    static let issuer = URL(string: "https://auth.winlab.tw/realms/winlab/protocol/openid-connect")!
    static let client = "portal-app"
    static let redirect = "tw.winlab.app:/oauth"

    var signedIn: Bool
    private var access: (token: String, until: Date)?
    private var refreshing: Task<String, Error>?
    /// Called when Keycloak refuses the refresh token, after the tokens are gone: the sign-in ended without the app.
    var onEnded: (() -> Void)?

    init() {
        #if DEBUG
        Self.importDebugToken()
        // UI tests against scripts/mock-portal.py pass `-debugAccessToken <any>`: that token, never refreshed.
        if let token = DebugLaunch.value("debugAccessToken") {
            access = (token, .distantFuture)
            signedIn = true
            return
        }
        #endif
        signedIn = Keychain.read() != nil
    }

    /// A current access token, refreshed when it has under 30 seconds left.
    func token() async throws -> String {
        if let access, access.until.timeIntervalSinceNow > 30 { return access.token }
        if let refreshing { return try await refreshing.value }
        let task = Task<String, Error> {
            defer { refreshing = nil }
            guard let refresh = Keychain.read() else { throw PortalError.signedOut }
            try await exchange(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": Self.client],
                               refreshing: refresh)
            return access!.token
        }
        refreshing = task
        return try await task.value
    }

    /// Forgets the tokens and ends the Keycloak session of this sign-in.
    func signOut() {
        if let refresh = Keychain.read() {
            var request = URLRequest(url: Self.issuer.appending(path: "logout"))
            request.httpMethod = "POST"
            request.httpBody = Self.form(["refresh_token": refresh, "client_id": Self.client])
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
            Task { _ = try? await URLSession.shared.data(for: request) }
        }
        Keychain.delete()
        access = nil
        signedIn = false
    }

    /// `refreshing` is the refresh token sent: a refusal forgets the stored one only while it is still that token, so
    /// a sign-in the app made meanwhile in another process (the app beside its share sheet) is kept.
    func exchange(_ fields: [String: String], refreshing: String? = nil) async throws {
        var request = URLRequest(url: Self.issuer.appending(path: "token"))
        request.httpMethod = "POST"
        request.httpBody = Self.form(fields)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 400 invalid_grant: the refresh token was revoked, or the member left the lab.
        if status == 400 || status == 401 {
            if refreshing == nil || Keychain.read() == refreshing { Keychain.delete() }
            access = nil
            signedIn = false
            onEnded?()
            throw PortalError.signedOut
        }
        guard status == 200 else { throw PortalError("登入服務沒有回應") }
        struct Tokens: Decodable { let access_token: String; let expires_in: Double; let refresh_token: String? }
        let tokens = try JSONDecoder().decode(Tokens.self, from: data)
        access = (tokens.access_token, Date().addingTimeInterval(tokens.expires_in))
        if let refresh = tokens.refresh_token { Keychain.write(refresh) }
    }

    static func form(_ fields: [String: String]) -> Data {
        var parts = URLComponents()
        parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        return Data((parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
    }

    #if DEBUG
    /// Tests sign in without the sheet: a refresh token written to Documents/debug-refresh-token before launch is
    /// moved into the keychain and the file deleted. Debug builds only.
    private static func importDebugToken() {
        let file = URL.documentsDirectory.appending(path: "debug-refresh-token")
        guard let token = try? String(contentsOf: file, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: file)
        Keychain.write(token.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    #endif
}

/// The refresh token, the one secret the app keeps, in the keychain of this device only. The app and its extensions
/// list the app's own keychain group first (`keychain-access-groups`), so the item stays where the app kept it before
/// it had extensions and every target reads the same one.
enum Keychain {
    static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "tw.winlab.app",
            kSecAttrAccount as String: account,
        ]
    }

    static func read(_ account: String = "refresh-token") -> String? {
        var item: CFTypeRef?
        var q = query(account)
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, _ account: String = "refresh-token") {
        delete(account)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String = "refresh-token") { SecItemDelete(query(account) as CFDictionary) }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
