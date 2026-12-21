import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

extension Auth {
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

