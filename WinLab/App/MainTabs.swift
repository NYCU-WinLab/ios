import SwiftUI
import UIKit

/// The app's four places, in the system tab bar: chat, today in the lab, the lab's cloud and the member's account.
/// The chat list loads here, so its unread count can sit on the tab and on the app icon from any tab.
struct MainTabs: View {
    enum Place: Hashable { case chat, today, cloud, me }

    @Environment(Portal.self) private var portal
    @State private var chats = ChannelsModel()
    @State private var place = Place.chat
    @Binding var open: String?

    var body: some View {
        TabView(selection: $place) {
            Tab(value: .chat) {
                ChannelsScreen(model: chats, open: $open)
            } label: { icon("聊天", "bubble.left.and.bubble.right", .chat) }
            .badge(chats.unread)
            Tab(value: .today) {
                TodayScreen()
            } label: { icon("今天", "sun.max", .today) }
            Tab(value: .cloud) {
                CloudScreen()
            } label: { icon("雲端", "folder", .cloud) }
            Tab(value: .me) {
                MeScreen()
            } label: { icon("我", "person.crop.circle", .me) }
        }
        // WinLab's colour where the system would use blue: the chosen tab, plain buttons, links.
        .tint(Color("Brand"))
        .task { await chats.load(portal) }
        .task {
            for await change in portal.changes() {
                portal.lastChange = (portal.lastChange.number + 1, change)
                if change.hasPrefix("chat:") || change == "reconnected" { await chats.load(portal) }
            }
        }
        // A notification or a call opens a conversation: that is in the chat tab.
        .onChange(of: open) { _, id in if id != nil { place = .chat } }
    }

    /// A tab shows its symbol only, as Instagram does: outlined, filled when chosen. The name stays for VoiceOver.
    @ViewBuilder private func icon(_ name: String, _ symbol: String, _ tab: Place) -> some View {
        let shown = place == tab ? symbol + ".fill" : symbol
        switch Self.style {
        case "a":
            Label(name, systemImage: shown).labelStyle(.iconOnly)
        case "b":
            Image(systemName: shown).accessibilityLabel(name)
        default:
            Image(uiImage: UIImage(systemName: shown, withConfiguration: UIImage.SymbolConfiguration(
                pointSize: Metrics.tabIcon, weight: .regular)) ?? UIImage())
                .renderingMode(.template)
                .accessibilityLabel(name)
        }
    }

    /// Debug builds compare ways of drawing the icons (`-tabStyle a|b|c`).
    private static var style: String {
        #if DEBUG
        DebugLaunch.value("tabStyle") ?? "c"
        #else
        "c"
        #endif
    }
}
