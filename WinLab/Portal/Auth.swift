import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Sign-in at the lab's Keycloak with the public client `portal-app` (NYCU-WinLab/pki): authorization code with PKCE in
/// the system's web sheet, so a passkey and a saved password work as in Safari. The offline refresh token stays in
/// the keychain; an access token lives 5 minutes and is fetched again when it runs out.
@Observable
final class Auth {
    static let issuer = URL(string: "https://auth.winlab.tw/realms/winlab/protocol/openid-connect")!
    static let client = "portal-app"
    static let redirect = "tw.winlab.app:/oauth"

    private(set) var signedIn: Bool
    private var access: (token: String, until: Date)?
    private var refreshing: Task<String, Error>?
    /// Called when Keycloak refuses the refresh token, after the tokens are gone: the sign-in ended without the app.
    var onEnded: (() -> Void)?

    init() {
        #if DEBUG
        Self.importDebugToken()
        // UI tests against scripts/mock-portal.py pass `-debugAccessToken <any>`: that token, never refreshed.
        if let token = UserDefaults.standard.string(forKey: "debugAccessToken") {
            access = (token, .distantFuture)
            signedIn = true
            return
        }
        #endif
        signedIn = Keychain.read() != nil
    }

    /// Opens the sign-in sheet and keeps the tokens.
    func signIn() async throws {
        let verifier = Data((0..<48).map { _ in UInt8.random(in: 0...255) }).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = UUID().uuidString
        var url = URLComponents(url: Self.issuer.appending(path: "auth"), resolvingAgainstBaseURL: false)!
        url.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: Self.client),
            .init(name: "redirect_uri", value: Self.redirect),
            .init(name: "scope", value: "openid offline_access"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
        ]
        let callback = try await WebSheet.run(url.url!, scheme: "tw.winlab.app")
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value
        else { throw PortalError("登入沒有完成") }
        try await exchange([
            "grant_type": "authorization_code", "code": code, "code_verifier": verifier,
            "redirect_uri": Self.redirect, "client_id": Self.client,
        ])
        signedIn = true
    }

    /// A current access token, refreshed when it has under 30 seconds left.
    func token() async throws -> String {
        if let access, access.until.timeIntervalSinceNow > 30 { return access.token }
        if let refreshing { return try await refreshing.value }
        let task = Task<String, Error> {
            defer { refreshing = nil }
            guard let refresh = Keychain.read() else { throw PortalError.signedOut }
            try await exchange(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": Self.client])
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

    private func exchange(_ fields: [String: String]) async throws {
        var request = URLRequest(url: Self.issuer.appending(path: "token"))
        request.httpMethod = "POST"
        request.httpBody = Self.form(fields)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 400 invalid_grant: the refresh token was revoked, or the member left the lab.
        if status == 400 || status == 401 {
            Keychain.delete()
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

    private static func form(_ fields: [String: String]) -> Data {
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

/// The system's web sheet for sign-in, which shares Safari's passkeys and passwords.
private enum WebSheet {
    @MainActor
    static func run(_ url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { url, error in
                if let url { continuation.resume(returning: url) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    continuation.resume(throwing: CancellationError())
                } else { continuation.resume(throwing: error ?? PortalError("登入沒有完成")) }
            }
            session.presentationContextProvider = Anchor.shared
            session.start()
        }
    }

    final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        static let shared = Anchor()
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.first?.keyWindow ?? ASPresentationAnchor()
        }
    }
}

/// The refresh token, the one secret the app keeps, in the keychain of this device only.
private enum Keychain {
    static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "tw.winlab.app",
        kSecAttrAccount as String: "refresh-token",
    ]

    static func read() -> String? {
        var item: CFTypeRef?
        var q = query
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ token: String) {
        delete()
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
