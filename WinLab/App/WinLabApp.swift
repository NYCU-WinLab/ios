import SwiftUI
import UIKit
import UserNotifications
import WinLabUI

@main
struct WinLabApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.portal)
                .environment(delegate.calls)
                .environment(delegate.push)
                // Relative links in messages (/chat/..., /wiki/...) open on this portal.
                .environment(\.messageLinkBase, delegate.portal.base)
        }
    }
}

/// Holds what lives as long as the app: sign-in, the portal client, calls and push, which a VoIP push may need
/// before any window exists.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let portal = Portal(auth: Auth())
    let calls = Calls()
    let push = Push()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool
    {
        calls.portal = portal
        push.portal = portal
        push.calls = calls
        portal.auth.onEnded = { [push] in Task { @MainActor in push.signInEnded() } }
        UNUserNotificationCenter.current().delegate = push
        ChatNotification.register()
        #if DEBUG
        // UI tests hold the share sheet's reading with `-shareHold 1`: kept for the extension.
        _ = DebugLaunch.value("shareHold")
        #endif
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        push.alertToken = token.map { String(format: "%02x", $0) }.joined()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        push.failed = true
    }
}

struct RootView: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(Push.self) private var push
    @State private var open: String?
    @State private var go: MainTabs.Place?

    @ViewBuilder private var screen: some View {
        if portal.auth.signedIn {
            MainTabs(open: $open, go: $go)
                .task {
                    await portal.loadMe()
                    await push.start()
                }
        } else {
            SignInScreen()
        }
    }

    var body: some View {
        Group {
            #if DEBUG
            if WidgetGallery.asked { WidgetGallery() } else { screen }
            #else
            screen
            #endif
        }
        .onAppear {
            calls.openChannel = { open = $0 }
            push.openChannel = { open = $0 }
        }
        // The widgets show the member's own day: they change with the sign-in.
        .onChange(of: portal.auth.signedIn) { Lab.reload() }
        // winlab://chat/<channel id>, from the portal's banner in Safari: that conversation, or the list.
        // winlab://today, from a widget.
        .onOpenURL { url in
            guard url.scheme == "winlab" else { return }
            if url.host() == "today" { go = .today }
            guard url.host() == "chat" else { return }
            go = .chat
            let id = url.pathComponents.dropFirst().first
            if let id, UUID(uuidString: id) != nil { open = id }
        }
        .fullScreenCover(item: Binding(get: { calls.current }, set: { _ in })) { live in
            CallScreen(live: live)
        }
        .fullScreenCover(item: Binding(get: { calls.ringing }, set: { _ in })) { ringing in
            RingingScreen(ringing: ringing)
        }
        .alert(calls.failed ?? "", isPresented: Binding(get: { calls.failed != nil }, set: { _ in calls.failed = nil })) {
            Button("好") {}
        }
    }
}

/// The signed-out screen: the lab's mark and name, and one button.
struct SignInScreen: View {
    @Environment(Portal.self) private var portal
    @State private var working = false
    @State private var failed: String?

    var body: some View {
        VStack(spacing: Space.section) {
            Spacer()
            VStack(spacing: Space.large) {
                Image("Mascot")
                    .resizable().scaledToFit()
                    .frame(width: Metrics.signInMark, height: Metrics.signInMark)
                    .foregroundStyle(Color.brand)
                    .accessibilityHidden(true)
                Text("WinLab").font(.largeTitle.weight(.bold))
            }
            Spacer()
            Button {
                working = true
                Task {
                    do { try await portal.auth.signIn() }
                    catch is CancellationError {}
                    catch { failed = error.localizedDescription }
                    working = false
                }
            } label: {
                Text(working ? "登入中…" : "登入").font(.headline).frame(maxWidth: .infinity, minHeight: Control.tap)
            }
            .buttonStyle(.glassProminent)
            .disabled(working)
            .padding(.horizontal, Space.wide)
            .padding(.bottom, Space.wide)
        }
        .alert(failed ?? "", isPresented: Binding(get: { failed != nil }, set: { _ in failed = nil })) {
            Button("好") {}
        }
    }
}
