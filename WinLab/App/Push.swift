import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

/// Notifications: asks once, then gives Portal this phone's APNs tokens (add_app_device), the alert token for
/// mentions and direct messages and the VoIP token for calls. Portal sends by the member's own notify settings.
/// Signing out removes them again (remove_push_device), so the next member's phone does not get the last one's pushes.
/// A sign-in that ends by itself (revoked, or the member left the lab) leaves no token to tell the portal. The portal
/// then finds the Keycloak session gone and drops the row on its next push; the phone clears what it shows and gives
/// up its APNs and VoIP tokens until someone signs in again.
@Observable
final class Push: NSObject {
    weak var portal: Portal?
    weak var calls: Calls?
    /// Set by the screen. A tap that launches the app can come first: the channel waits here until then.
    var openChannel: ((String) -> Void)? { didSet { if let pending { open(pending) } } }
    private var pending: String?
    var failed = false
    var alertToken: String? { didSet { Task { await register() } } }
    private var registered: String?
    /// The id Portal gave this install's device row, kept across launches so a sign-out can remove it.
    private var device: String? {
        get { UserDefaults.standard.string(forKey: "push.device") }
        set { UserDefaults.standard.set(newValue, forKey: "push.device") }
    }

    private func open(_ channel: String) {
        guard let openChannel else { pending = channel; return }
        pending = nil
        openChannel(channel)
    }

    /// Asks for permission (iOS asks only the first time) and registers for remote notifications.
    func start() async {
        calls?.onVoipToken = { [weak self] _ in Task { await self?.register() } }
        // The refresh in loadMe may just have found the sign-in ended (signInEnded): stay unregistered.
        guard portal?.auth.signedIn == true else { return }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }
        calls?.takeVoipPushes(true)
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
            // Signing out removed the widgets' token with the phone's row, and iOS tells it only when it changes.
            if let widgets = await WidgetCenter.shared.currentPushInfo { await Lab.register(widgets.token, portal: portal) }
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
        stop()
        portal?.auth.signOut()
    }

    /// The sign-in ended without the app (Keycloak refused the refresh token). The device row cannot be removed
    /// without a token, so this install stops taking pushes; signing in again starts them over (start).
    func signInEnded() {
        stop()
    }

    private func stop() {
        Conversations.shared.clear()
        device = nil
        registered = nil
        UIApplication.shared.unregisterForRemoteNotifications()
        calls?.takeVoipPushes(false)
        // The last member's messages leave the lock screen and the icon with them.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UNUserNotificationCenterBadge.set(0)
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

/// On the main actor, in the completion handler form: UIKit asserts that the handler of a tap runs on the main
/// thread, and the async form calls it from whatever thread its task ends on (#16).
extension Push: @MainActor UNUserNotificationCenterDelegate {
    /// In the app, a notification still shows as a banner; the list refreshes by itself.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
    {
        completionHandler([.banner, .sound, .list])
    }

    /// A tap opens the channel the notification is about. Reply sends the typed line and Mark as read marks it read, both
    /// in the background; the system gets its completion only when the portal has answered.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void)
    {
        let content = response.notification.request.content
        guard let message = ChatNotification.Message(content.userInfo) else { return completionHandler() }
        switch response.actionIdentifier {
        case ChatNotification.reply:
            let text = ((response as? UNTextInputNotificationResponse)?.userText ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let portal, !text.isEmpty else { return completionHandler() }
            Task { @MainActor in
                do { try await ChatNotification.send(text, to: message, portal: portal) }
                catch { ChatNotification.failed(text, original: content, reason: error.localizedDescription) }
                completionHandler()
            }
        case ChatNotification.read:
            guard let portal else { return completionHandler() }
            Task { @MainActor in
                try? await ChatNotification.markRead(message, portal: portal)
                completionHandler()
            }
        default:
            open(message.channel)
            completionHandler()
        }
    }
}

enum UNUserNotificationCenterBadge {
    private static var last: Int?

    static func set(_ count: Int) {
        // The widgets show the same number.
        if count != last { Lab.reload() }
        last = count
        UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
