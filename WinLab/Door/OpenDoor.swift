import AppIntents
import UserNotifications

/// Opening the lab door from outside the app: an action in Shortcuts, Siri and Spotlight, and a button for Control
/// Center and the Lock Screen (WinLab's Widgets extension). Both send `open_door` with the member's own token, as the
/// app's door button does, and only on an unlocked phone. Every attempt is logged under the member's name.
enum OpenDoor {
    /// Sends `open_door`; a refusal or a lost connection throws the reason to show.
    @MainActor
    static func send() async throws {
        let portal = Portal(auth: Auth())
        guard portal.auth.signedIn else { throw PortalError("請先在 WinLab 登入") }
        try await portal.send("open_door")
    }
}

/// The Shortcuts and Siri action. It asks every time, so an automation never opens the door with nobody there.
struct OpenDoorIntent: AppIntent {
    static let title: LocalizedStringResource = "開實驗室的門"
    static let description = IntentDescription("打開 EC 4F 實驗室的門幾秒鐘，跟 WinLab 裡的開門一樣。")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await requestConfirmation(
            actionName: .custom(acceptLabel: "開門", acceptAlternatives: [], denyLabel: "取消", denyAlternatives: [],
                                destructive: false),
            dialog: "要開實驗室的門嗎？")
        try await OpenDoor.send()
        return .result(dialog: "門開了，幾秒後會再鎖上。")
    }
}

/// The Control Center button's action: the member's tap is the confirmation. Hidden from Shortcuts, so no automation
/// can use it. A control shows no dialog, so the result comes as a notification.
struct OpenDoorControlIntent: AppIntent {
    static let title: LocalizedStringResource = "開門"
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication
    static let isDiscoverable = false
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        do {
            try await OpenDoor.send()
            await tell("門開了", "幾秒後會再鎖上。")
        } catch {
            await tell("門沒有開", error.localizedDescription)
        }
        return .result()
    }

    private func tell(_ title: String, _ body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "door"
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: "door", content: content, trigger: nil))
    }
}
