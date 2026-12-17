import SwiftUI
import UIKit
import UserNotifications

/// Notifications: asks once, then gives Portal this phone's APNs tokens (add_app_device), the alert token for
/// mentions and direct messages and the VoIP token for calls. Portal sends by the member's own notify settings.
/// Signing out removes them again (remove_push_device), so the next member's phone does not get the last one's pushes.
@Observable
final class Push: NSObject {
    weak var portal: Portal?
    weak var calls: Calls?
    var openChannel: ((String) -> Void)?
    var failed = false
    var alertToken: String? { didSet { Task { await register() } } }
    private var registered: String?
    /// The id Portal gave this install's device row, kept across launches so a sign-out can remove it.
    private var device: String? {
        get { UserDefaults.standard.string(forKey: "push.device") }
        set { UserDefaults.standard.set(newValue, forKey: "push.device") }
    }

    /// Asks for permission (iOS asks only the first time) and registers for remote notifications.
    func start() async {
        calls?.onVoipToken = { [weak self] _ in Task { await self?.register() } }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    private func register() async {
        guard let portal, portal.auth.signedIn, let token = alertToken else { return }
        let voip = calls?.voipToken
        let key = token + (voip ?? "")
        guard registered != key else { return }
        var input: [String: Any] = ["token": token, "server": Self.server, "device": UIDevice.current.name]
        if let voip { input["voip_token"] = voip }
        struct Added: Decodable { let id: String }
        do {
            device = try await portal.run("add_app_device", input, as: Added.self).id
            registered = key
        } catch { failed = true }
    }

    /// Removes this phone from the member's push devices, then signs out. The removal needs a token, so it goes
    /// first; it waits at most 5 seconds, and a sign-out offline still signs out.
    func signOut() async {
        if let portal, let id = device {
            let removal = Task { try? await portal.send("remove_push_device", ["id": id]) }
            let deadline = Task { try? await Task.sleep(for: .seconds(5)); removal.cancel() }
            await removal.value
            deadline.cancel()
        }
        device = nil
        registered = nil
        // The last member's messages leave the lock screen and the icon with them.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UNUserNotificationCenterBadge.set(0)
        portal?.auth.signOut()
    }

    /// A debug build is signed for APNs' sandbox; TestFlight and the App Store for production.
    static let server: String = {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }()
}

extension Push: UNUserNotificationCenterDelegate {
    /// In the app, a notification still shows as a banner; the list refreshes by itself.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions
    {
        [.banner, .sound, .list]
    }

    /// A tap opens the channel the notification is about (its url is /chat/<channel id>...).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let url = response.notification.request.content.userInfo["url"] as? String ?? ""
        let parts = url.split(separator: "/").map(String.init)
        guard let index = parts.firstIndex(of: "chat"), index + 1 < parts.count else { return }
        let channel = String(parts[index + 1].prefix(36))
        await MainActor.run { openChannel?(channel) }
    }
}

enum UNUserNotificationCenterBadge {
    static func set(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
